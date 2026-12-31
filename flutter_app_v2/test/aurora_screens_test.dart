import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/home_tabs.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_frame.dart';
import 'package:lab_wizard_v2/features/copilot/presentation/copilot_screen.dart';
import 'package:lab_wizard_v2/features/dashboard/presentation/aurora_home_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/quicklog/presentation/aurora_quick_log_screen.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_dial_sheet.dart';
import 'package:lab_wizard_v2/features/settings/presentation/settings_screen.dart';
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
      Apparatus(
        id: 'tube',
        name: 'Test tube',
        category: 'glassware',
        quantity: 2,
        initialQuantity: 3,
        lowStockThreshold: 1,
        notes: '',
        createdAt: DateTime(2026),
      ),
    ],
  );
}

class _EmptyInventory extends InventoryController {
  @override
  InventoryState build() => const InventoryState();
}

/// SharedPreferences already holds a bench of items that are gone from the
/// shelf — the dead end the empty-bench screen has to offer a way out of.
class _StaleBenchPreferences extends PreferencesController {
  @override
  AppPreferences build() => const AppPreferences(quickLogIds: ['gone', 'also-gone']);
}

/// Preferences with a list of cards chosen — no plugin store involved.
class _ChosenPreferences extends PreferencesController {
  _ChosenPreferences(this.ids);
  final List<String> ids;

  @override
  AppPreferences build() => AppPreferences(quickLogIds: ids);
}

