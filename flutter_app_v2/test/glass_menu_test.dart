import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/features/glass/glass_menu_sheet.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

class _DemoInventory extends InventoryController {
  @override
  InventoryState build() => InventoryState(
    chemicals: [
      Chemical(
        id: 'naoh',
        name: 'Sodium hydroxide',
        formula: 'NaOH',
        unit: 'g',
        quantity: 0,
        initialQuantity: 500,
        lowStockThreshold: 100,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
  );
}

/// Preferences without the plugin store behind them.
class _Prefs extends PreferencesController {
  @override
  AppPreferences build() => const AppPreferences();
}

/// Signed in, with no Supabase client to reach for.
class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(phase: AuthPhase.signedIn);
}

class _Opener extends StatelessWidget {
  const _Opener();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => showGlassMenu(context),
        child: const Text('open menu'),
      ),
    ),
  );
}

Widget _app() => ProviderScope(
  overrides: [
    inventoryProvider.overrideWith(_DemoInventory.new),
    preferencesProvider.overrideWith(_Prefs.new),
    authProvider.overrideWith(_Auth.new),
  ],
  child: MaterialApp(theme: GlassTheme.dark(), home: const _Opener()),
);

void main() {
  testWidgets('the menu offers every route the tabs cannot reach', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();

    expect(find.text('Log a session'), findsOneWidget);
    expect(find.text('Order plan'), findsOneWidget);
    expect(find.text('Print QR labels'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    // One item is empty, so the order line counts it rather than saying nothing
    // is due.
    expect(find.text('1 to order'), findsOneWidget);
  });

  testWidgets('settings opens over the tabs and closes back to them', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('ACCOUNT'), findsOneWidget);
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('Reduce motion'), findsOneWidget);
    // The chalk board picker is gone: there is no board to pick on glass.
    expect(find.text('Marker instead of chalk'), findsNothing);

    // Sync and export are further down the list than a test viewport reaches.
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('ALERTS'), findsOneWidget);
    expect(find.text('SYNC'), findsOneWidget);
    expect(find.text('EXPORT'), findsOneWidget);
    expect(find.text('Share inventory CSV'), findsOneWidget);

    // The way back does not scroll away with the list.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('open menu'), findsOneWidget);
  });

  testWidgets('a refused change is reported in settings, not as uploading', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inventoryProvider.overrideWith(_StuckInventory.new),
          preferencesProvider.overrideWith(_Prefs.new),
          authProvider.overrideWith(_Auth.new),
        ],
        child: MaterialApp(
          theme: GlassTheme.dark(),
          home: const _Opener(),
        ),
      ),
    );
    await tester.tap(find.text('open menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.textContaining('have been refused'), findsOneWidget);
    expect(find.text('Retry refused changes'), findsOneWidget);
  });
}

class _StuckInventory extends _DemoInventory {
  @override
  InventoryState build() => InventoryState(
    stuckCount: 2,
    chemicals: super.build().chemicals,
  );
}
