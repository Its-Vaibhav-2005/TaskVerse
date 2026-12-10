import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'model.dart';
import 'streak_card.dart';
import 'storage.dart';
import 'tracker_grid.dart';
import 'desktop_bridge.dart';
import 'appearance.dart';
import 'local_clock.dart';
import 'cloud_ui.dart';
import 'focus_insights.dart';
import 'settings_page.dart';
import 'mobile_entry.dart';

const ink = Color(0xFF252735);
const muted = Color(0xFF596270);
const purple = Color(0xFF32816A);
const line = Color(0xFFEEEFF3);
const canvas = Color(0xFFF8F9FC);
const months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const weekColors = [
  Color(0xFF58A28B),
  Color(0xFF9980C6),
  Color(0xFFD08D83),
  Color(0xFFD4A359),
  Color(0xFF8E9CA8),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await appearance.load();
  runApp(const TrackVerse());
}

class TrackVerse extends StatelessWidget {
  const TrackVerse({super.key});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: appearance,
    builder: (context, _) => MaterialApp(
      title: 'TrackVerse',
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: trackVerseTheme(Brightness.light),
      darkTheme: trackVerseTheme(Brightness.dark),
      themeMode: appearance.mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: AppTextScaler(
            appearance.fontStep,
            system: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                ? MediaQuery.textScalerOf(context)
                : TextScaler.noScaling,
          ),
        ),
        child: child!,
      ),
      home: !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? const MobileApp()
          : const Home(),
    ),
  );
}

class AppTextScaler extends TextScaler {
  final int step;
  final TextScaler system;
  const AppTextScaler(this.step, {this.system = TextScaler.noScaling});
  @override
  double scale(double fontSize) =>
      system.scale((fontSize + step).clamp(6, double.infinity).toDouble());
  @override
  double get textScaleFactor => scale(13) / 13;
}

class Home extends StatefulWidget {
  final HabitStorage? storage;
  const Home({super.key, this.storage});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final storage = widget.storage ?? HabitStorage();
  List<Habit> habits = [];
  final localClock = LocalDayClock();
  DateTime get now => localClock.today;
  AppPalette get colors => AppPalette(context);
  Color get ink => colors.text;
  Color get muted => colors.muted;
  Color get line => colors.border;
  Color get canvas => colors.background;
  Color get purple => colors.accent;
  late DateTime month = DateTime(now.year, now.month);
  List<DateTime> monthTabs = [];
  int page = 0;
  String category = 'All habits';
  String query = '';
  bool loading = true, busy = false;
  String? loadError;
  final searchController = TextEditingController();
  Map<String, dynamic> cloud = {};
  bool cloudBusy = false, needsWelcome = false, refreshingCloud = false;
  String? cloudError, cloudProgress;
  Timer? cloudPoll;
  List<Map<String, dynamic>> get profiles => (cloud['profiles'] as List? ?? [])
      .map((p) => Map<String, dynamic>.from(p))
      .toList();
  Map<String, dynamic> get activeProfile =>
      profiles.where((p) => p['id'] == cloud['activeId']).firstOrNull ??
      {'id': 'local', 'alias': 'Personal habits'};
  @override
  void initState() {
    super.initState();
    localClock.addListener(onLocalDayChanged);
    localClock.start();
    if (isWindowsDesktop) {
      cloudPoll = Timer.periodic(Duration(seconds: 3), (_) => refreshCloud());
    }
    init();
  }

  Future<void> refreshCloud() async {
    if (!mounted ||
        !isWindowsDesktop ||
        busy ||
        cloudBusy ||
        loading ||
        refreshingCloud) {
      return;
    }
    refreshingCloud = true;
    try {
      final next =
          jsonDecode(await desktopRequest('cloudState'))
              as Map<String, dynamic>;
      if (!mounted) return;
      if (jsonEncode(cloud) != jsonEncode(next)) {
        setState(() => cloud = next);
      }
      final selected = activeProfile;
      if (ModalRoute.of(context)?.isCurrent == true &&
          (next['activeId'] != storage.desktopWorkspaceId ||
              selected['revision'] != storage.desktopRevision)) {
        await init();
      }
    } catch (_) {
      /* Local work remains available while the desktop connection refreshes. */
    } finally {
      refreshingCloud = false;
    }
  }

