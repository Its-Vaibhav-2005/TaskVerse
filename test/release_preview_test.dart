import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trackverse/appearance.dart';
import 'package:trackverse/main.dart';
import 'package:trackverse/model.dart';
import 'package:trackverse/mobile/app.dart';
import 'package:trackverse/mobile/controller.dart';
import 'package:trackverse/mobile/store.dart';
import 'package:trackverse/storage_native.dart';
import 'mobile_ui_test.dart' show MemoryStore;

List<Habit> sample() {
  final now = DateTime.now();
  final h = Habit(
    id: 'preview-read',
    name: 'Read 10 pages',
    category: 'Learning',
    color: 0,
    icon: 0,
    created: DateTime(now.year, now.month, now.day - 8),
    priority: 'high',
  );
  for (var i = 8; i >= 2; i--) {
    final day = DateTime(now.year, now.month, now.day - i);
    h.setCount(day, 1);
    h.award(day);
  }
  final walk = Habit(
    id: 'preview-walk',
    name: 'Evening walk',
    category: 'Fitness',
    color: 1,
    icon: 3,
    created: h.created,
    priority: 'medium',
  );
  final water = Habit(
    id: 'preview-water',
    name: 'Drink water',
    category: 'Wellness',
    color: 3,
    icon: 1,
    created: h.created,
    dailyTarget: 8,
    priority: 'low',
  );
  water.setCount(now, 3);
  return [h, walk, water];
}

class PreviewStorage extends HabitStorage {
  final List<Habit> items;
  PreviewStorage(this.items);
  @override
  Future<void> open() async {}
  @override
  Future<List<Habit>> load() async => items;
  @override
  Future<List<DateTime>> loadMonths() async => [
    DateTime(DateTime.now().year, DateTime.now().month),
  ];
  @override
  Future<void> close() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Habit> sqliteHabits;
  late Map<String, dynamic> sqliteSnapshot;
  setUpAll(() async {
    final folder = Directory('.local-data/previews-2.10.0');
    await folder.create(recursive: true);
    final storage = HabitStorage(
      databasePath: '${folder.absolute.path}/windows-sample.sqlite3',
    );
    await storage.open();
    await storage.save(sample());
    await storage.saveMonths([
      DateTime(DateTime.now().year, DateTime.now().month),
    ]);
    sqliteHabits = await storage.load();
    await storage.close();
    final mobile = MobileStore();
    await mobile.open(path: '${folder.absolute.path}/android-sample.sqlite3');
    await mobile.save(
      MobileWorkspace('preview', {
        'format': 'trackverse',
        'version': 2,
        'alias': 'Preview · sample habits',
        'habits': sqliteHabits.map((h) => h.toJson()).toList(),
        'months': [monthKey(DateTime.now())],
        'focusSessions': [],
      }, {}),
    );
    await mobile.close();
    await mobile.open(path: '${folder.absolute.path}/android-sample.sqlite3');
    sqliteSnapshot = (await mobile.load()).first.snapshot;
    await mobile.close();
    await File(
      '${folder.path}/sample-backup.json',
    ).writeAsString(jsonEncode(sqliteSnapshot));
  });
  testWidgets(
    'Render actual desktop and Android interfaces for release review',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final loader = FontLoader('Inter')
        ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
      await loader.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      Future<void> capture(String name) async {
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final render =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await render.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File('.local-data/previews-2.10.0/$name.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      tester.view.physicalSize = const Size(1440, 1100);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: trackVerseTheme(Brightness.light),
            home: Home(storage: PreviewStorage(sqliteHabits)),
          ),
        ),
      );
      await capture('windows');
      for (final size in [
        const Size(1000, 600),
        const Size(600, 800),
        const Size(1920, 1080),
      ]) {
        tester.view.physicalSize = size;
        await capture('windows-${size.width.toInt()}');
      }
      tester.view.physicalSize = const Size(1440, 1100);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Your streak'));
      await capture('windows-streak');
      await tester.pumpWidget(const SizedBox.shrink());
      final store = MemoryStore();
      final controller = MobileController(store: store);
      final w = MobileWorkspace('preview', {
        'format': 'trackverse',
        'version': 1,
        'alias': 'Preview · sample habits',
        'habits': sqliteSnapshot['habits'],
        'months': [monthKey(DateTime.now())],
        'focusSessions': [],
      }, {});
      await store.save(w);
      controller.active = w;
      controller.workspaces = [w];
      controller.loading = false;
      tester.view.physicalSize = const Size(430, 1100);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: trackVerseTheme(Brightness.light),
            home: MobileApp(controller: controller),
          ),
        ),
      );
      await capture('android');
      for (final size in [
        const Size(320, 740),
        const Size(360, 800),
        const Size(800, 600),
        const Size(1024, 800),
      ]) {
        tester.view.physicalSize = size;
        await capture('android-${size.width.toInt()}');
      }
      tester.view.physicalSize = const Size(430, 1100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Repair streak · 100 VP'));
      await tester.pumpAndSettle();
      await capture('android-repair');
      await tester.tap(find.textContaining('Read 10 pages ·'));
      await tester.pumpAndSettle();
      expect(controller.habits.first.repairs.length, 1);
      await capture('android-repaired');
      await tester.tap(find.byTooltip('Complete Read 10 pages'));
      await tester.pumpAndSettle();
      expect(controller.habits.first.rewards[dayKey(DateTime.now())], 30);
      await capture('android-celebration');
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(find.text('New habit'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Medium · 20 VP'));
      await capture('android-priority');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
    },
  );
}