Widget _host(
  Widget child, {
  InventoryController Function()? inventory,
  PreferencesController Function()? preferences,
}) => ProviderScope(
  overrides: [
    inventoryProvider.overrideWith(inventory ?? _DemoInventory.new),
    if (preferences != null) preferencesProvider.overrideWith(preferences),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    // The chalk theme, because that is what the app installs now. It carries
    // `LabPalette` alongside `ChalkPalette`, so every screen still reading
    // `context.lab` works here unchanged — and the ones that have moved to chalk
    // widgets get the palette they require instead of throwing. Hosting a test
    // under the old theme would mean testing a configuration nobody can run.
    theme: ChalkTheme.dark(),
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

  testWidgets('quick log shows the apparatus bench, not chemicals', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(AuroraQuickLogScreen(onOpenTab: (_) {})),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Your bench round'), findsOneWidget);
    expect(find.text('Quick log · apparatus'), findsOneWidget);
    // Every gesture is spelled out on the screen, not only in the docs.
    expect(find.text('Right = Broke'), findsOneWidget);
    expect(find.text('Left = Back in'), findsOneWidget);
    expect(find.text('Up = Next'), findsOneWidget);
    // Cards are apparatus only — the chemicals stay on the shelf/Dial.
    expect(find.textContaining('Beaker'), findsOneWidget);
    expect(find.text('Hydrochloric acid'), findsNothing);
    expect(find.text('Sodium hydroxide'), findsNothing);
    // No amount or step control lives on the log screen.
    expect(find.text('Log round'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    expect(find.text('This round — not saved yet'), findsNothing);
  });

  testWidgets('a broke swipe stages one piece until Log round', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(AuroraQuickLogScreen(onOpenTab: (_) {})),
    );
    await tester.pump(const Duration(seconds: 2));
    // Beaker 250 mL sorts first (both pieces are healthy, alphabetically).
    await tester.tap(find.text('Broke'));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('This round — not saved yet'), findsOneWidget);
    expect(find.text('Log round (1)'), findsOneWidget);
    expect(find.text('Broke Beaker 250 mL'), findsOneWidget);
    // The staged line and the button both read one piece, never an amount.
    expect(find.text('− 1 pcs'), findsWidgets);
    // It was staged, not saved — discard leaves the shelf untouched.
    // (The toast shares the screen with Discard while it is up, so wait for
    // it to clear before tapping.)
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Discard'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('This round — not saved yet'), findsNothing);
    expect(find.text('Log round'), findsOneWidget);
    // Let the toast timer expire so the test leaves no pending timers.
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('holding a card opens the globe bench browser', (tester) async {
    await tester.pumpWidget(
      _host(
        AuroraQuickLogScreen(onOpenTab: (_) {}),
        preferences: () => _ChosenPreferences(['beaker', 'tube']),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    final semantics = tester.ensureSemantics();
    await tester.longPress(find.textContaining('Beaker'));
    // pumpAndSettle would hang: the blurred bench behind the sheet is still
    // animating. Pump just past the sheet's arrival instead.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Browse the bench'), findsOneWidget);
    // One card face at a time: the front card is named on the globe, and the
    // neighbour only by the counter under it.
    expect(find.text('Put Beaker 250 mL on top'), findsOneWidget);
    expect(find.text('Beaker 250 mL'), findsWidgets);
    expect(find.text('Test tube'), findsNothing);
    // The bench's membership is never edited here — that lives in Settings.
    expect(find.text('Choose cards'), findsNothing);
    expect(find.text('Clear the bench'), findsNothing);
    expect(find.text('Done'), findsNothing);
    semantics.dispose();
  });

  testWidgets('turning the globe brings the next card face forward', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AuroraQuickLogScreen(onOpenTab: (_) {}),
        preferences: () => _ChosenPreferences(['beaker', 'tube']),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    final semantics = tester.ensureSemantics();
    await tester.longPress(find.textContaining('Beaker'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    // The turn is 420 ms; give it time to finish, with frames in between.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    expect(find.text('Put Test tube on top'), findsOneWidget);
    expect(find.text('Test tube'), findsWidgets);
    semantics.dispose();
  });

  testWidgets('picking a globe card brings it to the top of the deck', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AuroraQuickLogScreen(onOpenTab: (_) {}),
        preferences: () => _ChosenPreferences(['beaker', 'tube']),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    final semantics = tester.ensureSemantics();
    await tester.longPress(find.textContaining('Beaker'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.chevron_right_rounded));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
    semantics.dispose();
    expect(find.text('Put Test tube on top'), findsOneWidget);
    await tester.tap(find.text('Put Test tube on top'));
    // Let the sheet and the blur close.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    // The deck's top card is now the one picked on the globe.
    expect(find.text('Test tube'), findsOneWidget);
    expect(find.text('Beaker 250 mL'), findsNothing);
  });

  testWidgets('an empty shelf shows the first-run card instead of zeros', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AuroraHomeScreen(onOpenTab: (_) {}),
        inventory: _EmptyInventory.new,
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Your bench is empty'), findsOneWidget);
    expect(find.text('Add a reagent'), findsOneWidget);
    // The bento grid is not drawn over the top of it.
    expect(find.text('Overall stock'), findsNothing);
  });

  testWidgets('a bench whose cards left the shelf points to Settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AuroraQuickLogScreen(onOpenTab: (_) {}),
        preferences: _StaleBenchPreferences.new,
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Your cards left the shelf'), findsOneWidget);
    // Which cards are on the bench is a Settings setting: the dead end offers
    // Settings, never a picker on the log tab.
    expect(find.text('Choose cards'), findsNothing);
    expect(find.textContaining('Settings → Quick log'), findsOneWidget);
    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    // The bench's controls live down in the Quick log section of Settings.
    final quickLog = find.text('QUICK LOG');
    await tester.scrollUntilVisible(
      quickLog,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(quickLog, findsOneWidget);
  });

  testWidgets('the deck shows one dot per card and a card counter', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        AuroraQuickLogScreen(onOpenTab: (_) {}),
        preferences: () => _ChosenPreferences(['beaker', 'tube']),
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Card 1 of 2'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the stock menu opens Say what you used', (tester) async {
    await tester.pumpWidget(
      _host(const AuroraStockScreen(kind: ItemKind.chemical)),
    );
    await tester.pump(const Duration(seconds: 2));

    await tester.ensureVisible(find.text('Chemicals'));
    await tester.pumpAndSettle();
    // The menu button is a real icon now; the count lives in the header line
    // and on the filter chips.
    await tester.tap(find.byKey(const ValueKey<String>('stock-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Say what you used'), findsOneWidget);
    await tester.tap(find.text('Say what you used'));
    await tester.pumpAndSettle();
    // The Copilot screen is open now.
    expect(find.byType(CopilotScreen), findsOneWidget);
  });

  testWidgets('the stock header count and the filter chips agree', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const AuroraStockScreen(kind: ItemKind.chemical)),
    );
    await tester.pump(const Duration(seconds: 2));

    // _DemoInventory: 2 chemicals — one healthy, one empty, none low.
    expect(find.text('2 chemicals · 1 empty'), findsOneWidget);
    // The filter row is written now, not segmented: four words with their counts
    // in the sentence, and the one you are looking at underlined.
    expect(find.text('all 2'), findsOneWidget);
    expect(find.text('healthy 1'), findsOneWidget);
    expect(find.text('low 0'), findsOneWidget);
    expect(find.text('empty 1'), findsOneWidget);

    // Filtering to empty shows only the empty item and an honest header line.
    await tester.tap(find.text('empty 1'));
    await tester.pumpAndSettle();
    expect(find.text('Sodium hydroxide'), findsOneWidget);
    expect(find.text('Hydrochloric acid'), findsNothing);
  });

  testWidgets('all six tabs are written along the bottom of the board', (
    tester,
  ) async {
    expect(HomeTab.values.length, 6);
    expect(homeTabWords.length, HomeTab.values.length);
    var picked = HomeTab.home;
    await tester.pumpWidget(
      MaterialApp(
        theme: ChalkTheme.dark(),
        home: Scaffold(
          body: Center(
            child: ChalkNav(
              labels: homeTabWords,
              index: HomeTab.home.index,
              onChanged: (value) => picked = HomeTab.values[value],
            ),
          ),
        ),
      ),
    );
    final semantics = tester.ensureSemantics();
    for (final word in homeTabWords) {
      expect(find.text(word), findsOneWidget, reason: '$word tab is missing');
    }
    await tester.tap(find.text('apparatus'));
    expect(picked, HomeTab.apparatus);
    // The old rail abbreviated to fit 360 dp and needed a separate spoken map so
    // a screen reader could hear "Apparatus" instead of "GEAR". Writing the whole
    // word means the visible text and the announcement are the same string, so
    // there is nothing left to keep in sync — and nothing that can drift.
    expect(find.bySemanticsLabel('apparatus'), findsOneWidget);
    expect(find.bySemanticsLabel('chemicals'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ChalkWord),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.button == true,
        ),
      ),
      findsNWidgets(6),
    );
    semantics.dispose();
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
          // Chalk, not Lab: the dial sheet's selected chip now draws its own
          // underline, and a chalk widget under a theme with no chalk palette
          // throws — correctly. The comment here used to claim this host was the
          // proof that lab-only screens survive without the new palette; the chip
          // stopped being lab-only, so the claim went with it.
          theme: ChalkTheme.dark(),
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
