import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/features/glass/glass_day_groups.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

ConsumptionLog _log(DateTime at, {String id = 'log', double amount = 5}) =>
    ConsumptionLog(
      id: id,
      itemId: 'item',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: amount,
      note: '',
      loggedAt: at,
      createdAt: at,
    );

void main() {
  final now = DateTime(2026, 3, 10, 9, 30);

  group('day labels', () {
    test('today and yesterday are words, older days are written out', () {
      expect(dayLabel(DateTime(2026, 3, 10), now), 'Today');
      expect(dayLabel(DateTime(2026, 3, 9), now), 'Yesterday');
      expect(dayLabel(DateTime(2026, 3, 2), now), 'Monday 2 March');
    });

    test('a label does not depend on the time of day', () {
      // 00:05 and 23:55 on the same date are the same day.
      expect(
        dayLabel(DateTime(2026, 3, 10, 0, 5), now),
        dayLabel(DateTime(2026, 3, 10, 23, 55), now),
      );
    });
  });

  group('grouping', () {
    test('newest day first, and entries inside a day are newest first', () {
      final groups = groupLogsByDay([
        _log(DateTime(2026, 3, 9, 8), id: 'old'),
        _log(DateTime(2026, 3, 10, 8), id: 'first'),
        _log(DateTime(2026, 3, 10, 12), id: 'second'),
      ], now: now);

      expect(groups.length, 2);
      expect(groups.first.label, 'Today');
      expect(groups.first.logs.map((log) => log.id), ['second', 'first']);
      expect(groups.last.label, 'Yesterday');
      expect(groups.last.logs.single.id, 'old');
    });

    test('an empty journal has no groups rather than one empty day', () {
      expect(groupLogsByDay(const [], now: now), isEmpty);
    });

    test('every entry lands in exactly one group', () {
      final logs = [
        for (var i = 0; i < 9; i++)
          _log(DateTime(2026, 3, 1 + i, 10), id: 'e$i'),
      ];
      final groups = groupLogsByDay(logs, now: DateTime(2026, 3, 10));
      final flattened = groups.expand((group) => group.logs).toList();
      expect(groups.length, 9);
      expect(flattened.length, logs.length);
      expect(flattened.map((log) => log.id).toSet().length, logs.length);
    });

    test('a log dated in the future still gets a place', () {
      // Clock skew on a phone must not make an entry vanish.
      final groups = groupLogsByDay([
        _log(DateTime(2026, 3, 12, 8)),
      ], now: now);
      expect(groups.single.logs.single.id, 'log');
      expect(groups.single.label, 'Thursday 12 March');
    });
  });
}
