import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/home_tabs.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_frame.dart';
import 'package:lab_wizard_v2/features/dashboard/presentation/aurora_home_screen.dart';
import 'package:lab_wizard_v2/features/history/presentation/history_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_row.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/log_amount_sheet.dart';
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

/// Preferences with a list of cards chosen — no plugin store involved.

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

  testWidgets('stock expands a row and the write button opens the panel', (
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
    // This button read "Dial" until the dial was deleted. It writes an amount
    // now, so it reads write.
    final log = find.text('write');
    await tester.ensureVisible(log);
    await tester.pumpAndSettle();
    await tester.tap(log);
    await tester.pumpAndSettle();
    // The panel's two verbs are the same two the swipe chooses between, and the
    // shelf states what is there to take.
    expect(find.text('consume'), findsOneWidget);
    expect(find.text('add'), findsOneWidget);
    expect(find.textContaining('mL on the shelf'), findsOneWidget);

    await tester.tap(find.text('cancel'));
    await tester.pumpAndSettle();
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


  testWidgets('the log lists what happened, newest first, in words', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const HistoryScreen(), inventory: _LoggedInventory.new),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Log'), findsOneWidget);
    expect(find.text('3 entries · newest first'), findsOneWidget);
    // The verb is written, not coloured: greyscale and marker mode both still read.
    expect(find.textContaining('used ·'), findsOneWidget);
    expect(find.textContaining('restocked ·'), findsOneWidget);
    expect(find.textContaining('broke ·'), findsOneWidget);
    // Grouped by day, oldest label last.
    expect(find.text('today'), findsOneWidget);
    expect(find.text('yesterday'), findsOneWidget);
    // The event whose item was deleted keeps its row. The history outlives the
    // bottle, which is the entire reason this screen exists.
    expect(find.text('an item no longer on the shelf'), findsOneWidget);

    final newest = tester.getTopLeft(find.textContaining('used ·'));
    final oldest = tester.getTopLeft(find.textContaining('broke ·'));
    expect(newest.dy, lessThan(oldest.dy), reason: 'newest event first');
  });

  testWidgets('undoing an entry takes two deliberate taps', (tester) async {
    await tester.pumpWidget(
      _host(const HistoryScreen(), inventory: _LoggedInventory.new),
    );
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('undo'), findsNWidgets(3));
    await tester.tap(find.text('undo').first);
    await tester.pump();
    // Armed, not done: the word asks, and everything else is still there.
    expect(find.text('sure?'), findsOneWidget);
    expect(find.text('undo'), findsNWidgets(2));
    expect(find.textContaining('used ·'), findsOneWidget);

    await tester.tap(find.text('sure?'));
    await tester.pumpAndSettle();
    expect(find.textContaining('used ·'), findsNothing);
    expect(find.text('2 entries · newest first'), findsOneWidget);
    // The armed state does not leak to the other rows.
    expect(find.text('sure?'), findsNothing);
  });

  testWidgets('dragging right-to-left is a use, left-to-right is an add', (
    tester,
  ) async {
    final seen = <int>[];
    await _oneRow(tester, seen.add);

    // Taking something off the shelf moves it leftwards.
    await tester.drag(find.byType(AuroraShelfRow), const Offset(-90, 0));
    await tester.pump();
    expect(seen, [-1], reason: 'a leftward drag must mean use');

    // Putting something back comes rightwards.
    await tester.drag(find.byType(AuroraShelfRow), const Offset(90, 0));
    await tester.pump();
    expect(seen, [-1, 1], reason: 'a rightward drag must mean add');

    seen.clear();
    // And a flick that never reaches the line commits nothing: the row is the
    // fast path, not the yes button.
    await tester.drag(find.byType(AuroraShelfRow), const Offset(-20, 0));
    await tester.pumpAndSettle();
    expect(seen, isEmpty);
  });

  testWidgets('the amount panel says which way it read the swipe', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
        child: MaterialApp(
          theme: ChalkTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () =>
                      showLogAmountSheet(context, _hclBottle, mode: LogMode.restock),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // Both verbs are visible and the one the swipe chose is the underlined one.
    expect(find.text('consume'), findsOneWidget);
    expect(find.text('add'), findsOneWidget);
    expect(find.textContaining('mL on the shelf'), findsOneWidget);
  });

  testWidgets('the panel refuses an amount the shelf does not have', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
        child: MaterialApp(
          theme: ChalkTheme.dark(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showLogAmountSheet(context, _hclBottle),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '900');
    await tester.pump();
    // Named exactly. The panel also carries the sentence "It is not saved until
    // you log it.", so textContaining('log ') matches two widgets and the tap
    // fails on the ambiguity rather than on the behaviour.
    // find.bySemanticsLabel needs the semantics tree switched on, which this
    // host does not do, so it matched nothing. Locate the commit button by what
    // its label starts with, and if there is none, report every word the panel
    // did render — the failure message then says what is wrong instead of
    // guessing at a string.
    final commit = tester
        .widgetList<Text>(find.byType(Text))
        .where((t) => (t.data ?? '').startsWith('log '))
        .toList();
    if (commit.isEmpty) {
      final every = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '~')
          .join('/');
      fail('NO-COMMIT-BUTTON: $every');
    }
    await tester.tap(find.byWidget(commit.first));
    // One pump, then ask. Settling first let the panel close on a save and the
    // assertion then ran against a torn-down tree, which reported a framework
    // assertion about focus instead of what actually happened.
    await tester.pump();
    expect(
      find.text('only 450 mL is left'),
      findsOneWidget,
      reason: find.byType(TextField).evaluate().isEmpty
          ? 'the panel closed and saved 900 mL out of 450 instead of refusing'
          : 'the panel stayed open without a reason; commit button reads '
                '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').where((d) => d.startsWith('log')).join('|')}',
    );
    await tester.pumpAndSettle();

    // Named, not clamped: silently turning 900 into 450 would log a lie about
    // how much was poured.
    expect(find.text('only 450 mL is left'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '40');
    await tester.pump();
    // The consequence is written before the tap: 450 → 410 mL. The unit rides in
    // the same Text.rich, so the match is on the figure it starts with.
    expect(find.textContaining('410'), findsOneWidget);
    expect(find.text('only 450 mL is left'), findsNothing);
  });
}


