import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/widgets/glass_jar.dart';
import 'package:lab_wizard_v2/core/widgets/shelf_row.dart';
import 'package:lab_wizard_v2/features/inventory/domain/item_view.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

/// The swipe previews its own result: the liquid follows the thumb, and the
/// quantity does not move until a button is pressed. These tests hold that
/// line, because it is the difference between a gesture that helps and one
/// that logs numbers nobody chose.
ItemView _chemical({
  double quantity = 450,
  double capacity = 500,
  double threshold = 100,
}) => ItemView(
  id: 'hcl',
  kind: ItemKind.chemical,
  name: 'Hydrochloric acid',
  subtitle: 'HCl',
  notes: '',
  unit: 'mL',
  quantity: quantity,
  initialQuantity: capacity,
  threshold: threshold,
);

Future<void> _pump(
  WidgetTester tester, {
  required ValueChanged<RowSwipe> onSwipe,
  ItemView? item,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: LabTheme.light(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 390,
            child: ShelfRow(
              item: item ?? _chemical(),
              onTap: () {},
              onSwipe: onSwipe,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The fill the jar is being *asked* to draw, not the animated value inside it.
double _fill(WidgetTester tester) =>
    tester.widget<GlassJar>(find.byType(GlassJar)).metrics.fill;

/// A drag as the gesture system sees one: a press, then movement in steps.
/// A single large move never leaves the touch slop behind, so the recogniser
/// would have nothing to report.
Future<TestGesture> _startDrag(WidgetTester tester) =>
    tester.startGesture(tester.getCenter(find.byType(ShelfRow)));

Future<void> _moveBy(
  WidgetTester tester,
  TestGesture gesture,
  double dx, {
  int steps = 8,
}) async {
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(Offset(dx / steps, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('swiping right pours the jar, without logging anything', (
    tester,
  ) async {
    var swipes = 0;
    await _pump(tester, onSwipe: (_) => swipes++);
    final before = _fill(tester);

    final gesture = await _startDrag(tester);
    await _moveBy(tester, gesture, 60);
    await tester.pump();

    expect(_fill(tester), lessThan(before));
    expect(swipes, 0, reason: 'a preview must never commit');

    await gesture.up();
    await tester.pumpAndSettle();

    expect(_fill(tester), moreOrLessEquals(before));
    expect(swipes, 0);
  });

  testWidgets('swiping left tops the jar up, without logging anything', (
    tester,
  ) async {
    var swipes = 0;
    await _pump(tester, onSwipe: (_) => swipes++);
    final before = _fill(tester);

    final gesture = await _startDrag(tester);
    await _moveBy(tester, gesture, -60);
    await tester.pump();

    expect(_fill(tester), greaterThan(before));
    expect(swipes, 0);

    await gesture.up();
    await tester.pumpAndSettle();

    expect(_fill(tester), moreOrLessEquals(before));
  });

  testWidgets('a confident swipe opens the panel instead of committing', (
    tester,
  ) async {
    final opened = <RowSwipe>[];
    await _pump(tester, onSwipe: opened.add);

    final gesture = await _startDrag(tester);
    await _moveBy(tester, gesture, 260, steps: 13);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(opened, [RowSwipe.use]);
    expect(_fill(tester), moreOrLessEquals(.9));
  });

  testWidgets('the jar never empties below zero during a pour', (
    tester,
  ) async {
    await _pump(
      tester,
      onSwipe: (_) {},
      item: _chemical(quantity: 20, capacity: 500, threshold: 100),
    );

    final gesture = await _startDrag(tester);
    await _moveBy(tester, gesture, 280, steps: 14);
    await tester.pump();

    expect(_fill(tester), greaterThanOrEqualTo(0));
    expect(_fill(tester), lessThanOrEqualTo(1));

    await gesture.up();
    await tester.pumpAndSettle();
  });
}
