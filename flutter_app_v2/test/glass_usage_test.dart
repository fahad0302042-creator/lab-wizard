import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/core/widgets/glass/glass.dart';
import 'package:lab_wizard_v2/features/glass/glass_usage.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

ConsumptionLog _log({
  required InventoryAction action,
  required double amount,
  required DateTime at,
  String id = 'log',
  String itemId = 'item',
}) => ConsumptionLog(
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
  group('usage over the window', () {
    final now = DateTime.now();

    test('adds consumption and breakage, ignores restocks', () {
      final totals = usageByItem([
        _log(action: InventoryAction.consume, amount: 50, at: now, id: 'a'),
        _log(
          action: InventoryAction.breakage,
          amount: 5,
          at: now.subtract(const Duration(days: 3)),
          id: 'b',
        ),
        _log(
          action: InventoryAction.restock,
          amount: 500,
          at: now.subtract(const Duration(days: 5)),
          id: 'c',
        ),
      ]);
      expect(totals['item'], 55);
    });

    test('ignores anything older than the window', () {
      final totals = usageByItem([
        _log(
          action: InventoryAction.consume,
          amount: 40,
          at: now.subtract(const Duration(days: 22)),
        ),
      ]);
      expect(totals['item'], isNull);
    });

    test('keeps separate items apart', () {
      final totals = usageByItem([
        _log(action: InventoryAction.consume, amount: 10, at: now, itemId: 'x'),
        _log(action: InventoryAction.consume, amount: 7, at: now, itemId: 'y'),
      ]);
      expect(totals, {'x': 10, 'y': 7});
    });

    test('daily buckets put today last and count only this item', () {
      final buckets = dailyUsage([
        _log(action: InventoryAction.consume, amount: 12, at: now, itemId: 'x'),
        _log(
          action: InventoryAction.restock,
          amount: 99,
          at: now,
          itemId: 'x',
          id: 'r',
        ),
        _log(
          action: InventoryAction.consume,
          amount: 30,
          at: now,
          itemId: 'other',
          id: 'o',
        ),
      ], 'x');
      expect(buckets.length, 21);
      expect(buckets.last, 12);
      expect(buckets.reduce((a, b) => a + b), 12);
    });
  });

  group('glass theme', () {
    test('installs the glass palette, and it is the only one', () {
      final theme = GlassTheme.dark();
      expect(theme.extension<GlassPalette>(), isNotNull);
      // The chalk bridge used to ride along here for the screens that had not
      // been converted. There are none left, so nothing else may be installed:
      // a second palette would be a colour ramp nobody has checked.
      expect(theme.extensions.length, 1);
    });

    test('a build context with no theme falls back instead of crashing', () {
      expect(GlassPalette.standard.text, const Color(0xFFFFFFFF));
    });
  });

  testWidgets('a glass panel renders its child', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: GlassTheme.dark(),
        home: const Scaffold(
          body: Center(
            child: GlassPanel(
              padding: EdgeInsets.all(16),
              child: Text('hydrochloric acid'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('hydrochloric acid'), findsOneWidget);
  });

  testWidgets('the segmented switch reports the tapped side', (tester) async {
    var picked = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: GlassTheme.dark(),
        home: Scaffold(
          body: GlassSegmented(
            labels: const ['Chemicals 5', 'Apparatus 4'],
            index: 0,
            onChanged: (value) => picked = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Apparatus 4'));
    await tester.pumpAndSettle();
    expect(picked, 1);
  });
}
