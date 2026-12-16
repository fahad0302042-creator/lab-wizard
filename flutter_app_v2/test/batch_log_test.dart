import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/session/presentation/session_screen.dart';

/// A batch is a real lab's shape: reagents and glassware in the same session,
/// written down once. These tests hold the two ways that breaks — the second
/// shelf being hidden behind a tab, and two saves where one was promised.
class _Shelf extends InventoryController {
  final writes = <String>[];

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
    apparatus: [
      Apparatus(
        id: 'beaker',
        name: 'Beaker',
        category: 'Glassware',
        quantity: 12,
        initialQuantity: 12,
        lowStockThreshold: 3,
        notes: '',
        createdAt: DateTime(2026),
      ),
    ],
  );

  @override
  Future<ConsumptionLog> applyAction({
    required String itemId,
    required ItemKind itemType,
    required InventoryAction action,
    required double amount,
    required String note,
    required DateTime date,
  }) async {
    writes.add('$itemId ${action.name} $amount');
    return ConsumptionLog(
      id: 'log-${writes.length}',
      itemId: itemId,
      itemType: itemType,
      action: action,
      amount: amount,
      note: note,
      loggedAt: date,
      createdAt: date,
    );
  }
}

Widget _host(_Shelf shelf) => ProviderScope(
  overrides: [inventoryProvider.overrideWith(() => shelf)],
  child: MaterialApp(
    theme: LabTheme.light(),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => openSession(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ),
);

Future<_Shelf> _open(WidgetTester tester) async {
  final shelf = _Shelf();
  await tester.pumpWidget(_host(shelf));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return shelf;
}

void main() {
  testWidgets('both shelves sit in one list, not behind a tab', (tester) async {
    await _open(tester);

    expect(find.text('Hydrochloric acid'), findsOneWidget);
    expect(find.text('Beaker'), findsOneWidget);
    // The tabs are a filter now, and they start on All.
    expect(find.text('ALL'), findsOneWidget);
  });

  testWidgets('one save writes a chemical and a piece of apparatus together',
      (tester) async {
    final shelf = await _open(tester);

    await tester.tap(find.byTooltip('Add one mL to Hydrochloric acid'));
    await tester.pump();
    await tester.tap(find.byTooltip('Add one pcs to Beaker'));
    await tester.pump();

    expect(find.text('Save 2 items'), findsOneWidget);
    await tester.tap(find.text('Save 2 items'));
    await tester.pumpAndSettle();

    expect(shelf.writes.length, 2);
    expect(shelf.writes.where((write) => write.contains('hcl consume')),
        hasLength(1));
    // Glassware is broken, not consumed — the same distinction the copilot
    // makes sentence by sentence.
    expect(shelf.writes.where((write) => write.contains('beaker breakage')),
        hasLength(1));
    expect(find.textContaining('Logged 2 items'), findsOneWidget);
  });
}
