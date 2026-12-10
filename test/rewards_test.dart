import 'package:flutter_test/flutter_test.dart';
import 'package:trackverse/model.dart';
import 'package:trackverse/mobile/merge_snapshot.dart';

Habit habit({String priority = 'medium'}) => Habit(
  id: 'h',
  name: 'Read',
  category: 'Learning',
  color: 0,
  icon: 0,
  created: DateTime(2026, 12),
  priority: priority,
);

void main() {
  test(
    'Dated priority survives reload without changing historical rewards',
    () {
      var h = habit();
      h.priorityHistory['2026-12-08'] = 'high';
      h.setCount(DateTime(2026, 12, 7), 1);
      expect(h.award(DateTime(2026, 12, 7)), 20);
      h = Habit.fromJson(h.toJson());
      h.setCount(DateTime(2026, 12, 8), 1);
      expect(h.award(DateTime(2026, 12, 8)), 30);
      expect(h.rewards['2026-12-07'], 20);
      expect(h.priorityOn(DateTime(2026, 12, 7)), 'medium');
    },
  );
  test(
    'Each priority rewards once per day after full target, across reloads',
    () {
      final today = DateTime(2026, 12, 7);
      for (final entry in {'high': 30, 'medium': 20, 'low': 10}.entries) {
        var h = habit(priority: entry.key);
        expect(h.award(today), 0);
        h.setCount(today, 1);
        expect(h.award(today), entry.value);
        h = Habit.fromJson(h.toJson());
        h.setCount(today, 0);
        h.setCount(today, 1);
        expect(h.award(today), 0);
        expect(vpBalance([h]), entry.value);
      }
    },
  );
  test(
    'Legacy checks remain completed without allowing retroactive rewards',
    () {
      final data = habit().toJson()
        ..remove('rewards')
        ..remove('priority');
      data['checks'] = ['2026-12-07'];
      final h = Habit.fromJson(data);
      expect(h.priority, 'medium');
      expect(h.award(DateTime(2026, 12, 7)), 0);
      expect(h.done(DateTime(2026, 12, 7)), isTrue);
    },
  );
  test(
    'Repair costs 100 VP, preserves completion totals and enforces seven full days',
    () {
      final h = habit();
      for (var day = 1; day <= 5; day++) {
        h.setCount(DateTime(2026, 12, day), 1);
        h.award(DateTime(2026, 12, day));
      }
      final now = DateTime(2026, 12, 7, 12);
      expect(h.streak(now), 0);
      purchaseRepair([h], h.id, now);
      expect(vpBalance([h]), 0);
      expect(h.done(DateTime(2026, 12, 6)), isFalse);
      expect(h.countOn(DateTime(2026, 12, 6)), 0);
      expect(h.completions(h.created, now), 5);
      expect(h.streak(now), 5);
      expect(
        nextRepairAt([Habit.fromJson(h.toJson())]),
        now.toUtc().add(const Duration(days: 7)),
      );
      expect(
        () => purchaseRepair([h], h.id, now.add(const Duration(days: 6))),
        throwsStateError,
      );
      for (var day = 7; day <= 12; day++) {
        h.setCount(DateTime(2026, 12, day), 1);
        h.award(DateTime(2026, 12, day));
      }
      purchaseRepair([h], h.id, now.add(const Duration(days: 7)));
      expect(h.repairs.length, 2);
      expect(vpBalance([h]), 20);
    },
  );
  test('Insufficient funds and adjacent missing days cannot be repaired', () {
    final h = habit();
    expect(
      () => purchaseRepair([h], 'h', DateTime(2026, 12, 7)),
      throwsStateError,
    );
    h.setCount(DateTime(2026, 12, 1), 1);
    expect(repairGap(h, DateTime(2026, 12, 4)), isNull);
  });
  test('Different offline repair purchases require a version choice', () {
    final base = {
      'habits': [habit().toJson()],
    };
    final local = {
      'habits': [
        habit().toJson()..['repairs'] = {'2026-12-02': '2026-12-03T00:00:00Z'},
      ],
    };
    final remote = {
      'habits': [
        habit().toJson()..['repairs'] = {'2026-12-04': '2026-12-05T00:00:00Z'},
      ],
    };
    expect(mergeSnapshot(base, local, remote), isNull);
  });
}
