import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/item_sheet.dart';

/// An inventory with one chemical in it, so the sheet has something to show
/// without a database.
class _OneChemical extends InventoryController {
  @override
  InventoryState build() => InventoryState(
    chemicals: [
      Chemical(
        id: 'hcl',
        name: 'Hydrochloric acid',
        formula: 'HCl',
        unit: 'mL',
        quantity: 450,
        initialQuantity: 500,
        lowStockThreshold: 100,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
  );
}

Widget _host() {
  return ProviderScope(
    overrides: [inventoryProvider.overrideWith(_OneChemical.new)],
    child: MaterialApp(
      theme: LabTheme.dark(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showItemSheet(
                context,
                itemId: 'hcl',
                kind: ItemKind.chemical,
              ),
              child: const Text('Open hydrochloric acid'),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A pull, as the gesture system sees one: a press, then movement in steps.
Future<void> _pull(
  WidgetTester tester,
  Finder target,
  double dy, {
  int steps = 10,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(target));
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(0, dy / steps));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
}

void main() {
  testWidgets('pulling the handle down closes the sheet', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open hydrochloric acid'));
    await tester.pumpAndSettle();
    expect(find.text('Hydrochloric acid'), findsWidgets);

    final handle = find.byKey(const ValueKey<String>('item-sheet-handle'));
    expect(handle, findsOneWidget);

    await _pull(tester, handle, 160);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(handle, findsNothing);
  });

  testWidgets('a short pull springs back instead of closing', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open hydrochloric acid'));
    await tester.pumpAndSettle();

    final handle = find.byKey(const ValueKey<String>('item-sheet-handle'));
    await _pull(tester, handle, 40);
    await tester.pumpAndSettle();

    expect(handle, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
