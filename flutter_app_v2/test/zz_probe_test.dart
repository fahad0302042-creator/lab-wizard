import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_screen.dart';
import 'font_fixture.dart';

/// TEMPORARY. One short failure string, because the CI comment truncates long ones
/// and the shelf board stopped rendering rows with no exception to explain it.
void main() {
  setUpAll(loadAppFonts);

  testWidgets('probe', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ChalkTheme.dark(),
          builder: (context, child) => ChalkBackdrop(child: child!),
          home: const Scaffold(body: AuroraStockScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    final texts = find.byType(Text).evaluate().map((e) {
      final d = (e.widget as Text).data ?? '';
      return d.isEmpty ? '-' : d;
    }).take(6).join('/');
    fail('P|${find.byType(TextField).evaluate().length}|${texts.length}|$texts');
  });
}
