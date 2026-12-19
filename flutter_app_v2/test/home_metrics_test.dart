import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/features/home/domain/home_metrics.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

Chemical _chem(
  String id, {
  required double quantity,
  double initial = 500,
  double threshold = 100,
}) => Chemical(
  id: id,
  name: id,
  formula: '',
  unit: 'mL',
  quantity: quantity,
  initialQuantity: initial,
  lowStockThreshold: threshold,
  notes: '',
  qrCode: '',
  createdAt: DateTime(2026),
);

ConsumptionLog _log(
  String id,
  String itemId,
  InventoryAction action,
  double amount,
  DateTime at,
) => ConsumptionLog(
  id: id,
  itemId: itemId,
  itemType: ItemKind.chemical,
  action: action,
  amount: amount,
  note: '',
  loggedAt: at,
  createdAt: at,
);

void main() {
  final now = DateTime(2026, 12, 19, 15);

  test('counts follow the jar rules: empty beats no limit, order is low', () {
    final metrics = HomeMetrics.from(
      InventoryState(
        chemicals: [
          _chem('healthy', quantity: 400),
          _chem('low', quantity: 80, threshold: 100),
          _chem('empty', quantity: 0),
          _chem('nolimit', quantity: 10, threshold: 0),
        ],
      ),
      now: now,
    );

    expect(metrics.healthy, 2, reason: 'no limit set is still fine');
    expect(metrics.low, 1);
    expect(metrics.empty, 1);
    expect(metrics.total, 4);
  });

  test('health is the mean fill across chemicals', () {
    final metrics = HomeMetrics.from(
      InventoryState(
        chemicals: [
          _chem('a', quantity: 500),
          _chem('b', quantity: 0),
        ],
      ),
      now: now,
    );
    expect(metrics.health, 50);
  });

  test('empty shelf reports zero health without dividing by zero', () {
    final metrics = HomeMetrics.from(const InventoryState(), now: now);
    expect(metrics.health, 0);
    expect(metrics.total, 0);
    expect(metrics.weekPeak, 1);
  });

  test('weekly usage buckets consume and breakage by local day, not restock',
      () {
    final metrics = HomeMetrics.from(
      InventoryState(
        chemicals: [_chem('a', quantity: 400)],
        logs: [
          _log('1', 'a', InventoryAction.consume, 30, now),
          _log('2', 'a', InventoryAction.consume, 12, now),
          _log('3', 'a', InventoryAction.restock, 200, now),
          _log(
            '4',
            'a',
            InventoryAction.breakage,
            5,
            now.subtract(const Duration(days: 1)),
          ),
          _log(
            '5',
            'a',
            InventoryAction.consume,
            99,
            now.subtract(const Duration(days: 8)),
          ),
        ],
      ),
      now: now,
    );

    expect(metrics.weekUsage.length, 7);
    expect(metrics.weekUsage.last, 2, reason: 'today: two consume entries');
    expect(metrics.weekUsage[5], 1, reason: 'yesterday: breakage counts');
    expect(
      metrics.weekUsage.fold<double>(0, (a, b) => a + b),
      3,
      reason: 'restock and the 8-day-old log are excluded',
    );
    expect(metrics.weekPeak, 2);
  });

  test('weekly usage counts entries, so mL and g are never added together',
      () {
    final metrics = HomeMetrics.from(
      InventoryState(
        chemicals: [
          _chem('acid', quantity: 400),
          Chemical(
            id: 'salt',
            name: 'salt',
            formula: '',
            unit: 'g',
            quantity: 400,
            initialQuantity: 500,
            lowStockThreshold: 100,
            notes: '',
            qrCode: '',
            createdAt: DateTime(2026),
          ),
        ],
        logs: [
          _log('1', 'acid', InventoryAction.consume, 50, now),
          _log('2', 'salt', InventoryAction.consume, 50, now),
        ],
      ),
      now: now,
    );
    // 50 mL + 50 g is two entries, never 100 of anything.
    expect(metrics.weekUsage.last, 2);
  });

  test('the most-used item is the one with the largest share used', () {
    final metrics = HomeMetrics.from(
      InventoryState(
        chemicals: [
          _chem('full', quantity: 500),
          _chem('drained', quantity: 50),
          _chem('half', quantity: 250),
        ],
      ),
      now: now,
    );
    expect(metrics.mostUsed?.id, 'drained');
  });

  test('most used prefers empties over healthy items', () {
    final metrics = HomeMetrics.from(
      InventoryState(
        chemicals: [_chem('empty', quantity: 0), _chem('full', quantity: 500)],
      ),
      now: now,
    );
    expect(metrics.mostUsed?.id, 'empty');
    expect(metrics.mostUsed!.metrics.signal, StockSignal.empty);
  });

  test('apparatus counts records, never the sum of their quantities', () {
    Apparatus piece(String id, double quantity, double initial) => Apparatus(
      id: id,
      name: id,
      category: 'glassware',
      quantity: quantity,
      initialQuantity: initial,
      lowStockThreshold: 0,
      notes: '',
      createdAt: DateTime(2026),
    );
    final metrics = HomeMetrics.from(
      InventoryState(
        apparatus: [
          piece('flask', 4, 6),
          piece('beaker', 2, 2),
          // A row whose quantity is junk (a six-figure import) adds one kind,
          // not six figures: the tile counts what the shelf can vouch for.
          piece('junk', 17587, 0),
        ],
      ),
      now: now,
    );
    expect(metrics.apparatusCount, 3);
  });
}
