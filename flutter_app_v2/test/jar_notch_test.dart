import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/widgets/glass_jar.dart';
import 'package:lab_wizard_v2/core/widgets/jar_metrics.dart';

/// Setting an order level draws the notch into the jar. The risk this test
/// guards is not the drawing — it is the controller: a jar that starts with no
/// notch must survive gaining one, mid-frame, without leaking a ticker.
Widget _host(JarMetrics metrics) => MaterialApp(
  theme: LabTheme.light(),
  home: Scaffold(body: Center(child: GlassJar(metrics: metrics))),
);

void main() {
  testWidgets('a level that appears draws in without throwing', (tester) async {
    await tester.pumpWidget(
      _host(jarMetrics(quantity: 300, initialQuantity: 500, threshold: 0)),
    );
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      _host(jarMetrics(quantity: 300, initialQuantity: 500, threshold: 100)),
    );
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    expect(find.byType(GlassJar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a level that goes away leaves no ticker running', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(jarMetrics(quantity: 300, initialQuantity: 500, threshold: 100)),
    );
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      _host(jarMetrics(quantity: 300, initialQuantity: 500, threshold: 0)),
    );
    await tester.pumpAndSettle();

    // pumpAndSettle throws if anything is still ticking.
    expect(find.byType(GlassJar), findsOneWidget);
  });
}
