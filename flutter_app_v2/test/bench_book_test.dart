import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/widgets/glass_jar.dart';
import 'package:lab_wizard_v2/features/book/presentation/bench_book_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

/// The book's contract, in tests: the page opens on the shelf, the pour writes
/// what you poured, a tap writes nothing, and every write can be taken back
/// with one press. If any of these break, the app has become a form again.
class _Shelf extends InventoryController {
  final writes = <String>[];
  final undos = <String>[];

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

  @override
  Future<void> undoAction(ConsumptionLog log) async {
    undos.add(log.id);
  }
}

Future<_Shelf> _pump(WidgetTester tester) async {
  final shelf = _Shelf();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [inventoryProvider.overrideWith(() => shelf)],
      child: MaterialApp(
        theme: LabTheme.light(),
        home: Scaffold(
          body: SafeArea(child: BenchBookScreen(onOpenTab: (_) {})),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return shelf;
}

/// The same shelf at arm's length, with one jar that is empty: an empty jar
/// pulses for as long as it stays empty, which is why this test pumps a fixed
/// number of frames instead of waiting for stillness.
class _EmptyShelf extends InventoryController {
  @override
  InventoryState build() => InventoryState(
    chemicals: [
      Chemical(
        id: 'cuso4',
        name: 'Copper sulfate',
        formula: 'CuSO4',
        unit: 'g',
        quantity: 0,
        initialQuantity: 500,
        lowStockThreshold: 100,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
  );
}

/// A press, held, then let go — the pour gesture as the pointer layer sees it.
/// Nothing is pumped before the hold, so the length of the hold is the length
/// of the press: a brush is 20 ms, a pour is half a second.
Future<void> _holdFor(WidgetTester tester, Duration hold) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(GlassJar)),
  );
  await tester.pump(hold);
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the book opens alphabetically, one item per page', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('Beaker'), findsOneWidget);
    expect(find.text('Hydrochloric acid'), findsNothing);
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('holding the jar pours, and writes what was poured', (
    tester,
  ) async {
    final shelf = await _pump(tester);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text('Hydrochloric acid'), findsOneWidget);

    await _holdFor(tester, const Duration(milliseconds: 500));

    expect(shelf.writes, hasLength(1));
    final written = shelf.writes.single.split(' ');
    expect(written[0], 'hcl');
    expect(written[1], 'consume');
    final poured = double.parse(written[2]);
    expect(poured, greaterThan(20));
    expect(poured, lessThan(450));

    // The record is on the page, and it is undoable.
    expect(find.textContaining('poured'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('a brush of the thumb is not a pour', (tester) async {
    final shelf = await _pump(tester);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    await _holdFor(tester, const Duration(milliseconds: 20));

    expect(shelf.writes, isEmpty);
    expect(find.text('Undo'), findsNothing);
    // The level snapped back to what the shelf says.
    expect(find.text('450'), findsOneWidget);
  });

  testWidgets('undo takes the line back off the page', (tester) async {
    final shelf = await _pump(tester);

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    await _holdFor(tester, const Duration(milliseconds: 300));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(shelf.undos, ['log-1']);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('an empty jar says so and fits a phone', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [inventoryProvider.overrideWith(_EmptyShelf.new)],
        child: MaterialApp(
          theme: LabTheme.light(),
          home: Scaffold(
            body: SafeArea(child: BenchBookScreen(onOpenTab: (_) {})),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(tester.takeException(), isNull);
    expect(find.text('EMPTY'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('apparatus counts one piece at a time', (tester) async {
    final shelf = await _pump(tester);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.remove));
    await tester.pumpAndSettle();

    expect(shelf.writes, ['beaker restock 1.0', 'beaker breakage 1.0']);
    expect(find.byType(GlassJar), findsNothing,
        reason: 'glassware is counted, not poured');
  });
}
