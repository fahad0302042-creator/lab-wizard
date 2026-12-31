import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/features/inventory/domain/item_view.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_row.dart';

const _item = ItemView(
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

Widget _host(ValueChanged<int> onSwipe, {bool expanded = false}) => MaterialApp(
  // Chalk, because the row now draws its swipe feedback with chalk marks. A test host
  // that is not the app's theme tests a configuration nobody can run — and it
  // throws, which is the correct way to find out.
  theme: ChalkTheme.dark(),
  home: Scaffold(
    body: ListView(
      children: [
        // AuroraShelfRow is wrapped in TileIn, whose entrance animation needs
        // MediaQuery (LabMotion.reduced reads disableAnimationsOf).
        Builder(
          builder: (context) => AuroraShelfRow(
            index: 0,
            item: _item,
            expanded: expanded,
            onToggle: () {},
            onStep: (_) {},
            onLog: () {},
            onSwipe: onSwipe,
          ),
        ),
      ],
    ),
  ),
);

void main() {
  // The sign is the direction the finger travelled, so it is unchanged; what
  // changed is which verb sits behind it. Taking something off a shelf moves it
  // leftwards, putting something back comes rightwards.
  testWidgets('a right fling on a shelf row asks for add (+1)', (tester) async {
    final swipes = <int>[];
    await tester.pumpWidget(_host(swipes.add));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Hydrochloric acid'), const Offset(320, 0), 1200);
    await tester.pumpAndSettle();
    expect(swipes, [1]);  // rightward = put = add
  });

  testWidgets('a left fling on a shelf row asks for use (-1)', (
    tester,
  ) async {
    final swipes = <int>[];
    await tester.pumpWidget(_host(swipes.add));
    await tester.pumpAndSettle();
    await tester.fling(find.text('Hydrochloric acid'), const Offset(-320, 0), 1200);
    await tester.pumpAndSettle();
    expect(swipes, [-1]);  // leftward = take = use
  });

  testWidgets('without a swipe handler the row still toggles on tap', (
    tester,
  ) async {
    var toggled = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ChalkTheme.dark(),
        home: Scaffold(
          body: AuroraShelfRow(
            index: 0,
            item: _item,
            expanded: false,
            onToggle: () => toggled++,
            onStep: (_) {},
            onLog: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hydrochloric acid'));
    await tester.pumpAndSettle();
    expect(toggled, 1);
  });
}
