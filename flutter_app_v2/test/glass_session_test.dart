import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/features/glass/glass_session_screen.dart';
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
        notes: '',
        qrCode: 'LW-1',
        createdAt: DateTime(2026),
      ),
    ],
    apparatus: [
      Apparatus(
        id: 'beaker',
        name: 'Beaker 250 mL',
        category: 'glassware',
        quantity: 5,
        initialQuantity: 6,
        lowStockThreshold: 2,
        notes: '',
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

Widget _app() => ProviderScope(
  overrides: [
    inventoryProvider.overrideWith(_DemoInventory.new),
    preferencesProvider.overrideWith(_Prefs.new),
    authProvider.overrideWith(_Auth.new),
  ],
  child: MaterialApp(
    theme: GlassTheme.dark(),
    home: const GlassSessionScreen(),
  ),
);

void main() {
  testWidgets('a session is counted by typing, never by tapping plus one', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    // The old screen's ±1 buttons are gone on purpose.
    expect(find.byIcon(Icons.add_circle_outline), findsNothing);
    expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
    expect(find.text('Nothing counted yet'), findsWidgets);

    // Rows are alphabetical, so the first one is the beaker.
    await tester.tap(find.text('Enter').first);
    await tester.pumpAndSettle();

    // The amount panel asks for a typed number, names the item, and says what
    // is on the shelf. Breaking glassware is not the same verb as using a
    // reagent, and the field says so.
    expect(find.text('Beaker 250 mL'), findsWidgets);
    expect(find.text('NUMBER BROKEN'), findsOneWidget);
    expect(find.textContaining('pcs on shelf now'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '25');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('1 item ready'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('Save 1 item'), findsOneWidget);
  });

  testWidgets('both shelves are in one list, and the filter narrows it', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('Beaker 250 mL'), findsOneWidget);
    expect(find.text('Hydrochloric acid'), findsOneWidget);

    await tester.tap(find.text('Chemicals'));
    await tester.pumpAndSettle();
    expect(find.text('Hydrochloric acid'), findsOneWidget);
    expect(find.text('Beaker 250 mL'), findsNothing);
  });

  testWidgets('a counted row can be taken back out of the session', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Enter').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '4');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('1 item ready'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    expect(find.text('Nothing counted yet'), findsWidgets);
  });
}
