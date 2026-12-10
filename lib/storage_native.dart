import 'dart:io';
import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'model.dart';

class HabitStorage {
  String get desktopWorkspaceId => 'local';
  int get desktopRevision => 0;
  Future<void> setDailyCount(String id, String day, int count) async {
    throw UnsupportedError('The desktop bridge handles Windows counts.');
  }

  Future<void> setCheckIn(String id, String day, bool complete) async {
    throw UnsupportedError('The desktop bridge handles Windows check-ins.');
  }

  final String? databasePath;
  HabitStorage({this.databasePath});
  late Database _db;
  Future<void> open() async {
    if (Platform.isWindows || Platform.isLinux) {
      ffi.sqfliteFfiInit();
      databaseFactory = ffi.databaseFactoryFfi;
    }
    final directory = databasePath == null
        ? await getApplicationSupportDirectory()
        : Directory(p.dirname(databasePath!));
    await directory.create(recursive: true);
    _db = await openDatabase(
      databasePath ?? p.join(directory.path, 'trackverse.sqlite3'),
      version: 6,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 6) {
          await db.execute(
            'ALTER TABLE habits ADD COLUMN priorityHistory TEXT',
          );
        }
        if (oldVersion < 5) {
          await db.execute(
            "ALTER TABLE habits ADD COLUMN priority TEXT NOT NULL DEFAULT 'medium'",
          );
          await db.execute('ALTER TABLE habits ADD COLUMN rewards TEXT');
          await db.execute(
            "ALTER TABLE habits ADD COLUMN repairs TEXT NOT NULL DEFAULT '{}'",
          );
        }
        if (oldVersion < 4) {
          await db.execute(
            'ALTER TABLE habits ADD COLUMN dailyTarget INTEGER NOT NULL DEFAULT 1',
          );
          await db.execute(
            "ALTER TABLE habits ADD COLUMN dailyCounts TEXT NOT NULL DEFAULT '{}'",
          );
          await db.execute('ALTER TABLE habits ADD COLUMN reminder TEXT');
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE habits ADD COLUMN months TEXT');
        }
        if (oldVersion < 2) {
          await db.execute('CREATE TABLE months (month TEXT PRIMARY KEY)');
        }
      },
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE months (month TEXT PRIMARY KEY)');
        await db.execute(
          "CREATE TABLE habits (id TEXT PRIMARY KEY, name TEXT NOT NULL, category TEXT NOT NULL, color INTEGER NOT NULL, icon INTEGER NOT NULL, created TEXT NOT NULL, weekdays TEXT NOT NULL, months TEXT, dailyTarget INTEGER NOT NULL DEFAULT 1, dailyCounts TEXT NOT NULL DEFAULT '{}', reminder TEXT, priority TEXT NOT NULL DEFAULT 'medium', rewards TEXT, repairs TEXT NOT NULL DEFAULT '{}', priorityHistory TEXT)",
        );
        await db.execute(
          'CREATE TABLE completions (habit_id TEXT NOT NULL REFERENCES habits(id) ON DELETE CASCADE, day TEXT NOT NULL, PRIMARY KEY(habit_id, day))',
        );
      },
    );
  }

  Future<List<DateTime>> loadMonths() async => (await _db.query(
    'months',
    orderBy: 'month',
  )).map((r) => DateTime.parse(r['month'] as String)).toList();
  Future<void> saveMonths(List<DateTime> months) async {
    await _db.transaction((tx) async {
      await tx.delete('months');
      for (final m in months) {
        await tx.insert('months', {'month': dayKey(m)});
      }
    });
  }

  Future<List<Habit>> load() async {
    final rows = await _db.query('habits', orderBy: 'rowid');
    final checks = await _db.query('completions');
    return rows
        .map(
          (r) => Habit.fromJson({
            ...r,
            'priorityHistory': r['priorityHistory'] == null
                ? null
                : jsonDecode(r['priorityHistory'] as String),
            'rewards': r['rewards'] == null
                ? null
                : jsonDecode(r['rewards'] as String),
            'repairs': jsonDecode(r['repairs'] as String),
            'dailyCounts': jsonDecode(r['dailyCounts'] as String),
            'reminder': r['reminder'] == null
                ? null
                : jsonDecode(r['reminder'] as String),
            'weekdays': jsonDecode(r['weekdays'] as String),
            'months': r['months'] == null
                ? null
                : jsonDecode(r['months'] as String),
            'checks': checks
                .where((c) => c['habit_id'] == r['id'])
                .map((c) => c['day'])
                .toList(),
          }),
        )
        .toList();
  }

  Future<void> save(List<Habit> habits) async {
    await _db.transaction((tx) async {
      await tx.delete('completions');
      await tx.delete('habits');
      final batch = tx.batch();
      for (final h in habits) {
        final row = h.toJson()..remove('checks');
        row['priorityHistory'] = jsonEncode(row['priorityHistory']);
        row['rewards'] = jsonEncode(row['rewards']);
        row['repairs'] = jsonEncode(row['repairs']);
        row['dailyCounts'] = jsonEncode(row['dailyCounts']);
        row['reminder'] = row['reminder'] == null
            ? null
            : jsonEncode(row['reminder']);
        row['weekdays'] = jsonEncode(row['weekdays']);
        row['months'] = row['months'] == null
            ? null
            : jsonEncode(row['months']);
        batch.insert('habits', row);
        for (final day in h.checks) {
          batch.insert('completions', {'habit_id': h.id, 'day': day});
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> close() => _db.close();
  Future<void> savePlan(List<Habit> habits, List<DateTime> months) async {
    final current = DateTime(DateTime.now().year, DateTime.now().month);
    if ((await loadMonths()).any(
      (m) => !months.contains(m) && !m.isAfter(current),
    )) {
      throw StateError('Current and past months cannot be deleted.');
    }
    await _db.transaction((tx) async {
      await tx.delete('completions');
      await tx.delete('habits');
      await tx.delete('months');
      for (final m in months) {
        await tx.insert('months', {'month': dayKey(m)});
      }
      for (final h in habits) {
        final row = h.toJson()..remove('checks');
        row['priorityHistory'] = jsonEncode(row['priorityHistory']);
        row['rewards'] = jsonEncode(row['rewards']);
        row['repairs'] = jsonEncode(row['repairs']);
        row['dailyCounts'] = jsonEncode(row['dailyCounts']);
        row['reminder'] = row['reminder'] == null
            ? null
            : jsonEncode(row['reminder']);
        row['weekdays'] = jsonEncode(row['weekdays']);
        row['months'] = row['months'] == null
            ? null
            : jsonEncode(row['months']);
        await tx.insert('habits', row);
        for (final day in h.checks) {
          await tx.insert('completions', {'habit_id': h.id, 'day': day});
        }
      }
    });
  }
}
