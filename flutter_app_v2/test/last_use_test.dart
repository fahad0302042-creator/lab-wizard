import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/inventory/domain/last_use.dart';

ConsumptionLog _log(
  String id,
  InventoryAction action,
  double amount,
  DateTime when,
) => ConsumptionLog(
  id: id,
  itemId: 'hcl',
  itemType: ItemKind.chemical,
  action: action,
  amount: amount,
  note: '',
  loggedAt: when,
  createdAt: when,
);

void main() {
  test('last use prefers a use over a newer restock', () {
    final now = DateTime(2026, 12, 19, 12);
    final last = LastUse.forItem([
      _log('a', InventoryAction.consume, 50, now.subtract(const Duration(days: 2))),
      _log('b', InventoryAction.restock, 500, now.subtract(const Duration(hours: 3))),
    ], 'hcl');
    expect(last, isNotNull);
    expect(last!.action, InventoryAction.consume);
    expect(last.amount, 50);
    expect(last.ago(now), '2 d ago');
    expect(last.within(now, 30), isTrue);
  });

  test('a restock-only item still has a last entry', () {
    final now = DateTime(2026, 12, 19, 12);
    final last = LastUse.forItem([
      _log('a', InventoryAction.restock, 500, now.subtract(const Duration(hours: 5))),
    ], 'hcl');
    expect(last!.action, InventoryAction.restock);
    expect(last.ago(now), '5 h ago');
  });

  test('no history is null, and old use falls out of the 30-day window', () {
    final now = DateTime(2026, 12, 19, 12);
    expect(LastUse.forItem(const [], 'hcl'), isNull);
    final old = LastUse.forItem([
      _log('a', InventoryAction.consume, 10, now.subtract(const Duration(days: 45))),
    ], 'hcl');
    expect(old!.within(now, 30), isFalse);
    expect(old.ago(now), '45 d ago');
  });
}
