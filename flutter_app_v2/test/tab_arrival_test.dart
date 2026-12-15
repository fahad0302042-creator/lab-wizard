import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/motion.dart';

/// A tab change has to read as movement, not as a swap. The page that arrives
/// is the transition — the stack underneath keeps every tab alive.
Widget _host(int index, {bool reduced = false}) {
  return MaterialApp(
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduced,
          size: const Size(390, 844),
        ),
        child: LabTabArrival(index: index, child: Text('page $index')),
      ),
    ),
  );
}

double _opacity(WidgetTester tester) =>
    tester.widget<Opacity>(find.byKey(LabTabArrival.opacityKey)).opacity;

void main() {
  testWidgets('a tab change lifts the arriving page into place', (tester) async {
    await tester.pumpWidget(_host(0));
    await tester.pumpAndSettle();
    expect(_opacity(tester), 1);

    await tester.pumpWidget(_host(1));
    await tester.pump(const Duration(milliseconds: 32));
    final mid = _opacity(tester);
    expect(mid, greaterThan(0));
    expect(mid, lessThan(1));

    await tester.pump(const Duration(milliseconds: 400));
    expect(_opacity(tester), 1);
    expect(find.text('page 1'), findsOneWidget);
  });

  testWidgets('staying on the same tab does not re-run the arrival', (
    tester,
  ) async {
    await tester.pumpWidget(_host(2));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_host(2));
    await tester.pump();

    expect(_opacity(tester), 1);
  });

  testWidgets('reduced motion arrives without animating', (tester) async {
    await tester.pumpWidget(_host(0, reduced: true));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_host(1, reduced: true));
    await tester.pump();

    expect(_opacity(tester), 1);
    expect(find.text('page 1'), findsOneWidget);
  });
}