  Future<void> cloudAction(
    String operation,
    String payload,
    bool reload,
  ) async {
    if (busy || cloudBusy) return;
    setState(() {
      cloudBusy = true;
      busy = true;
      cloudError = null;
      cloudProgress = switch (operation) {
        'createTracker' =>
          'Creating your tracker… Backup will continue in the background.',
        'deleteTracker' =>
          'Moving the sheet to Trash and archiving this tracker…',
        'discoverTrackers' => 'Finding your trackers…',
        'syncTracker' => 'Scheduling your backup…',
        _ => 'Updating trackers…',
      };
    });
    try {
      // Paint feedback before starting IPC or any subsequent local work.
      await WidgetsBinding.instance.endOfFrame;
      await desktopRequest(operation, payload);
      final next =
          jsonDecode(await desktopRequest('cloudState'))
              as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        cloud = next;
        needsWelcome = next['onboarded'] != true;
      });
      if (reload) {
        category = 'All habits';
        query = '';
        searchController.clear();
        month = DateTime(now.year, now.month);
        await init();
      }
    } catch (e) {
      final text = e.toString();
      final index = text.lastIndexOf('Error: ');
      final friendly = index < 0 ? text : text.substring(index + 7);
      if (mounted) {
        setState(() => cloudError = friendly);
        if (!needsWelcome) message(friendly);
      }
    } finally {
      if (mounted) {
        setState(() {
          cloudBusy = false;
          busy = false;
          cloudProgress = null;
        });
      }
    }
  }

  Future<void> createTracker() async {
    if (busy || cloudBusy) return;
    if (cloud['connected'] != true) {
      setState(() => page = 2);
      message('Connect Google in Settings to create a backed-up tracker.');
      return;
    }
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => TrackerNameDialog(),
    );
    if (result != null) {
      await cloudAction('createTracker', jsonEncode(result), true);
    }
  }

  Future<void> renameTracker(Map<String, dynamic> profile) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => TrackerNameDialog(alias: profile['alias'] as String),
    );
    if (result != null) {
      await cloudAction(
        'renameTracker',
        jsonEncode({'id': profile['id'], 'alias': result['alias']}),
        false,
      );
    }
  }

  Widget trackerSelector() => PopupMenuButton<String>(
    tooltip: 'Switch tracker',
    onSelected: (id) => id == '__new__'
        ? createTracker()
        : cloudAction('switchTracker', id, true),
    itemBuilder: (_) => [
      ...profiles.map(
        (p) => PopupMenuItem(
          value: p['id'] as String,
          enabled: !busy,
          child: Row(
            children: [
              Icon(
                p['sheet_id'] == null
                    ? Icons.storage_outlined
                    : Icons.cloud_outlined,
                size: 16,
              ),
              SizedBox(width: 9),
              Flexible(
                child: Text(
                  p['alias'] as String,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
      PopupMenuItem(
        value: '__new__',
        enabled: !busy,
        child: Text('+ New tracker'),
      ),
    ],
    child: SizedBox(
      width: 155,
      child: Row(
        children: [
          Expanded(
            child: Text(
              activeProfile['alias'] as String,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
          Icon(Icons.expand_more, size: 16, color: muted),
        ],
      ),
    ),
  );

  void onLocalDayChanged() {
    if (!mounted) return;
    setState(() {});
    final currentMonth = DateTime(now.year, now.month);
    if (!loading && !monthTabs.contains(currentMonth)) {
      selectMonth(currentMonth);
    }
  }

  Future<void> toggleCheckIn(Habit habit, DateTime day) async {
    localClock.refresh();
    if (busy) return;
    if (!canCheckIn(habit, day, DateTime.now())) {
      message('Only today can be changed. Previous days are locked.');
      return;
    }
    final previous = habit.countOn(day);
    var next = habit.done(day) ? 0 : 1;
    if (habit.dailyTarget > 1) {
      var value = previous.clamp(0, habit.dailyTarget);
      final selected = await showDialog<int>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: Text(habit.name),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Today’s progress'),
                const SizedBox(height: 20),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Remove one',
                      onPressed: value > 0 ? () => update(() => value--) : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        '$value / ${habit.dailyTarget}',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Add one',
                      onPressed: value < habit.dailyTarget
                          ? () => update(() => value++)
                          : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  value >= habit.dailyTarget
                      ? 'Daily target reached. Reminders stop for today.'
                      : '${habit.dailyTarget - value} more to reach your daily target.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, value),
                child: const Text('Save progress'),
              ),
            ],
          ),
        ),
      );
      if (selected == null || !mounted) return;
      localClock.refresh();
      if (busy ||
          !canCheckIn(habit, day, DateTime.now()) ||
          !habits.contains(habit)) {
        return;
      }
      next = selected;
    }
    final previousRewards = Map<String, int>.from(habit.rewards);
    final previousDone = habit.done(day);
    final previousStoredCount = habit.dailyCounts[dayKey(day)];
    setState(() {
      busy = true;
      habit.setCount(day, next);
    });
    final earned = habit.award(day);
    try {
      if (isWindowsDesktop) {
        await storage.setDailyCount(habit.id, dayKey(day), next);
      } else {
        await storage.save(habits);
      }
      if (mounted && earned > 0) celebrateCompletion(context, earned);
    } catch (_) {
      if (mounted) {
        setState(() {
          habit.rewards
            ..clear()
            ..addAll(previousRewards);
          previousDone
              ? habit.checks.add(dayKey(day))
              : habit.checks.remove(dayKey(day));
          if (previousStoredCount == null) {
            habit.dailyCounts.remove(dayKey(day));
          } else {
            habit.dailyCounts[dayKey(day)] = previousStoredCount;
          }
        });
        localClock.refresh();
        message(
          'Check-in could not be saved. Only the current local day is editable.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> changeAppearance(ThemeMode mode) async {
    try {
      await appearance.setMode(mode);
    } catch (_) {
      if (mounted) message('Could not save appearance. Please try again.');
    }
  }

  Future<void> changeFontSize(int delta) async {
    try {
      await appearance.setTypography(step: appearance.fontStep + delta);
    } catch (_) {
      if (mounted) message('Could not save font size.');
    }
  }

  Future<void> init() async {
    try {
      await storage.open();
      final connection = isWindowsDesktop
          ? jsonDecode(await desktopRequest('cloudState'))
                as Map<String, dynamic>
          : <String, dynamic>{};
      final loaded = await storage.load();
      final tabs = await storage.loadMonths();
      if (!tabs.contains(month)) {
        tabs.add(month);
        tabs.sort();
        await storage.saveMonths(tabs);
      }
      if (mounted) {
        setState(() {
          habits = loaded;
          if (isWindowsDesktop) {
            cloud = connection;
            needsWelcome = connection['onboarded'] != true;
          }
          monthTabs = tabs;
          if (!tabs.contains(month)) month = tabs.last;
          loading = false;
          loadError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loadError = 'Your local database could not be opened. $e';
          loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    localClock.removeListener(onLocalDayChanged);
    localClock.dispose();
    cloudPoll?.cancel();
    searchController.dispose();
    storage.close();
    super.dispose();
  }

  DateTime get end => DateTime(month.year, month.month + 1, 0);
  DateTime get elapsedEnd => end.isBefore(now) ? end : now;
  List<Habit> get visible => habits
      .where(
        (h) =>
            h.inMonth(month) &&
            (category == 'All habits' || h.category == category) &&
            h.name.toLowerCase().contains(query.toLowerCase()),
      )
      .toList();
  int get total =>
      habits.fold(0, (n, h) => n + h.opportunities(month, elapsedEnd));
  int get completed =>
      habits.fold(0, (n, h) => n + h.completions(month, elapsedEnd));
  double get rate => total == 0 ? 0 : completed / total;
  List<Habit> get monthlyHabits =>
      habits.where((h) => h.inMonth(month)).toList();
  int get bestStreak =>
      monthlyHabits.fold(0, (n, h) => math.max(n, h.streak(now)));
  Future<void> persist(VoidCallback mutation) async {
    if (busy || loadError != null) return;
    final backup = habits.map((h) => Habit.fromJson(h.toJson())).toList();
    setState(() {
      busy = true;
      mutation();
    });
    try {
      await storage.save(habits);
    } catch (e) {
      if (mounted) {
        setState(() => habits = backup);
        message('Could not save. Your change was rolled back.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> selectMonth(DateTime selected) async {
    if (busy) return;
    final target = DateTime(selected.year, selected.month);
    if (!monthTabs.contains(target)) {
      final earlier = monthTabs.where((m) => m.isBefore(target)).toList()
        ..sort();
      final source = earlier.isEmpty ? month : earlier.last;
      final copy = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Set up ${months[target.month - 1]} ${target.year}'),
          content: Text(
            'Use the habits from ${months[source.month - 1]} ${source.year}, or start this month with a clean list? Other months keep their habits and check-ins.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Start fresh'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Use same habits'),
            ),
          ],
        ),
      );
      if (copy == null || !mounted) return;
      final updated = [...monthTabs, target]..sort();
      final previous = habits.map((h) => Habit.fromJson(h.toJson())).toList();
      for (final h in habits) {
        final include = copy && h.inMonth(source);
        h.months ??= monthTabs.map(monthKey).toSet();
        if (include) h.months!.add(monthKey(target));
      }
      try {
        await storage.savePlan(habits, updated);
        if (!mounted) return;
        setState(() => monthTabs = updated);
      } catch (e) {
        habits = previous;
        message('Could not save the new month. Please try again.');
        return;
      }
    }
    if (mounted) setState(() => month = target);
  }

  void changeMonth(int delta) {
    selectMonth(DateTime(month.year, month.month + delta));
  }

  Future<void> addMonth() async {
    final next = DateTime(monthTabs.last.year, monthTabs.last.month + 1);
    final chosen = await showDialog<DateTime>(
      context: context,
      builder: (_) => MonthDialog(initial: next),
    );
    if (chosen != null) await selectMonth(chosen);
  }

  Future<void> deleteMonth(DateTime target) async {
    if (busy || !target.isAfter(DateTime(now.year, now.month))) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${months[target.month - 1]} ${target.year}?'),
        content: Text(
          'Remove this future month and its habit assignments? Other months and their history will stay intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete month'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final backup = habits.map((h) => Habit.fromJson(h.toJson())).toList(),
        tabs = monthTabs.where((m) => m != target).toList();
    setState(() => busy = true);
    try {
      for (final h in habits) {
        h.months ??= monthTabs.map(monthKey).toSet();
        h.months!.remove(monthKey(target));
      }
      await storage.savePlan(habits, tabs);
      if (mounted) {
        setState(() {
          monthTabs = tabs;
          if (month == target) month = tabs.last;
        });
      }
    } catch (_) {
      habits = backup;
      if (mounted) message('Could not delete the month. Your data was kept.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editHabit([Habit? existing]) async {
    final result = await showDialog<Habit>(
      context: context,
      builder: (_) => HabitDialog(
        existing: existing,
        now: now,
        month: month,
        monthTabs: monthTabs,
      ),
    );
    if (result != null) {
      await persist(() {
        if (existing == null) {
          habits.add(result);
        } else {
          habits[habits.indexOf(existing)] = result;
        }
      });
    }
  }

  Future<void> deleteHabit(Habit habit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete this habit?'),
        content: Text(
          '“${habit.name}” and its check-ins will be permanently removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Keep habit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete habit'),
          ),
        ],
      ),
    );
    if (confirmed == true) await persist(() => habits.remove(habit));
  }

  Future<void> exportData() async {
    if (isWindowsDesktop) {
      try {
        final result = await desktopRequest('export');
        if (result == 'true') message('Backup exported.');
      } catch (e) {
        message('Could not export your backup. Please try another location.');
      }
      return;
    }
    final bytes = Uint8List.fromList(
      utf8.encode(
        JsonEncoder.withIndent('  ').convert({
          'format': 'trackverse',
          'version': 2,
          'habits': habits.map((h) => h.toJson()).toList(),
        }),
      ),
    );
    try {
      final location = await getSaveLocation(
        suggestedName: 'trackverse-${dayKey(now)}.json',
      );
      if (location != null) {
        await XFile.fromData(
          bytes,
          mimeType: 'application/json',
          name: 'trackverse.json',
        ).saveTo(location.path);
        message('Backup exported.');
      }
    } catch (e) {
      if (mounted) {
        await Clipboard.setData(ClipboardData(text: utf8.decode(bytes)));
        message('Backup copied to clipboard. Save it as a .json file.');
      }
    }
  }

  Future<void> importData() async {
    try {
      String content;
      if (isWindowsDesktop) {
        content = await desktopRequest('import');
        if (content == 'null') return;
      } else {
        final file = await openFile(
          acceptedTypeGroups: [
            XTypeGroup(label: 'TrackVerse backup', extensions: ['json']),
          ],
        );
        if (file == null) return;
        content = await file.readAsString();
      }
      final data = jsonDecode(content) as Map<String, dynamic>;
      if (data['format'] != 'trackverse' || ![1, 2].contains(data['version'])) {
        throw FormatException();
      }
      final restored = (data['habits'] as List)
          .map((e) => Habit.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      if (restored.map((h) => h.id).toSet().length != restored.length ||
          restored.any(
            (h) =>
                h.name.trim().isEmpty ||
                h.color < 0 ||
                h.color >= habitColors.length ||
                h.icon < 0 ||
                h.icon >= habitIcons.length ||
                h.weekdays.isEmpty ||
                h.weekdays.any((d) => d < 1 || d > 7),
          )) {
        throw FormatException();
      }
      if (!mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Restore backup?'),
          content: Text(
            'Replace your current habits with ${restored.length} habits from this backup? Export your current data first if you want to keep it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Restore'),
            ),
          ],
        ),
      );
      if (ok == true) {
        if (isWindowsDesktop) {
          final tabs =
              (jsonDecode(await desktopRequest('restore', jsonEncode(data)))
                      as List)
                  .map((m) => DateTime.parse(m as String))
                  .toList();
          await storage.load();
          if (mounted) {
            setState(() {
              habits = restored;
              monthTabs = tabs;
              if (!tabs.contains(month) && tabs.isNotEmpty) month = tabs.last;
            });
          }
          message('Backup restored.');
          return;
        }
        await persist(() => habits = restored);
      }
    } catch (e) {
      message('Unable to restore. Choose a valid TrackVerse JSON backup.');
    }
  }

  @override
  Widget build(BuildContext context) => needsWelcome
      ? WelcomeScreen(
          busy: cloudBusy,
          error: cloudError,
          onGoogle: () => cloudAction('googleSignIn', '', true),
          onLocal: () => cloudAction('cloudOnboarded', '', false),
          onCancel: () => desktopRequest('cancelGoogleSignIn'),
        )
      : LayoutBuilder(
          builder: (context, constraints) {
            final desktop = constraints.maxWidth >= 1000;
            return Scaffold(
              body: Row(
                children: [
                  if (desktop) sidebar(),
                  Expanded(
                    child: Column(
                      children: [
                        topbar(desktop),
                        if (cloudBusy)
                          Semantics(
                            liveRegion: true,
                            label: cloudProgress ?? 'Updating trackers',
                            child: const LinearProgressIndicator(minHeight: 2),
                          ),
                        Expanded(
                          child: loading
                              ? Center(child: CircularProgressIndicator())
                              : loadError != null
                              ? Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(32),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(loadError!),
                                        SizedBox(height: 16),
                                        FilledButton(
                                          onPressed: init,
                                          child: Text('Try again'),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : SingleChildScrollView(
                                  padding: EdgeInsets.all(desktop ? 34 : 18),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: 1600),
                                    child: page == 2
                                        ? settings()
                                        : content(desktop),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              bottomNavigationBar: desktop
                  ? null
                  : NavigationBar(
                      selectedIndex: page,
                      onDestinationSelected: (i) => setState(() => page = i),
                      destinations: [
                        NavigationDestination(
                          icon: Icon(Icons.grid_view_rounded),
                          label: 'Overview',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.insights_outlined),
                          label: 'Insights',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          label: 'Settings',
                        ),
                      ],
                    ),
            );
          },
        );
  Widget sidebar() => Container(
    width: 216,
    decoration: BoxDecoration(
      color: colors.surface,
      border: Border(right: BorderSide(color: line)),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(25, 33, 20, 38),
                  child: Row(
                    children: [
                      brand(),
                      SizedBox(width: 10),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'TrackVerse',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.7,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(left: 28, bottom: 13),
                  child: Text(
                    'WORKSPACE',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
                navItem(0, Icons.space_dashboard_outlined, 'Overview'),
                navItem(1, Icons.bar_chart_rounded, 'Insights'),
                SizedBox(height: 32),
                Padding(
                  padding: EdgeInsets.only(left: 28, bottom: 16),
                  child: Text(
                    'YOUR SPACE',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 27),
                  child: Row(
                    children: [
                      Icon(Icons.circle, size: 7, color: Color(0xFF57AA90)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          activeProfile['alias'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: muted),
                        ),
                      ),
                      Text(
                        '${habits.length}',
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 26),
                Padding(
                  padding: EdgeInsets.only(left: 28, bottom: 8),
                  child: Text(
                    'WIDGETS',
                    style: TextStyle(
                      color: muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.6,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: Material(
                    color: colors.surface,
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      leading: Icon(
                        Icons.timer_outlined,
                        color: purple,
                        size: 21,
                      ),
                      title: Text('Pomodoro', style: TextStyle(fontSize: 13)),
                      subtitle: Text(
                        'Make time for a habit',
                        style: TextStyle(color: muted, fontSize: 10),
                      ),
                      onTap: () async {
                        try {
                          if (isWindowsDesktop) {
                            await desktopRequest('openPomodoro');
                          } else {
                            message(
                              'The floating timer is available in the Windows app.',
                            );
                          }
                        } catch (_) {
                          message('Could not open the focus timer.');
                        }
                      },
                    ),
                  ),
                ),
                Spacer(),
                Padding(
                  padding: EdgeInsets.all(18),
                  child: Container(
                    padding: EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: colors.raised,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.spa_outlined, color: purple, size: 24),
                        SizedBox(height: 12),
                        Text(
                          'Small steps.\nExtraordinary you.',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            height: 1.6,
                          ),
                        ),
                        SizedBox(height: 7),
                        Text(
                          'Build a little better, every day.',
                          style: TextStyle(
                            color: muted,
                            fontSize: 11,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                navItem(2, Icons.settings_outlined, 'Settings'),
                Divider(height: 25),
                Padding(
                  padding: EdgeInsets.fromLTRB(25, 0, 20, 25),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: colors.selected,
                        child:
                            cloud['connected'] == true &&
                                (cloud['identity'] as Map?)?['photo'] != null
                            ? ClipOval(
                                child: Image.memory(
                                  base64Decode(
                                    cloud['identity']['photo'] as String,
                                  ),
                                  width: 34,
                                  height: 34,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Icon(
                                    Icons.person_outline,
                                    color: purple,
                                    size: 19,
                                  ),
                                ),
                              )
                            : Icon(
                                Icons.person_outline,
                                color: purple,
                                size: 19,
                              ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              cloud['connected'] == true
                                  ? ((cloud['identity'] as Map?)?['name']
                                            as String? ??
                                        'My workspace')
                                  : 'My workspace',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              cloud['online'] == true ? 'Online' : 'Offline',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: muted, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.unfold_more, size: 16, color: muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  Widget brand() => Container(
    width: 31,
    height: 31,
    decoration: BoxDecoration(
      color: const Color(0xFF394047),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Icon(
      Icons.stacked_line_chart_rounded,
      color: Colors.white,
      size: 23,
    ),
  );
  Widget navItem(int index, IconData icon, String title) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 13, vertical: 3),
    child: Material(
      color: page == index ? colors.selected : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => page = index),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 19, color: page == index ? purple : muted),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: page == index
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: page == index ? purple : muted,
                  ),
                ),
              ),
              if (page == index) ...[
                SizedBox(width: 6),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: purple,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
  Widget topbar(bool desktop) => Container(
    height: 75,
    padding: EdgeInsets.symmetric(horizontal: desktop ? 35 : 18),
    decoration: BoxDecoration(
      color: colors.surface,
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: CustomPaint(
      painter: NavCurvePainter(consistencyValues, colors.accent),
      child: Row(
        children: [
          if (!desktop) ...[brand(), SizedBox(width: 10)],
          if (desktop && isWindowsDesktop)
            trackerSelector()
          else
            Text(
              desktop ? 'Workspace' : 'TrackVerse',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          if (desktop)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 13),
              child: Text('/', style: TextStyle(color: muted)),
            ),
          if (desktop)
            Text(
              ['Overview', 'Insights', 'Settings'][page],
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          Spacer(),
          if (desktop)
            Text(
              'Make room for better habits.',
              style: TextStyle(color: muted, fontSize: 11),
            ),
          SizedBox(width: 20),
          IconButton(
            tooltip: colors.dark
                ? 'Switch to light mode'
                : 'Switch to dark mode',
            onPressed: () => changeAppearance(
              colors.dark ? ThemeMode.light : ThemeMode.dark,
            ),
            icon: Icon(
              colors.dark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 19,
              color: muted,
            ),
          ),
          SizedBox(width: 10),
          Tooltip(
            message: (kIsWeb && !isWindowsDesktop)
                ? 'Browser preview · browser storage'
                : 'Private by design · saved in SQLite on this device',
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                border: Border.all(color: line),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 14,
                    color: Color(0xFF69A28D),
                  ),
                  if (desktop) ...[
                    SizedBox(width: 7),
                    Text(
                      (kIsWeb && !isWindowsDesktop)
                          ? 'Browser preview'
                          : 'Local & private',
                      style: TextStyle(fontSize: 10, color: muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Widget content(bool desktop) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              page == 1
                  ? 'Your progress, in perspective.'
                  : 'Your daily rituals.',
              style: TextStyle(
                fontSize: desktop ? 22 : 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -.5,
              ),
            ),
          ),
          if (desktop) monthPicker(),
        ],
      ),
      SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, c) {
          final quote = Container(
            width: double.infinity,
            padding: EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.raised,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.format_quote_rounded, color: purple, size: 20),
                SizedBox(height: 6),
                Text(
                  'Great things are done by a series of small things.',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                    letterSpacing: -.5,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'ONE DAY. ONE HABIT. ONE STEP FORWARD.',
                  style: TextStyle(
                    fontSize: 9,
                    color: muted,
                    letterSpacing: 1.2,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Your pace is your own. Keep showing up.',
                  style: TextStyle(fontSize: 10, color: muted),
                ),
              ],
            ),
          );
          return c.maxWidth > 800
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 9, child: quote),
                    SizedBox(width: 12),
                    Expanded(flex: 11, child: kpiGrid()),
                  ],
                )
              : Column(children: [quote, SizedBox(height: 16), kpiGrid()]);
        },
      ),
      SizedBox(height: 14),
      monthTabBar(),
      SizedBox(height: 16),
      if (page == 1) ...[
        FocusInsights(key: ValueKey(activeProfile['id']), month: month),
        SizedBox(height: 20),
      ],
      if (page == 0) ...[
        habitGrid(),
        SizedBox(height: 20),
        weeklySummary(),
        StreakCard(
          habits: habits,
          now: DateTime.now(),
          busy: busy,
          onRepair: (id) async {
            if (busy) return;
            final before = habits
                .map(
                  (h) => Habit.fromJson(
                    jsonDecode(jsonEncode(h.toJson())) as Map<String, dynamic>,
                  ),
                )
                .toList();
            setState(() => busy = true);
            try {
              purchaseRepair(habits, id, DateTime.now());
              await storage.save(habits);
              if (mounted) {
                message('Streak repaired. Completed days stay unchanged.');
              }
            } catch (e) {
              habits = before;
              if (mounted) message(e.toString());
            } finally {
              if (mounted) setState(() => busy = false);
            }
          },
        ),

        SizedBox(height: 20),
      ],

      SizedBox(height: 20),
      LayoutBuilder(
        builder: (context, c) => c.maxWidth > 800
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 16, child: progressChart()),
                    SizedBox(width: 20),
                    Expanded(flex: 10, child: progressBreakdown()),
                  ],
                ),
              )
            : Column(
                children: [
                  progressChart(),
                  SizedBox(height: 16),
                  progressBreakdown(),
                ],
              ),
      ),

      SizedBox(height: 18),
      Text(
        'Your habits, your pace. Saved locally in SQLite.',
        style: TextStyle(fontSize: 10, color: muted),
      ),
    ],
  );
  Widget kpiGrid() => LayoutBuilder(
    builder: (context, c) => Wrap(
      spacing: 16,
      runSpacing: 16,
      children: [
        stat(
          'Completion rate',
          '${(rate * 100).round()}%',
          'Of scheduled check-ins so far',
          Icons.donut_large,
          0,
          c.maxWidth,
        ),
        stat(
          'Total check-ins',
          completed.toString(),
          'Moments you showed up',
          Icons.check_circle_outline,
          1,
          c.maxWidth,
        ),
        stat(
          'Best current streak',
          bestStreak.toString() + (bestStreak == 1 ? ' day' : ' days'),
          'Across this month’s habits',
          Icons.local_fire_department_outlined,
          2,
          c.maxWidth,
        ),
        stat(
          'Active habits',
          monthlyHabits.length.toString(),
          'In this month',
          Icons.layers_outlined,
          3,
          c.maxWidth,
        ),
      ],
    ),
  );
  Widget addButton() => FilledButton.icon(
    onPressed: busy ? null : () => editHabit(),
    icon: Icon(Icons.add, size: 17),
    label: Text(
      'New habit',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );
  Widget monthTabBar() => Container(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: monthTabs.map((m) {
                final selected = m == month;
                return Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () => selectMonth(m),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(9),
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? colors.selected : Colors.transparent,
                        border: Border(
                          bottom: BorderSide(
                            color: selected ? purple : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.table_chart_outlined,
                            size: 14,
                            color: selected ? purple : muted,
                          ),
                          SizedBox(width: 8),
                          Text(
                            '${months[m.month - 1].substring(0, 3)} ${m.year.toString().padLeft(4, '0')}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: selected ? purple : muted,
                            ),
                          ),
                          if (m.isAfter(DateTime(now.year, now.month)))
                            IconButton(
                              tooltip:
                                  'Delete ${months[m.month - 1]} ${m.year}',
                              constraints: BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: busy ? null : () => deleteMonth(m),
                              icon: Icon(Icons.close, size: 14, color: muted),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        IconButton(
          onPressed: busy ? null : addMonth,
          tooltip: 'Add month',
          icon: Icon(Icons.add_circle_outline, size: 21, color: purple),
        ),
      ],
    ),
  );
  Widget weeklySummary() => LayoutBuilder(
    builder: (context, c) {
      final count = (end.day / 7).ceil();
      final width = c.maxWidth > 850
          ? (c.maxWidth - 14 * (count - 1)) / count
          : (c.maxWidth - 14) / 2;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: List.generate(count, (i) {
          final start = DateTime(month.year, month.month, i * 7 + 1);
          final finish = DateTime(
            month.year,
            month.month,
            math.min((i + 1) * 7, end.day),
          );
          final cutoff = finish.isAfter(now) ? now : finish;
          final possible = habits.fold(
            0,
            (n, h) => n + h.opportunities(start, cutoff),
          );
          final done = habits.fold(
            0,
            (n, h) => n + h.completions(start, cutoff),
          );
          final r = possible == 0 ? 0.0 : done / possible;
          final color = weekColors[i % weekColors.length];
          return Container(
            width: width,
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'WEEK ${i + 1}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .8,
                        ),
                      ),
                    ),
                    Text(
                      '${start.day}–${finish.day}',
                      style: TextStyle(fontSize: 9, color: muted),
                    ),
                  ],
                ),
                SizedBox(height: 16),
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 60,
                        height: 60,
                        child: CircularProgressIndicator(
                          value: r,
                          strokeWidth: 6,
                          strokeCap: StrokeCap.round,
                          color: color,
                          backgroundColor: color.withValues(alpha: .1),
                        ),
                      ),
                      Text(
                        '${(r * 100).round()}%',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 13),
                Text(
                  start.isAfter(now)
                      ? 'Up next'
                      : '$done of $possible check-ins',
                  style: TextStyle(color: muted, fontSize: 10),
                ),
              ],
            ),
          );
        }),
      );
    },
  );
  Widget monthPicker() => Container(
    decoration: BoxDecoration(
      color: colors.surface,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous month',
          onPressed: () => changeMonth(-1),
          icon: Icon(Icons.chevron_left, size: 17),
        ),
        Icon(Icons.calendar_today_outlined, size: 13, color: purple),
        SizedBox(width: 9),
        Text(
          '${months[month.month - 1]} ${month.year}',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        IconButton(
          tooltip: 'Next month',
          onPressed: () => changeMonth(1),
          icon: Icon(Icons.chevron_right, size: 17),
        ),
      ],
    ),
  );
  Widget stat(
    String label,
    String value,
    String sub,
    IconData icon,
    int color,
    double width,
  ) {
    final col = habitColors[color];
    return Container(
      width: width < 360 ? width : (width - 16) / 2,
      padding: EdgeInsets.all(10),
      decoration: box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: TextStyle(color: muted, fontSize: 9)),
              ),
              Icon(icon, color: col, size: 13),
              SizedBox(width: 10),
              Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.5,
                ),
              ),
            ],
          ),
          SizedBox(height: 4),
          Text(sub, style: TextStyle(color: muted, fontSize: 9)),
        ],
      ),
    );
  }

  BoxDecoration box() => BoxDecoration(
    color: colors.surface,
    borderRadius: BorderRadius.circular(13),
    border: Border.all(color: line),
  );
  Widget habitControls() => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: math.max(c.maxWidth, 540 + appearance.fontStep.clamp(0, 4) * 45),
        child: Row(
          children: [
            SizedBox(
              width: 200,
              height: 40,
              child: TextField(
                controller: searchController,
                onChanged: (v) => setState(() => query = v),
                style: TextStyle(fontSize: 11),
                decoration: InputDecoration(
                  hintText: 'Find a habit…',
                  prefixIcon: Icon(Icons.search, size: 16),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
              ),
            ),
            SizedBox(width: 10),
            PopupMenuButton<String>(
              tooltip: 'Filter by category',
              initialValue: category,
              onSelected: (v) => setState(() => category = v),
              itemBuilder: (_) => [
                'All habits',
                ...monthlyHabits.map((h) => h.category).toSet(),
              ].map((s) => PopupMenuItem(value: s, child: Text(s))).toList(),
              child: Container(
                height: 40,
                padding: EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  border: Border.all(color: line),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.filter_list, size: 15, color: muted),
                    SizedBox(width: 7),
                    Text(category, style: TextStyle(fontSize: 11)),
                    SizedBox(width: 7),
                    Icon(Icons.expand_more, size: 15, color: muted),
                  ],
                ),
              ),
            ),
            Spacer(),
            SizedBox(width: 12),
            addButton(),
          ],
        ),
      ),
    ),
  );
  Widget habitGrid() => Container(
    decoration: box(),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(23, 18, 17, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 8,
                children: [
                  Text(
                    'Habit tracker',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  SizedBox(width: 9),
                  pill('${visible.length} habits'),
                ],
              ),
              SizedBox(height: 12),
              habitControls(),
            ],
          ),
        ),
        if (monthlyHabits.isEmpty)
          emptyState()
        else if (visible.isEmpty)
          Padding(
            padding: EdgeInsets.all(35),
            child: Center(child: Text('No habits match your search.')),
          )
        else
          gridBody(),
        Container(
          padding: EdgeInsets.symmetric(horizontal: 23, vertical: 14),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: line)),
          ),
          child: Wrap(
            spacing: 22,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.touch_app_outlined, size: 13, color: muted),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Only today is editable. Past days are locked.',
                      style: TextStyle(color: muted, fontSize: 10),
                    ),
                  ),
                ],
              ),
              legend(weekColors.first.withValues(alpha: .65), 'Completed'),
              legend(colors.border, 'Not completed'),
              Text(
                '—  Not scheduled / upcoming',
                style: TextStyle(fontSize: 10, color: muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget pill(String text) => Container(
    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: colors.raised,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      text,
      style: TextStyle(color: purple, fontSize: 9, fontWeight: FontWeight.w500),
    ),
  );
  Widget legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      SizedBox(width: 6),
      Flexible(
        child: Text(label, style: TextStyle(color: muted, fontSize: 10)),
      ),
    ],
  );
  Widget emptyState() => Padding(
    padding: EdgeInsets.all(35),
    child: Center(
      child: Column(
        children: [
          Container(
            padding: EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.raised,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.spa_outlined, color: purple, size: 30),
          ),
          SizedBox(height: 16),
          Text(
            'Your next chapter starts small.',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 8),
          Text(
            'Add your first habit and make a little space for yourself.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    ),
  );
  Widget gridBody() => TrackerGrid(
    habits: visible,
    month: month,
    now: now,
    busy: busy,
    onToggle: toggleCheckIn,
    onManage: (h, s) => s == 'edit' ? editHabit(h) : deleteHabit(h),
  );

  List<double?> get consistencyValues => List.generate(end.day, (i) {
    final d = DateTime(month.year, month.month, i + 1);
    final scheduled = habits.where((h) => h.scheduled(d)).length;
    return d.isAfter(now) || scheduled == 0
        ? null
        : habits.where((h) => h.scheduled(d) && h.done(d)).length / scheduled;
  });
  Widget progressChart() {
    final values = consistencyValues;
    return Container(
      padding: EdgeInsets.all(23),
      decoration: box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'The consistency curve',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              legend(purple, 'Daily completion'),
            ],
          ),
          SizedBox(height: 7),
          Text(
            'A little effort, a lasting difference.',
            style: TextStyle(color: muted, fontSize: 10),
          ),
          SizedBox(height: 25),
          SizedBox(
            height: 170,
            child: CustomPaint(
              painter: ProgressPainter(
                values,
                dark: colors.dark,
                fontSize: MediaQuery.textScalerOf(context).scale(10),
                fontFamily: appearance.fontFamily,
              ),
              size: Size.infinite,
            ),
          ),
          SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('01', style: TextStyle(color: muted, fontSize: 9)),
              Text(
                '${months[month.month - 1]} ${month.year}',
                style: TextStyle(color: muted, fontSize: 9),
              ),
              Text('${end.day}', style: TextStyle(color: muted, fontSize: 9)),
            ],
          ),
        ],
      ),
    );
  }

  Widget progressBreakdown() {
    final scheduled = habits.where((h) => h.scheduled(now)).length;
    final done = habits.where((h) => h.scheduled(now) && h.done(now)).length;
    return Container(
      padding: EdgeInsets.all(23),
      decoration: box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Today, at a glance',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 7),
          Text(
            '${months[now.month - 1]} ${now.day} · One step at a time',
            style: TextStyle(color: muted, fontSize: 10),
          ),
          SizedBox(height: 22),
          Row(
            children: [
              SizedBox(
                width: 113,
                height: 113,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 105,
                      height: 105,
                      child: CircularProgressIndicator(
                        value: scheduled == 0 ? 0 : done / scheduled,
                        strokeWidth: 10,
                        strokeCap: StrokeCap.round,
                        backgroundColor: colors.selected,
                        color: purple,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$done/$scheduled',
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                          ),
                        ),
                        Text(
                          'habits done',
                          style: TextStyle(fontSize: 9, color: muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    legend(purple, '$done completed'),
                    SizedBox(height: 15),
                    legend(colors.selected, '${scheduled - done} to go'),
                    SizedBox(height: 18),
                    Text(
                      scheduled > 0 && done == scheduled
                          ? 'A full circle. Well done!'
                          : 'You’re building momentum.',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget settings() => SettingsPage(
    trackerName: activeProfile['alias'] as String,
    connected: cloud['connected'] == true,
    busy: busy,
    browserOnly: kIsWeb && !isWindowsDesktop,
    onMode: changeAppearance,
    onFontStep: changeFontSize,
    onExport: exportData,
    onRestore: importData,
    cloudPanel: isWindowsDesktop
        ? CloudPanel(
            state: cloud,
            busy: cloudBusy,
            progress: cloudProgress,
            action: cloudAction,
            onCreate: createTracker,
            onRename: renameTracker,
            embedded: true,
          )
        : null,
  );
}

class MonthDialog extends StatefulWidget {
  final DateTime initial;
  const MonthDialog({super.key, required this.initial});
  @override
  State<MonthDialog> createState() => _MonthDialogState();
}

class _MonthDialogState extends State<MonthDialog> {
  late int selectedMonth = widget.initial.month;
  late final year = TextEditingController(text: '${widget.initial.year}');
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('A fresh month. A fresh page.'),
    content: SizedBox(
      width: 340,
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Habits carry forward. Check-ins stay with their dates.',
              style: TextStyle(color: muted, fontSize: 12, height: 1.6),
            ),
            const SizedBox(height: 22),
            DropdownButtonFormField<int>(
              initialValue: selectedMonth,
              decoration: const InputDecoration(labelText: 'Month'),
              items: List.generate(
                12,
                (i) => DropdownMenuItem(value: i + 1, child: Text(months[i])),
              ),
              onChanged: (v) => selectedMonth = v!,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: year,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: const InputDecoration(labelText: 'Year'),
              validator: (v) {
                final n = int.tryParse(v ?? '');
                return n == null || n < 1900 || n > 9999
                    ? 'Enter a year from 1900 to 9999.'
                    : null;
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(
              context,
              DateTime(int.parse(year.text), selectedMonth),
            );
          }
        },
        child: const Text('Add month'),
      ),
    ],
  );
}

class HabitDialog extends StatefulWidget {
  final Habit? existing;
  final DateTime now;
  final DateTime? month;
  final List<DateTime> monthTabs;
  const HabitDialog({
    super.key,
    this.existing,
    required this.now,
    this.month,
    this.monthTabs = const [],
  });
  @override
  State<HabitDialog> createState() => _HabitDialogState();
}

class _HabitDialogState extends State<HabitDialog> {
  late String priority = widget.existing?.priority ?? 'medium';
  bool allMonths = false;
  final form = GlobalKey<FormState>();
  late final TextEditingController target = TextEditingController(
    text: '${widget.existing?.dailyTarget ?? 1}',
  );
  late bool remindersEnabled = widget.existing?.reminder?['enabled'] == true;
  late String reminderTime =
      widget.existing?.reminder?['time'] as String? ?? '09:00';
  late int reminderInterval =
      widget.existing?.reminder?['interval'] as int? ?? 60;
  late final TextEditingController name = TextEditingController(
    text: widget.existing?.name,
  );
  late String category = widget.existing?.category ?? 'Wellness';
  late int color = widget.existing?.color ?? 0,
      icon = widget.existing?.icon ?? 0;
  late Set<int> weekdays = {
    ...widget.existing?.weekdays ?? {1, 2, 3, 4, 5, 6, 7},
  };
  @override
  void dispose() {
    name.dispose();
    target.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    title: Text(
      widget.existing == null
          ? 'Make space for a new habit.'
          : 'Refine your habit.',
      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Start small. Make it yours.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 22),
              TextFormField(
                controller: name,
                autofocus: true,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Habit name',
                  hintText: 'e.g. Read 20 pages',
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Give your habit a name.'
                    : null,
              ),
              const SizedBox(height: 13),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: {...habitCategories, category}
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => setState(() => category = v!),
              ),
              const SizedBox(height: 20),
              PriorityField(
                value: priority,
                onChanged: (v) => setState(() => priority = v),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: target,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Daily target',
                  suffixText: 'times / day',
                  helperText: 'Complete this many times to finish the day.',
                ),
                validator: (v) {
                  final number = int.tryParse(v ?? '');
                  return number == null || number < 1 || number > 99
                      ? 'Choose a target from 1 to 99.'
                      : null;
                },
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Remind me'),
                subtitle: const Text(
                  'Repeat until today’s target is complete.',
                ),
                value: remindersEnabled,
                onChanged: (value) => setState(() => remindersEnabled = value),
              ),
              if (remindersEnabled) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule_outlined),
                  title: const Text('First reminder'),
                  subtitle: Text(
                    TimeOfDay(
                      hour: int.parse(reminderTime.split(':')[0]),
                      minute: int.parse(reminderTime.split(':')[1]),
                    ).format(context),
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      final parts = reminderTime.split(':');
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: int.parse(parts[0]),
                          minute: int.parse(parts[1]),
                        ),
                      );
                      if (selected != null && mounted) {
                        setState(
                          () => reminderTime =
                              '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}',
                        );
                      }
                    },
                    child: const Text('Change'),
                  ),
                ),
                DropdownButtonFormField<int>(
                  initialValue: reminderInterval,
                  decoration: const InputDecoration(labelText: 'Repeat every'),
                  items:
                      ({5, 15, 30, 60, 120, 180, 240, reminderInterval}.toList()
                            ..sort())
                          .map(
                            (minutes) => DropdownMenuItem(
                              value: minutes,
                              child: Text(
                                minutes < 60
                                    ? '$minutes minutes'
                                    : minutes % 60 == 0
                                    ? '${minutes ~/ 60} hour${minutes == 60 ? '' : 's'}'
                                    : '$minutes minutes',
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (value) =>
                      setState(() => reminderInterval = value!),
                ),
                const SizedBox(height: 10),
                Text(
                  isWindowsDesktop
                      ? 'On scheduled days, reminders repeat until you finish or the day ends. Closing the window keeps TrackVerse in the tray. Quit stops reminders; open TrackVerse again after restarting Windows. Windows notification settings apply.'
                      : 'Windows desktop notifications are available in the installed app while TrackVerse is running. This preview saves your reminder settings.',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
              ],
              const SizedBox(height: 22),
              if (widget.existing == null) ...[
                Text(
                  'Add to',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('This month only'),
                      selected: !allMonths,
                      onSelected: (_) => setState(() => allMonths = false),
                    ),
                    ChoiceChip(
                      label: Text('All months'),
                      selected: allMonths,
                      onSelected: (_) => setState(() => allMonths = true),
                    ),
                  ],
                ),
                SizedBox(height: 20),
              ],
              const Text(
                'Repeat on',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: List.generate(
                  7,
                  (i) => FilterChip(
                    label: Text(
                      ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
                      style: const TextStyle(fontSize: 10),
                    ),
                    showCheckmark: false,
                    selected: weekdays.contains(i + 1),
                    onSelected: (on) => setState(
                      () => on ? weekdays.add(i + 1) : weekdays.remove(i + 1),
                    ),
                  ),
                ),
              ),
              if (weekdays.isEmpty)
                const Text(
                  'Select at least one day.',
                  style: TextStyle(color: Colors.red, fontSize: 11),
                ),
              const SizedBox(height: 20),
              const Text(
                'Color & icon',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Wrap(
                runSpacing: 10,
                children: List.generate(
                  habitColors.length,
                  (i) => Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: InkWell(
                      onTap: () => setState(() => color = i),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: habitColors[i],
                          shape: BoxShape.circle,
                        ),
                        child: color == i
                            ? const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 17,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 5,
                children: List.generate(
                  habitIcons.length,
                  (i) => IconButton(
                    tooltip: habitIconNames[i],
                    onPressed: () => setState(() => icon = i),
                    style: IconButton.styleFrom(
                      backgroundColor: icon == i
                          ? habitColors[color].withValues(alpha: .15)
                          : Colors.transparent,
                    ),
                    icon: Icon(
                      habitIcons[i],
                      color: icon == i ? habitColors[color] : muted,
                      size: 21,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 22),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (form.currentState!.validate() && weekdays.isNotEmpty) {
            final habit = Habit(
              id:
                  widget.existing?.id ??
                  DateTime.now().microsecondsSinceEpoch.toString(),
              name: name.text.trim(),
              category: category,
              color: color,
              icon: icon,
              created: widget.existing?.created ?? widget.now,
              weekdays: weekdays,
              checks: {...?widget.existing?.checks},
              priority: priority,
              priorityHistory: widget.existing == null
                  ? null
                  : {
                      ...widget.existing!.priorityHistory,
                      if (priority != widget.existing!.priority)
                        dayKey(
                          DateTime(
                            widget.now.year,
                            widget.now.month,
                            widget.now.day + 1,
                          ),
                        ): priority,
                    },
              rewards: {...?widget.existing?.rewards},
              repairs: {...?widget.existing?.repairs},
              dailyTarget: int.parse(target.text),
              dailyCounts: {...?widget.existing?.dailyCounts},
              reminder: {
                'enabled': remindersEnabled,
                'time': reminderTime,
                'interval': reminderInterval,
              },
              months: widget.existing != null
                  ? widget.existing!.months
                  : (allMonths
                        ? widget.monthTabs.map(monthKey).toSet()
                        : {monthKey(widget.month ?? widget.now)}),
            );
            if (widget.existing != null && habit.scheduled(widget.now)) {
              habit.setCount(widget.now, widget.existing!.countOn(widget.now));
            }
            Navigator.pop(context, habit);
          }
        },
        child: Text(widget.existing == null ? 'Create habit' : 'Save changes'),
      ),
    ],
  );
}

class NavCurvePainter extends CustomPainter {
  final List<double?> values;
  final Color color;
  NavCurvePainter(this.values, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      if (values[i] != null) {
        points.add(
          Offset(
            size.width * i / (values.length - 1),
            size.height * (.84 - values[i]! * .65),
          ),
        );
      }
    }
    if (points.isEmpty) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i], mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(path)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .09), color.withValues(alpha: .015)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: .16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (points.length == 1) {
      canvas.drawCircle(
        points.first,
        2,
        Paint()..color = color.withValues(alpha: .2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant NavCurvePainter oldDelegate) => true;
}

class ProgressPainter extends CustomPainter {
  final List<double?> values;
  final bool dark;
  final double fontSize;
  final String fontFamily;
  ProgressPainter(
    this.values, {
    this.dark = false,
    this.fontSize = 8,
    this.fontFamily = 'Inter',
  });
  @override
  void paint(Canvas canvas, Size size) {
    final left = math.max(30.0, fontSize * 4),
        width = size.width - left,
        height = size.height - 10;
    final grid = Paint()
      ..color = appearance.preset.palette(
        dark ? Brightness.dark : Brightness.light,
      )['border']!
      ..strokeWidth = 1;
    for (var i = 0; i < 5; i++) {
      final y = height * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      final t = TextPainter(
        text: TextSpan(
          text: '${100 - i * 25}%',
          style: TextStyle(
            fontSize: fontSize,
            color: appearance.preset.palette(
              dark ? Brightness.dark : Brightness.light,
            )['muted'],
            fontFamily: fontFamily,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, Offset(0, y - 4));
    }
    final stroke = Paint()
      ..color = appearance.preset.palette(
        dark ? Brightness.dark : Brightness.light,
      )['accent']!
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      if (values[i] == null) continue;
      points.add(
        Offset(
          left + width * i / (values.length - 1),
          height * (1 - values[i]!),
        ),
      );
    }
    if (points.isEmpty) return;
    path.moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(path)
      ..lineTo(points.last.dx, height)
      ..lineTo(points.first.dx, height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            appearance.preset
                .palette(dark ? Brightness.dark : Brightness.light)['accent']!
                .withValues(alpha: .15),
            appearance.preset
                .palette(dark ? Brightness.dark : Brightness.light)['accent']!
                .withValues(alpha: .01),
          ],
        ).createShader(Rect.fromLTWH(left, 0, width, height)),
    );
    canvas.drawPath(path, stroke);
    canvas.drawCircle(
      points.last,
      4,
      Paint()
        ..color = appearance.preset.palette(
          dark ? Brightness.dark : Brightness.light,
        )['accent']!,
    );
    canvas.drawCircle(
      points.last,
      2,
      Paint()
        ..color = appearance.preset.palette(
          dark ? Brightness.dark : Brightness.light,
        )['surface']!,
    );
  }

  @override
  bool shouldRepaint(covariant ProgressPainter oldDelegate) => true;
}
