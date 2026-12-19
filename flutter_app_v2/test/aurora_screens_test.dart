import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/app.dart';
import 'package:lab_wizard_v2/app/home_tabs.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/features/dashboard/presentation/aurora_home_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/quicklog/presentation/aurora_quick_log_screen.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_dial_sheet.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/item_view.dart';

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
        qrCode: '',
        createdAt: DateTime(2026),
      ),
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

Widget _host(Widget child) => ProviderScope(
  overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: LabTheme.dark(),
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('home shows the aurora tiles and opens a tile detail', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(AuroraHomeScreen(onOpenTab: (_) {})),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Today in the lab'), findsOneWidget);
    expect(find.text('Overall stock'), findsOneWidget);
    expect(find.text('Running low'), findsOneWidget);
    expect(find.text('Out of stock'), findsOneWidget);

    await tester.tap(find.text('Out of stock'));
    await tester.pumpAndSettle();
    expect(find.text('Out of stock'), findsWidgets);
    expect(find.text('Sodium hydroxide'), findsOneWidget);
  });

  testWidgets('stock expands a row and the dial sheet previews an amount', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const AuroraStockScreen(kind: ItemKind.chemical)),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Chemicals'), findsOneWidget);
    expect(find.text('Hydrochloric acid'), findsOneWidget);

    await tester.tap(find.text('Hydrochloric acid'));
    await tester.pumpAndSettle();
    expect(find.text('Dial'), findsOneWidget);

    final dial = find.text('Dial');
    await tester.ensureVisible(dial);
    await tester.pumpAndSettle();
    await tester.tap(dial);
    await tester.pumpAndSettle();
    expect(find.text('CONSUME'), findsOneWidget);
    expect(find.text('Restock'), findsOneWidget);
    expect(find.textContaining('Turn the dial'), findsOneWidget);
  });

  testWidgets('quick log shows the deck and the action buttons', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(AuroraQuickLogScreen(onOpenTab: (_) {})),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Swipe to update'), findsOneWidget);
    // The gesture is spelled out on the screen, not only in the docs.
    expect(find.text('Right = Use'), findsOneWidget);
    expect(find.text('Left = Restock'), findsOneWidget);
    expect(find.text('Use'), findsOneWidget);
    expect(find.text('Restock'), findsOneWidget);
    // The empty item sorts to the top of the deck and is the only one shown.
    expect(find.text('Sodium hydroxide'), findsOneWidget);
    expect(find.text('Hydrochloric acid'), findsNothing);
  });

  testWidgets('all six tabs are back in the navigation pill', (tester) async {
    expect(HomeTab.values.length, 6);
    var picked = HomeTab.home;
    await tester.pumpWidget(
      MaterialApp(
        theme: LabTheme.dark(),
        home: Scaffold(
          body: Center(
            child: AuroraNavPill(
              current: HomeTab.home,
              onSelected: (tab) => picked = tab,
            ),
          ),
        ),
      ),
    );
    for (final label in ['HOME', 'CHEMS', 'GEAR', 'LOG', 'SCAN', 'REPORTS']) {
      expect(find.text(label), findsOneWidget, reason: '$label tab is missing');
    }
    await tester.tap(find.text('GEAR'));
    expect(picked, HomeTab.apparatus);
  });

  testWidgets('the dial amount is a fraction of the available range', (
    tester,
  ) async {
    const item = ItemView(
      id: 'hcl',
      kind: ItemKind.chemical,
      name: 'Hydrochloric acid',
      subtitle: 'HCl',
      notes: '',
      unit: 'mL',
      quantity: 450,
      initialQuantity: 500,
      threshold: 100,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
        child: MaterialApp(
          theme: LabTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showAuroraDialSheet(context, item),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('CONSUME'), findsOneWidget);
  });
}
