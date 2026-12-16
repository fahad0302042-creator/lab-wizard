import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/features/copilot/presentation/copilot_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

/// One chemical on the shelf, and a controller that records what it was asked
/// to write instead of going near a database.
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
    writes.add('$itemId ${action.name} $amount · $note');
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
  child: MaterialApp(theme: LabTheme.light(), home: const CopilotScreen()),
);

void main() {
  testWidgets('it opens by showing sentences you would actually say',
      (tester) async {
    await tester.pumpWidget(_host(_Shelf()));
    await tester.pumpAndSettle();

    expect(find.text('Say what you did.'), findsOneWidget);
    expect(find.text('how much HCl do we have'), findsOneWidget);
    expect(find.text('used 200 mL of HCl'), findsOneWidget);
    // Nothing leaves the phone, and it says so.
    expect(find.textContaining('nothing leaves it'), findsOneWidget);
  });

  testWidgets('asking how much answers with the number', (tester) async {
    await tester.pumpWidget(_host(_Shelf()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('how much HCl do we have'));
    await tester.pumpAndSettle();

    expect(find.textContaining('450'), findsWidgets);
    expect(find.textContaining('90 %'), findsOneWidget);
  });

  testWidgets('a sentence that changes stock writes it, and offers undo',
      (tester) async {
    final shelf = _Shelf();
    await tester.pumpWidget(_host(shelf));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'used 200 ml of hcl');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();

    expect(shelf.writes.single, contains('consume 200'));
    // The sentence is the provenance: a month from now the note explains it.
    expect(shelf.writes.single, contains('Said: "used 200 ml of hcl"'));
    expect(find.text('Undo'), findsOneWidget);
    // The jar counted down to what is actually left.
    expect(find.textContaining('250'), findsWidgets);
  });

  testWidgets('a month answer can be stepped without retyping', (tester) async {
    await tester.pumpWidget(_host(_Shelf()));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'what did we use in October',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();

    expect(find.text('October 2026'), findsOneWidget);
    expect(find.textContaining('Nothing was logged in October 2026'),
        findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();

    expect(find.text('September 2026'), findsOneWidget);
    expect(find.text('October 2026'), findsNothing);
  });

  testWidgets('there is a microphone beside the keyboard', (tester) async {
    await tester.pumpWidget(_host(_Shelf()));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
  });

  testWidgets('a sentence it cannot parse says so instead of guessing',
      (tester) async {
    final shelf = _Shelf();
    await tester.pumpWidget(_host(shelf));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'how much tungsten');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();

    expect(shelf.writes, isEmpty);
    expect(find.textContaining('Nothing here is called'), findsOneWidget);
  });
}
