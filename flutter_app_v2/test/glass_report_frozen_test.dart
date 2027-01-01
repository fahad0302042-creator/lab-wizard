import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/features/glass/glass_report_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/reports/data/closed_months.dart';

class _Inventory extends InventoryController {
  @override
  InventoryState build() => const InventoryState();
}

class _Prefs extends PreferencesController {
  @override
  AppPreferences build() => const AppPreferences();
}

class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(phase: AuthPhase.signedIn);
}

/// A month that was signed off, holding one row that no longer exists on the
/// shelf — the case that proves the screen is reading the frozen copy.
class _Closed extends ClosedMonthsController {
  @override
  Map<String, ClosedMonth> build() {
    final month = DateTime(2020, 1);
    return {
      ClosedMonth.keyFor(month): ClosedMonth(
        monthKey: ClosedMonth.keyFor(month),
        closedAt: DateTime(2020, 2, 3),
        reports: {
          ItemKind.chemical.name: const [
            ClosedRow(
              name: 'Signed-off reagent',
              subtitle: 'Xy',
              unit: 'mL',
              weHave: 12,
              added: 0,
              nowHave: 12,
              used: 30,
              left: 12,
            ),
          ],
        },
        events: {ItemKind.chemical.name: 2},
        lowStock: {ItemKind.chemical.name: 0},
      ),
    };
  }
}

Widget _app({bool closed = false}) => ProviderScope(
  overrides: [
    inventoryProvider.overrideWith(_Inventory.new),
    preferencesProvider.overrideWith(_Prefs.new),
    authProvider.overrideWith(_Auth.new),
    if (closed) closedMonthsProvider.overrideWith(_Closed.new),
  ],
  child: MaterialApp(
    theme: GlassTheme.dark(),
    home: const Scaffold(body: GlassReportScreen()),
  ),
);

/// Walks the month stepper back to January 2020.
Future<void> _goBack(WidgetTester tester) async {
  for (var i = 0; i < 140; i++) {
    final prev = find.text('‹');
    if (prev.evaluate().isEmpty) break;
    await tester.tap(prev);
    await tester.pump();
    if (find.textContaining('January 2020').evaluate().isNotEmpty) return;
  }
}

void main() {
  testWidgets('the current month says it is still open', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(find.textContaining('month is still open'), findsOneWidget);
    expect(find.text('Close'), findsNothing);
  });

  testWidgets('a closed month shows the frozen numbers, not a recount', (
    tester,
  ) async {
    await tester.pumpWidget(_app(closed: true));
    await tester.pumpAndSettle();
    await _goBack(tester);
    await tester.pumpAndSettle();

    expect(find.textContaining('these numbers are frozen'), findsOneWidget);
    expect(find.text('Reopen'), findsOneWidget);

    // The row exists only in the frozen copy: nothing on the shelf has it.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    // Twice: once in the table, once in the heaviest-draws list underneath it.
    expect(find.text('Signed-off reagent'), findsWidgets);
  });

  testWidgets('a past month that was never closed offers to close', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('‹'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Close '), findsOneWidget);
    expect(find.textContaining('reopen the month'), findsNothing);

    // First tap arms and explains; nothing is written yet.
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Tap again to close it'), findsOneWidget);
    expect(find.textContaining('Both shelves freeze together'), findsOneWidget);
  });
}
