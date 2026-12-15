import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/widgets/glass_jar.dart';
import 'package:lab_wizard_v2/core/widgets/shelf_row.dart';
import 'package:lab_wizard_v2/features/inventory/domain/item_view.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/item_sheet.dart';

/// The jar a user tapped has to be the jar that lands in the sheet — that is
/// the whole reason the sheet is a page route instead of a modal.
///
/// These tests hold the two ways that breaks: a hero with no partner (the jar
/// just appears), and two heroes sharing a tag (a framework assertion).
const _tag = 'jar:chemical:hcl';

final _item = ItemView(
  id: 'hcl',
  kind: ItemKind.chemical,
  name: 'Hydrochloric acid',
  subtitle: 'HCl',
  notes: '',
  unit: 'mL',
  quantity: 450,
  initialQuantity: 500,
  threshold: 100,
);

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

Widget _host({String? tag = _tag}) {
  return ProviderScope(
    overrides: [inventoryProvider.overrideWith(_OneChemical.new)],
    child: MaterialApp(
      theme: LabTheme.light(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: SizedBox(
              width: 390,
              child: ShelfRow(
                item: _item,
                heroTag: tag,
                onTap: () => showItemSheet(
                  context,
                  itemId: 'hcl',
                  kind: ItemKind.chemical,
                  heroTag: tag,
                ),
                onSwipe: (_) {},
              ),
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
  testWidgets('the jar flies from the row into the sheet', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(find.byType(Hero), findsOneWidget);

    await tester.tap(find.byType(GlassJar));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // Mid-flight: both ends exist, and nothing has thrown about their tags.
    expect(tester.takeException(), isNull);
    expect(find.byType(Hero), findsNWidgets(2));

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Hero), findsNWidgets(2));
    // The sheet is open on the item that was tapped.
    expect(find.text('Hydrochloric acid'), findsWidgets);
  });

  testWidgets('a row with no tag opens the sheet without a flight', (
    tester,
  ) async {
    await tester.pumpWidget(_host(tag: null));
    await tester.pumpAndSettle();
    expect(find.byType(Hero), findsNothing);

    await tester.tap(find.byType(GlassJar));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(Hero), findsNothing);
    expect(find.text('Hydrochloric acid'), findsWidgets);
  });

  testWidgets('pulling the handle down closes the sheet', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GlassJar));
    await tester.pumpAndSettle();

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
    await tester.tap(find.byType(GlassJar));
    await tester.pumpAndSettle();

    final handle = find.byKey(const ValueKey<String>('item-sheet-handle'));
    await _pull(tester, handle, 40);
    await tester.pumpAndSettle();

    expect(handle, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
