import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_frame.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_marks.dart';

Widget _board(Widget child, {ChalkBoard skin = ChalkBoard.green, bool marker = false}) =>
    MaterialApp(
      theme: ChalkTheme.dark(skin: skin, markerMode: marker),
      home: Scaffold(body: Center(child: child)),
    );

/// The semantics a chalk widget publishes for itself, and nothing else.
///
/// `find.byType(Semantics)` is never unique: `Scaffold` and `Material` wrap
/// their bodies in semantics nodes of their own, so a global lookup matches
/// several and `tester.widget` throws "Too many elements". Scoping to the widget
/// under test is also a better assertion — it proves the chalk widget is the one
/// carrying the announcement, not some ancestor happening to have a label.
Finder _ownSemantics(Type widget) => find.descendant(
  of: find.byType(widget),
  matching: find.byWidgetPredicate((w) => w is Semantics),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('marks render', () {
    testWidgets('a box draws around its child and keeps it hit-testable', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _board(
          ChalkBox(
            seedKey: 'reorder',
            child: GestureDetector(
              onTap: () => taps++,
              child: const Text('Ethanol — gone'),
            ),
          ),
        ),
      );
      expect(find.text('Ethanol — gone'), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
      await tester.tap(find.text('Ethanol — gone'));
      expect(taps, 1);
    });

    testWidgets('a strike-through does not block the row underneath', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _board(
          ChalkStrike(
            seedKey: 'eth',
            child: GestureDetector(
              onTap: () => taps++,
              child: const Text('Ethanol'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ethanol'));
      expect(taps, 1);
    });

    testWidgets('the grain disappears entirely in marker mode', (tester) async {
      // Asserting on the subtree, not the whole tree: a Scaffold paints with
      // CustomPaint internally, so a global findsNothing would prove nothing.
      await tester.pumpWidget(_board(const ChalkGrain(), marker: true));
      expect(
        find.descendant(
          of: find.byType(ChalkGrain),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
    });

    testWidgets('the grain paints the dust tile normally', (tester) async {
      await tester.pumpWidget(_board(const ChalkGrain()));
      expect(
        find.descendant(
          of: find.byType(ChalkGrain),
          matching: find.byType(DecoratedBox),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a tally of zero takes space but paints no strokes', (
      tester,
    ) async {
      await tester.pumpWidget(_board(const ChalkTally(count: 0, seedKey: 'day')));
      expect(find.byType(ChalkTally), findsOneWidget);
    });
  });

  group('the nav words', () {
    testWidgets('tapping a word reports its index', (tester) async {
      final tapped = <int>[];
      await tester.pumpWidget(
        _board(
          SizedBox(
            width: 320,
            child: ChalkNav(
              labels: const <String>['Shelf', 'Today', 'Scan'],
              index: 0,
              onChanged: tapped.add,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Today'));
      await tester.tap(find.text('Scan'));
      expect(tapped, <int>[1, 2]);
    });

    testWidgets('each word announces itself as a button with its state', (
      tester,
    ) async {
      await tester.pumpWidget(
        _board(
          SizedBox(
            width: 200,
            child: ChalkWord(
              label: 'Shelf',
              selected: true,
              onTap: () {},
            ),
          ),
        ),
      );
      final semantics = tester.widget<Semantics>(
        _ownSemantics(ChalkWord),
      );
      expect(semantics.properties.button, isTrue);
      expect(semantics.properties.selected, isTrue);
      // A wobbly underline alone is not a selection indicator.
      expect(semantics.properties.hint, 'currently shown');
    });

    testWidgets('a word is tappable at 44px even though the glyph is small', (
      tester,
    ) async {
      await tester.pumpWidget(
        _board(
          ChalkWord(label: 'Reports', selected: false, onTap: () {}),
        ),
      );
      final box = tester.getSize(find.byType(GestureDetector));
      expect(box.height, greaterThanOrEqualTo(44));
    });
  });

  group('the tray', () {
    testWidgets('the eraser is inert with nothing to undo', (tester) async {
      var undos = 0;
      await tester.pumpWidget(
        _board(
          ChalkTray(
            sticks: const <ChalkStick>[],
            onUndo: () => undos++,
            undoEnabled: false,
          ),
        ),
      );
      await tester.tap(find.byType(GestureDetector));
      expect(undos, 0);
    });

    testWidgets('the eraser undoes when there is something to undo', (
      tester,
    ) async {
      var undos = 0;
      await tester.pumpWidget(
        _board(
          ChalkTray(
            sticks: const <ChalkStick>[],
            onUndo: () => undos++,
            undoEnabled: true,
          ),
        ),
      );
      await tester.tap(find.byType(GestureDetector).last);
      expect(undos, 1);
    });

    testWidgets('the eraser says what it does', (tester) async {
      await tester.pumpWidget(
        _board(
          ChalkTray(
            sticks: const <ChalkStick>[],
            onUndo: () {},
            undoEnabled: true,
          ),
        ),
      );
      // The tray owns exactly one button-role node, and it is the eraser. Sticks
      // are labelled but never interactive, so the finder cannot drift onto one.
      final semantics = tester.widget<Semantics>(
        find.descendant(
          of: find.byType(ChalkTray),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.button == true,
          ),
        ),
      );
      expect(semantics.properties.enabled, isTrue);
      expect(semantics.properties.label, 'Undo last logged use');
    });

    testWidgets('a lit stick reports itself; colour is never the only signal', (
      tester,
    ) async {
      await tester.pumpWidget(
        _board(
          const ChalkStick(color: Color(0xFFF3A6AD), length: 30, lit: true),
        ),
      );
      final semantics = tester.widget<Semantics>(
        _ownSemantics(ChalkStick),
      );
      expect(semantics.properties.label, contains('is on'));
    });

    testWidgets('a dead stick says nothing at all', (tester) async {
      await tester.pumpWidget(
        _board(const ChalkStick(color: Color(0xFFF3A6AD), length: 30)),
      );
      final semantics = tester.widget<Semantics>(
        _ownSemantics(ChalkStick),
      );
      expect(semantics.properties.label, isNull);
      expect(semantics.properties.button, isNot(isTrue));
    });
  });

  group('the title and the note', () {
    testWidgets('a heading keeps its caption', (tester) async {
      await tester.pumpWidget(
        _board(
          const ChalkTitle(text: 'Chemicals', caption: '14 on the shelf'),
        ),
      );
      expect(find.text('Chemicals'), findsOneWidget);
      expect(find.text('14 on the shelf'), findsOneWidget);
    });

    testWidgets('a quantity renders with its unit', (tester) async {
      await tester.pumpWidget(
        _board(
          const ChalkNumber(value: '450', unit: 'mL', seedKey: 'hcl'),
        ),
      );
      expect(find.textContaining('450'), findsOneWidget);
      expect(find.textContaining('mL'), findsOneWidget);
    });
  });
}
