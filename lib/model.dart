import 'package:flutter/material.dart';

String dayKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
DateTime dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);
const habitColors = [
  Color(0xFF7660D3),
  Color(0xFF48A58B),
  Color(0xFFE0A54F),
  Color(0xFF6A9ACC),
  Color(0xFFD27D92),
  Color(0xFF4285C5),
  Color(0xFF00897B),
  Color(0xFF8E5DA8),
  Color(0xFFDB704C),
  Color(0xFF607D8B),
  Color(0xFFAD8056),
  Color(0xFFB25873),
  Color(0xFF6F9348),
  Color(0xFF5365A5),
  Color(0xFFB09633),
  Color(0xFF5B676D),
];
const habitIcons = [
  Icons.auto_stories_outlined,
  Icons.water_drop_outlined,
  Icons.self_improvement,
  Icons.directions_run,
  Icons.bedtime_outlined,
  Icons.edit_outlined,
  Icons.code,
  Icons.favorite_border,
  Icons.calculate_outlined,
  Icons.translate,
  Icons.music_note_outlined,
  Icons.movie_outlined,
  Icons.sports_esports_outlined,
  Icons.restaurant_outlined,
  Icons.candlestick_chart_outlined,
  Icons.nights_stay_outlined,
  Icons.fitness_center,
  Icons.shower_outlined,
  Icons.brush_outlined,
  Icons.piano_outlined,
  Icons.science_outlined,
  Icons.pets_outlined,
  Icons.cleaning_services_outlined,
  Icons.directions_bike,
  Icons.savings_outlined,
  Icons.work_outline,
];
const habitIconNames = [
  'Reading',
  'Water',
  'Mindfulness',
  'Running',
  'Bedtime',
  'Writing',
  'Coding',
  'Wellness',
  'Maths',
  'Languages',
  'Music',
  'Entertainment',
  'Gaming',
  'Cooking',
  'Trading',
  'Sleep',
  'Gym',
  'Hygiene',
  'Art',
  'Piano',
  'Science',
  'Pets',
  'Cleaning',
  'Cycling',
  'Savings',
  'Work',
];
const habitCategories = [
  'Wellness',
  'Learning',
  'Mindfulness',
  'Fitness',
  'Creativity',
  'Personal',
  'Entertainment',
  'Gaming',
  'Hygiene',
  'Cooking',
  'Finance',
  'Languages',
  'Music',
  'Sleep',
  'Work',
  'Relationships',
];
String monthKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-01';

class Habit {
  final String id;
  final String name;
  final String category;
  final int color;
  final int icon;
  final DateTime created;
  final Set<int> weekdays;
  final Set<String> checks;
  final int dailyTarget;
  final String priority;
  final Map<String, String> priorityHistory;
  final Map<String, int> rewards;
  final Map<String, String> repairs;
  String priorityOn(DateTime date) {
    final keys =
        priorityHistory.keys
            .where((k) => k.compareTo(dayKey(date)) <= 0)
            .toList()
          ..sort();
    return keys.isEmpty ? priority : priorityHistory[keys.last]!;
  }

  int pointsOn(DateTime date) => priorityOn(date) == 'high'
      ? 30
      : priorityOn(date) == 'low'
      ? 10
      : 20;
  int get rewardVP => pointsOn(DateTime.now());
  final Map<String, int> dailyCounts;
  final Map<String, dynamic>? reminder;
  Set<String>? months;
  Habit({
    required this.id,
    required this.name,
    required this.category,
    required this.color,
    required this.icon,
    required this.created,
    Set<int>? weekdays,
    Set<String>? checks,
    this.dailyTarget = 1,
    this.priority = 'medium',
    Map<String, String>? priorityHistory,
    Map<String, int>? rewards,
    Map<String, String>? repairs,
    Map<String, int>? dailyCounts,
    this.reminder,
    this.months,
  }) : weekdays = weekdays ?? {1, 2, 3, 4, 5, 6, 7},
       checks = checks ?? {},
       dailyCounts = dailyCounts ?? {},
       rewards = rewards ?? {for (final day in checks ?? <String>{}) day: 0},
       repairs = repairs ?? {},
       priorityHistory = priorityHistory ?? {dayKey(created): priority};
  int award(DateTime date) {
    final key = dayKey(date);
    if (!scheduled(date) || !done(date) || rewards.containsKey(key)) return 0;
    rewards[key] = pointsOn(date);
    return rewards[key]!;
  }

  int countOn(DateTime date) =>
      dailyCounts[dayKey(date)] ?? (done(date) ? dailyTarget : 0);
  void setCount(DateTime date, int count) {
    final key = dayKey(date);
    dailyCounts[key] = count.clamp(0, dailyTarget);
    if (count >= dailyTarget) {
      checks.add(key);
    } else {
      checks.remove(key);
    }
  }

