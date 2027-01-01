import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/features/glass/glass_stock_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

class _DemoInventory extends InventoryController {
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
        notes: 'fume hood',
        qrCode: 'LW-1',
        createdAt: DateTime(2026),
      ),
    ],
  );
}

class _Prefs extends PreferencesController {
  @override
  AppPreferences build() => const AppPreferences();
}

class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(phase: AuthPhase.signedIn);
}

Widget _app(Widget child) => ProviderScope(
  overrides: [
    inventoryProvider.overrideWith(_DemoInventory.new),
    preferencesProvider.overrideWith(_Prefs.new),
    authProvider.overrideWith(_Auth.new),
  ],
  child: MaterialApp(
    theme: GlassTheme.dark(),
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('the stock header opens a new-reagent sheet, and it validates', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const GlassStockScreen()));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    expect(find.text('New reagent'), findsOneWidget);
    expect(find.text('NAME'), findsOneWidget);
    expect(find.text('FORMULA'), findsOneWidget);
    expect(find.text('Add to shelf'), findsOneWidget);
    // Units are chips, so a unit that is not in the list cannot be invented.
    expect(find.text('mL'), findsWidgets);

    // An unnamed item cannot be added: the form stops it before the database
    // is ever asked.
    await tester.tap(find.text('Add to shelf'));
    await tester.pumpAndSettle();
    expect(find.text('Give it a name'), findsOneWidget);
    expect(find.text('Enter an amount'), findsOneWidget);
  });

  testWidgets('a row opens its panel, and the panel opens the editor', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const GlassStockScreen()));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Hydrochloric acid'));
    await tester.pumpAndSettle();
    expect(find.text('Reagent'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();

    expect(find.text('Edit item'), findsOneWidget);
    expect(find.text('ON THE SHELF NOW'), findsOneWidget);
    expect(find.text('Save changes'), findsOneWidget);
    // The destructive action states what survives it.
    expect(find.text('Remove Hydrochloric acid'), findsOneWidget);
    expect(find.text('Past entries are never deleted with it'), findsOneWidget);

    // First tap only arms it. The sheet scrolls, and the button sits at the
    // bottom of a taller-than-viewport form.
    await tester.ensureVisible(find.text('Remove Hydrochloric acid'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove Hydrochloric acid'));
    await tester.pumpAndSettle();
    expect(find.text('Tap again to remove it'), findsOneWidget);
    expect(find.textContaining('stay in the Journal'), findsOneWidget);
  });
}
