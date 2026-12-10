import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:trackverse/storage_native.dart';
import 'package:trackverse/model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Version 5 SQLite migrates without losing rewards or repairs', () async {
    sqfliteFfiInit();
    final temp = await Directory.systemTemp.createTemp('trackverse-migration-');
    final path = p.join(temp.path, 'legacy.sqlite3');
    final storage = HabitStorage(databasePath: path);
    try {
      await storage.open();
      final h = Habit(id:'old',name:'Read',category:'Learning',color:0,icon:0,created:DateTime(2026,12),priority:'high',checks:{'2026-12-01'},rewards:{'2026-12-01':30},repairs:{'2026-12-02':'2026-12-03T12:00:00Z'});
      await storage.save([h]);
      await storage.close();
      final legacy = await databaseFactoryFfi.openDatabase(path);
      await legacy.execute('ALTER TABLE habits DROP COLUMN priorityHistory');
      await legacy.execute('PRAGMA user_version=5');
      await legacy.close();
      await storage.open();
      expect((await storage.load()).single.toJson(), h.toJson());
      await storage.close();
    } finally { await temp.delete(recursive:true); }
  });
  test(
    'SQLite survives reopen, keeps month tabs, and rolls back failed writes',
    () async {
      final temp = await Directory.systemTemp.createTemp('trackverse-test-');
      final path = p.join(temp.path, 'test.sqlite3');
      final first = HabitStorage(databasePath: path);
      await first.open();
      final h = Habit(
        id: 'h',
        name: 'Read',
        category: 'Learning',
        color: 0,
        icon: 0,
        created: DateTime(2026, 10, 1),
        checks: {'2026-10-21'},
        priority: 'high',
        rewards: {'2026-10-21': 30},
        repairs: {'2026-10-20': '2026-10-21T12:00:00Z'},
        dailyTarget: 8,
        dailyCounts: {'2026-10-22': 3},
        reminder: {'enabled': true, 'time': '09:30', 'interval': 60},
      );
      await first.save([h]);
      await first.saveMonths([DateTime(2026, 10), DateTime(2026, 11)]);
      await first.close();
      final second = HabitStorage(databasePath: path);
      await second.open();
      expect((await second.load()).single.toJson(), h.toJson());
      expect(await second.loadMonths(), [
        DateTime(2026, 10),
        DateTime(2026, 11),
      ]);
      await expectLater(second.save([h, h]), throwsA(anything));
      expect((await second.load()).single.name, 'Read');
      await second.save([]);
      expect(await second.load(), isEmpty);
      await second.close();
      await temp.delete(recursive: true);
    },
  );
}