  bool inMonth(DateTime date) =>
      months == null || months!.contains(monthKey(date));
  bool scheduled(DateTime date) =>
      inMonth(date) &&
      !dayOnly(date).isBefore(dayOnly(created)) &&
      weekdays.contains(date.weekday);
  bool done(DateTime date) => checks.contains(dayKey(date));
  int opportunities(DateTime start, DateTime end) {
    var n = 0;
    for (
      var d = dayOnly(start);
      !d.isAfter(dayOnly(end));
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (scheduled(d)) n++;
    }
    return n;
  }

  int completions(DateTime start, DateTime end) {
    var n = 0;
    for (
      var d = dayOnly(start);
      !d.isAfter(dayOnly(end));
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (scheduled(d) && done(d)) n++;
    }
    return n;
  }

  int streak(DateTime now) {
    var count = 0;
    var d = dayOnly(now);
    if (scheduled(d) && !done(d)) d = DateTime(d.year, d.month, d.day - 1);
    for (
      ;
      !d.isBefore(dayOnly(created));
      d = DateTime(d.year, d.month, d.day - 1)
    ) {
      if (!scheduled(d)) continue;
      if (!done(d) && !repairs.containsKey(dayKey(d))) break;
      if (done(d)) count++;
    }
    return count;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'color': color,
    'icon': icon,
    'created': dayKey(created),
    'weekdays': weekdays.toList(),
    'checks': checks.toList(),
    'months': months?.toList(),
    'dailyTarget': dailyTarget,
    'priority': priority,
    'priorityHistory': priorityHistory,
    'rewards': rewards,
    'repairs': repairs,
    'dailyCounts': dailyCounts,
    'reminder': reminder,
  };
  factory Habit.fromJson(Map<String, dynamic> j) => Habit(
    id: j['id'] as String,
    name: j['name'] as String,
    category: j['category'] as String,
    color: j['color'] as int,
    icon: j['icon'] as int,
    created: DateTime.parse(j['created'] as String),
    weekdays: (j['weekdays'] as List).cast<int>().toSet(),
    checks: (j['checks'] as List).cast<String>().toSet(),
    months: (j['months'] as List?)?.cast<String>().toSet(),
    dailyTarget: (j['dailyTarget'] as int?) ?? 1,
    priority: j['priority'] as String? ?? 'medium',
    priorityHistory: j['priorityHistory'] == null
        ? null
        : Map<String, String>.from(j['priorityHistory']),
    rewards: j['rewards'] == null
        ? null
        : Map<String, int>.from(j['rewards'] as Map),
    repairs: j['repairs'] == null
        ? null
        : Map<String, String>.from(j['repairs'] as Map),
    dailyCounts: j['dailyCounts'] == null
        ? null
        : Map<String, int>.from(j['dailyCounts'] as Map),
    reminder: j['reminder'] == null
        ? null
        : Map<String, dynamic>.from(j['reminder'] as Map),
  );
}

int vpBalance(List<Habit> habits) => habits.fold(
  0,
  (n, h) =>
      n +
      h.rewards.values.fold<int>(0, (a, b) => a + b) -
      h.repairs.length * 100,
);

DateTime? nextRepairAt(List<Habit> habits) {
  final times =
      habits.expand((h) => h.repairs.values).map(DateTime.parse).toList()
        ..sort();
  return times.isEmpty ? null : times.last.add(const Duration(days: 7));
}

DateTime? repairGap(Habit h, DateTime now) {
  var d = DateTime(now.year, now.month, now.day - 1);
  for (
    ;
    !d.isBefore(dayOnly(h.created));
    d = DateTime(d.year, d.month, d.day - 1)
  ) {
    if (!h.scheduled(d) || h.done(d) || h.repairs.containsKey(dayKey(d))) {
      continue;
    }
    var previous = DateTime(d.year, d.month, d.day - 1);
    while (!previous.isBefore(dayOnly(h.created)) && !h.scheduled(previous)) {
      previous = DateTime(previous.year, previous.month, previous.day - 1);
    }
    return h.done(previous) ? d : null;
  }
  return null;
}

void purchaseRepair(List<Habit> habits, String id, DateTime now) {
  final next = nextRepairAt(habits);
  if (next != null && now.isBefore(next)) {
    throw StateError('Repair is available once every seven days.');
  }
  if (vpBalance(habits) < 100) {
    throw StateError('You need 100 VP to repair a streak.');
  }
  final h = habits.firstWhere((h) => h.id == id);
  final gap = repairGap(h, now);
  if (gap == null) throw StateError('No eligible streak gap to repair.');
  h.repairs[dayKey(gap)] = now.toUtc().toIso8601String();
}
