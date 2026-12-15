import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/motion.dart';

/// The flag word ("order", "empty") is the one piece of text in a row that
/// means *look here*, so it writes itself in instead of blinking on.
Widget _host(Widget child, {bool reduced = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduced,
      size: const Size(390, 844),
    ),
    child: Scaffold(body: Center(child: child)),
  ),
);

Finder _clip() => find.descendant(
  of: find.byType(WriteIn),
  matching: find.byType(ClipRect),
);

double _revealedWidth(WidgetTester tester) => tester
    .widget<ClipRect>(_clip())
    .clipper!
    .getClip(const Size(60, 12))
    .width;

void main() {
  testWidgets('the word writes itself in from the left', (tester) async {
    await tester.pumpWidget(_host(const WriteIn(child: Text('order'))));
    await tester.pump(const Duration(milliseconds: 40));

    final early = _revealedWidth(tester);
    expect(early, greaterThan(0));
    expect(early, lessThan(60));

    await tester.pumpAndSettle();
    expect(_revealedWidth(tester), closeTo(60, .01));
    expect(find.text('order'), findsOneWidget);
  });

  testWidgets('the layout never moves while it writes', (tester) async {
    // The clip is a paint effect, not a layout one: a caption that grew into
    // place would drag everything beside it along with it.
    await tester.pumpWidget(_host(const WriteIn(child: Text('order'))));
    await tester.pump(const Duration(milliseconds: 40));
    final early = tester.getSize(find.text('order'));

    await tester.pumpAndSettle();
    final settled = tester.getSize(find.text('order'));

    expect(early, settled);
  });

  testWidgets('reduced motion shows the word whole, with no clip', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const WriteIn(child: Text('order')), reduced: true),
    );
    await tester.pump();

    expect(_clip(), findsNothing);
    expect(find.text('order'), findsOneWidget);
  });
}
