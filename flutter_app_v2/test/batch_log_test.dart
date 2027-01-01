import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/glass_theme.dart';
import 'package:lab_wizard_v2/features/glass/glass_session_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

/// A batch is a real lab's shape: reagents and glassware in the same session,
/// written down once. These tests hold the two ways that breaks — the second
/// shelf being hidden behind a tab, and two saves where one was promised.
class _Shelf extends InventoryController {
  final writes = <String>[];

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
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
    apparatus: [
      Apparatus(
        id: 'beaker',
        name: 'Beaker',
        category: 'Glassware',
        quantity: 12,
        initialQuantity: 12,
        lowStockThreshold: 3,
        notes: '',
        createdAt: DateTime(2026),
      ),
    ],
  );

  @override
  Future<ConsumptionLog> applyAction({
    required String itemId,
    required ItemKind itemType,
    required InventoryAction action,
    required double amount,
    required String note,
    required DateTime date,
  }) async {
    writes.add('$itemId ${action.name} $amount');
    return ConsumptionLog(
      id: 'log-${writes.length}',
      itemId: itemId,
      itemType: itemType,
      action: action,
      amount: amount,
      note: note,
      loggedAt: date,
      createdAt: date,
    );
  }
}

class _Prefs extends PreferencesController {
  @override
  AppPreferences build() => const AppPreferences();
}

class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(phase: AuthPhase.signedIn);
}

Future<_Shelf> _open(WidgetTester tester) async {
  final shelf = _Shelf();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        inventoryProvider.overrideWith(() => shelf),
        preferencesProvider.overrideWith(_Prefs.new),
        authProvider.overrideWith(_Auth.new),
      ],
      child: MaterialApp(
        theme: GlassTheme.dark(),
        home: const GlassSessionScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return shelf;
}

/// Types an amount into the row whose button currently reads "Enter".
Future<void> _count(WidgetTester tester, String amount) async {
  await tester.tap(find.text('Enter').first);
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextFormField), amount);
  await tester.tap(find.text('Done'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('both shelves sit in one list, not behind a tab', (tester) async {
    await _open(tester);

    expect(find.text('Hydrochloric acid'), findsOneWidget);
    expect(find.text('Beaker'), findsOneWidget);
    // The shelves are a filter now, and it starts on All.
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Nothing counted yet'), findsWidgets);
  });

  testWidgets('one save writes a chemical and a piece of apparatus together', (
    tester,
  ) async {
    final shelf = await _open(tester);

    // Rows are alphabetical: Beaker first, then Hydrochloric acid.
    await _count(tester, '1');
    await _count(tester, '25');

    expect(find.text('Save 2 items'), findsOneWidget);
    await tester.tap(find.text('Save 2 items'));
    await tester.pumpAndSettle();

    expect(shelf.writes.length, 2);
    expect(
      shelf.writes.where((write) => write.contains('hcl consume 25.0')),
      hasLength(1),
    );
    // Glassware is broken, not consumed — the same distinction the copilot
    // makes sentence by sentence.
    expect(
      shelf.writes.where((write) => write.contains('beaker breakage 1.0')),
      hasLength(1),
    );

    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Logged 2 items'), findsOneWidget);
  });
}