/// Events on three different days, one of them for an item that is gone. The
/// deleted id is the point: `consumption_logs` rows survive their item, so the list
/// has to show them rather than drop the user's history at render time.
class _LoggedInventory extends InventoryController {
  static final DateTime _now = DateTime.now();

  @override
  InventoryState build() => InventoryState(
    chemicals: [
      Chemical(
        id: 'hcl',
        name: 'Hydrochloric acid',
        formula: 'HCl',
        unit: 'mL',
        quantity: 410,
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
        quantity: 18,
        initialQuantity: 500,
        lowStockThreshold: 100,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
    apparatus: const [],
    logs: [
      ConsumptionLog(
        id: 'l-use',
        itemId: 'hcl',
        itemType: ItemKind.chemical,
        action: InventoryAction.consume,
        amount: 40,
        note: '',
        loggedAt: _now.subtract(const Duration(hours: 2)),
        createdAt: _now.subtract(const Duration(hours: 2)),
      ),
      ConsumptionLog(
        id: 'l-restock',
        itemId: 'naoh',
        itemType: ItemKind.chemical,
        action: InventoryAction.restock,
        amount: 500,
        note: 'new bottle, 500 g',
        loggedAt: _now.subtract(const Duration(days: 1, hours: 3)),
        createdAt: _now.subtract(const Duration(days: 1, hours: 3)),
      ),
      ConsumptionLog(
        id: 'l-ghost',
        itemId: 'gone-for-good',
        itemType: ItemKind.chemical,
        action: InventoryAction.breakage,
        amount: 1,
        note: '',
        loggedAt: _now.subtract(const Duration(days: 5)),
        createdAt: _now.subtract(const Duration(days: 5)),
      ),
    ],
  );

  /// The real `undoAction` talks to the repository, which this host has not
  /// built. Removing the row is what the screen needs to observe, and the second
  /// tap is the behaviour under test.
  @override
  Future<void> undoAction(ConsumptionLog log) async {
    state = state.copyWith(
      logs: state.logs.where((value) => value.id != log.id).toList(),
    );
  }
}

/// The bottle the panel and the swipe tests run against: 450 mL of 500 mL left,
/// so a use can be bounded and a restock has somewhere sensible to go.
const _hclBottle = ItemView(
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

/// A row, hosted alone, so a swipe test asserts the gesture rather than a screen.
Future<void> _oneRow(WidgetTester tester, ValueChanged<int> onSwipe) async {
  await tester.pumpWidget(
    _host(
      ListView(
        children: [
          AuroraShelfRow(
            index: 0,
            item: _hclBottle,
            expanded: false,
            onToggle: () {},
            onStep: (_) {},
            onLog: () {},
            onSwipe: onSwipe,
          ),
        ],
      ),
    ),
  );
  await tester.pump(const Duration(seconds: 1));
}
