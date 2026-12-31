import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/home_tabs.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_frame.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_marks.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/copilot/presentation/copilot_screen.dart';
import 'package:lab_wizard_v2/features/reports/domain/monthly_report.dart';
import 'package:lab_wizard_v2/features/reports/presentation/usage_bars.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/item_sheet.dart';
import 'package:lab_wizard_v2/features/dashboard/presentation/aurora_home_screen.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_screen.dart';
import 'package:lab_wizard_v2/features/quicklog/presentation/aurora_quick_log_screen.dart';
import 'package:lab_wizard_v2/core/widgets/aurora.dart';

/// Screenshots of the real widgets, rendered on a runner and uploaded as an
/// artifact so a phone-only review can see the UI without installing it.
///
/// Deliberately *not* named `*_test.dart`: `flutter test` leaves it alone, so a
/// Skia or font difference on a runner can never fail a build. CI runs it
/// explicitly with `--update-goldens` and publishes the PNGs.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets('the item sheet', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey<String>('shot'),
        child: ProviderScope(
          overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
          child: _app(const _SheetDemo()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open hydrochloric acid'));
    await tester.pumpAndSettle();

    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/item_sheet.png'),
    );
  });

  testWidgets('the usage bars', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      _app(const _BarsScreen()),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/usage_bars.png'),
    );
  });

  testWidgets('the copilot on a past month', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
        child: _app(
          const RepaintBoundary(
            key: ValueKey<String>('shot'),
            child: CopilotScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'what did we use in October',
    );
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pumpAndSettle();

    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/copilot_month.png'),
    );
  });

  testWidgets('the copilot', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
        child: _app(
          const RepaintBoundary(
            key: ValueKey<String>('shot'),
            child: CopilotScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // A question, not an action: the demo inventory cannot write, and the
    // answer — jar, level, order point — is the thing worth photographing.
    await tester.tap(find.text('how much HCl do we have'));
    await tester.pumpAndSettle();

    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/copilot.png'),
    );
  });

  testWidgets('aurora home', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey<String>('shot'),
        child: ProviderScope(
          overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
          child: _app(
            const AuroraBackdrop(
              animate: false,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: AuroraHomeScreen(onOpenTab: _noopTab),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/aurora_home.png'),
    );
  });

  testWidgets('aurora stock', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey<String>('shot'),
        child: ProviderScope(
          overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
          child: _app(
            const AuroraBackdrop(
              animate: false,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: AuroraStockScreen(kind: ItemKind.chemical),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/aurora_stock.png'),
    );
  });

  testWidgets('aurora quick log', (tester) async {
    await _setUpView(tester);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey<String>('shot'),
        child: ProviderScope(
          overrides: [inventoryProvider.overrideWith(_DemoInventory.new)],
          child: _app(
            const AuroraBackdrop(
              animate: false,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: AuroraQuickLogScreen(onOpenTab: _noopTab),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await expectLater(
      find.byKey(const ValueKey<String>('shot')),
      matchesGoldenFile('goldens/aurora_quicklog.png'),
    );
  });

  // One render per board, plus marker mode. This is the set that answers the
  // only question the skin choice actually poses, and it is why the goldens
  // exist: the boards differ by more than 4:1 in luminance, and no amount of
  // describing that in words substitutes for looking at it.
  for (final skin in ChalkBoard.values) {
    testWidgets('the board, ${skin.name}', (tester) async {
      await _setUpView(tester);
      final key = ValueKey<String>('board:${skin.name}');
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: _app(const _BoardDemo(), skin: skin),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(find.byKey(key), matchesGoldenFile('goldens/board_${skin.name}.png'));
    });
  }

  testWidgets('the board with a marker instead of chalk', (tester) async {
    await _setUpView(tester);
    const key = ValueKey<String>('board:marker');
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: _app(const _BoardDemo(), marker: true),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(find.byKey(key), matchesGoldenFile('goldens/board_marker.png'));
  });
}

/// The OFL faces the app bundles. Without them the test font draws every
/// glyph as a box, which makes a screenshot worthless.
Future<void> _loadFonts() async {
  // The Aurora faces only: Outfit for the UI and JetBrains Mono for formulas.
  // The old notebook faces (Kalam, Caveat) are no longer bundled or used.
  final outfit = FontLoader('Outfit')
    ..addFont(rootBundle.load('assets/fonts/Outfit-Variable.ttf'));
  final mono = FontLoader('JetBrainsMono')
    ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Variable.ttf'));
  // The two handwritten faces. Without these the chalk renders as a row of
  // boxes, which is the one outcome that would make the whole golden set
  // useless for judging this design — the marks are the design.
  final hand = FontLoader('Caveat')
    ..addFont(rootBundle.load('assets/fonts/Caveat.ttf'));
  final written = FontLoader('ArchitectsDaughter')
    ..addFont(rootBundle.load('assets/fonts/ArchitectsDaughter.ttf'));
  await Future.wait([outfit.load(), mono.load(), hand.load(), written.load()]);
}

Future<void> _setUpView(WidgetTester tester) async {
  tester.view.physicalSize = const Size(780, 1688);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// The app's theme with the bundled Outfit face as the base, so the copy is
/// legible in a golden (the test environment has no system sans).
///
/// Button labels are the exception: the app leaves them on the theme's font,
/// and a test has no device font — they would render as a row of boxes. They
/// are swapped onto Outfit here, and nowhere else.
ThemeData _themeForShots(ThemeData base) {
  ButtonStyle? relabel(ButtonStyle? style) => style?.copyWith(
    textStyle: const WidgetStatePropertyAll<TextStyle?>(
      TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Outfit'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Outfit'),
    filledButtonTheme: FilledButtonThemeData(
      style: relabel(base.filledButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: relabel(base.textButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: relabel(base.outlinedButtonTheme.style),
    ),
  );
}

/// Chalk theme for the renders.
///
/// `_themeForShots` cannot be used here: it rewrites the whole text theme onto
/// Outfit, which would erase the exact thing these shots exist to show. Only
/// button labels are moved off the missing device font, because a Material
/// button that inherits the theme's handwritten face at 13px is illegible on a
/// board and illegible in a golden.
ThemeData _chalkForShots(ChalkBoard skin, {bool marker = false}) {
  final base = ChalkTheme.dark(skin: skin, markerMode: marker);
  WidgetStateProperty<TextStyle?> label() =>
      const WidgetStatePropertyAll<TextStyle?>(
        TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w600),
      );
  return base.copyWith(
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(textStyle: label()),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(textStyle: label()),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(textStyle: label()),
    ),
  );
}

Widget _app(Widget child, {ChalkBoard skin = ChalkBoard.green, bool marker = false}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    // The chalk theme, because the app runs the chalk theme now. Every screen
    // below still reads `context.lab`, and the bridge is what this proves: the
    // Aurora layouts survive the switch untouched while the surface changes.
    theme: _chalkForShots(skin, marker: marker),
    // Buttons and other widgets that inherit rather than read the theme would
    // otherwise fall back to the test font, which draws every glyph as a box.
    builder: (context, route) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'Outfit'),
      child: route ?? const SizedBox.shrink(),
    ),
    home: child,
  );
}

/// The shelf's status grammar on a board, in the arrangement it is used in.
///
/// The marks were built and tested one at a time, which proves they draw and
/// says nothing about whether a board *carries* them. This is the render to
/// judge: fine items unmarked, one low item underlined twice in yellow, one
/// empty name struck through in pink with its quantity boxed, and the words
/// 'low!' and 'gone!!!' beside them so colour is never the only signal.
class _BoardDemo extends StatelessWidget {
  const _BoardDemo();

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    return ChalkBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const ChalkTitle(
                  text: 'Stock',
                  caption: 'tuesday 3 july · 6 low',
                ),
                const SizedBox(height: 16),
                _row(context, 'Hydrochloric acid 0.1 M', '450', 'mL'),
                _row(
                  context,
                  'Sodium hydroxide pellets',
                  '18',
                  'g',
                  tone: palette.yellow,
                  low: true,
                ),
                _row(
                  context,
                  'Ethanol 95%',
                  '0',
                  'mL',
                  tone: palette.pink,
                  gone: true,
                ),
                _row(context, 'Copper sulfate pentahydrate', '240', 'g'),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    ChalkNote('uses this week', color: palette.chalkDim, size: 16),
                    const SizedBox(width: 14),
                    const ChalkTally(count: 9, seedKey: 'shot:tally'),
                  ],
                ),
                const Spacer(),
                ChalkTray(
                  sticks: <ChalkStick>[
                    ChalkStick(
                      color: palette.pink,
                      length: 30,
                      lit: true,
                      label: '1 empty',
                    ),
                    ChalkStick(
                      color: palette.yellow,
                      length: 22,
                      lit: true,
                      label: '1 to order',
                    ),
                    ChalkStick(color: palette.blue, length: 16, label: 'synced'),
                  ],
                  onUndo: () {},
                  undoEnabled: true,
                ),
                const SizedBox(height: 2),
                ChalkNav(
                  labels: homeTabWords,
                  index: 1,
                  onChanged: (_) {},
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String name,
    String qty,
    String unit, {
    Color? tone,
    bool low = false,
    bool gone = false,
  }) {
    final palette = context.chalk;
    final label = Text(
      name,
      style: ChalkType.written(
        palette,
        size: 15,
        color: gone ? palette.chalkDim : palette.chalk,
      ),
    );
    final marked = gone
        ? ChalkStrike(
            seedKey: 'shot:gone:$name',
            color: palette.pink,
            child: label,
          )
        : low
        ? ChalkDoubleUnderline(
            seedKey: 'shot:low:$name',
            color: palette.yellow,
            child: label,
          )
        : label;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          Expanded(child: marked),
          if (low || gone)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: ChalkNote(
                low ? 'low!' : 'gone!!!',
                color: tone,
                size: 15,
              ),
            ),
          ChalkNumber(
            value: qty,
            unit: unit,
            seedKey: 'shot:qty:$name',
            color: tone,
            size: 22,
            mark: gone ? ChalkNumberMark.box : null,
          ),
        ],
      ),
    );
  }
}


void _noopTab(HomeTab _) {}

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
        notes: 'Keep in the acid cabinet.',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
      Chemical(
        id: 'naoh',
        name: 'Sodium hydroxide',
        formula: 'NaOH',
        unit: 'g',
        quantity: 80,
        initialQuantity: 500,
        lowStockThreshold: 100,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
    // A month's worth of use, so the copilot has something to report on.
    logs: [
      ConsumptionLog(
        id: 'l1',
        itemId: 'hcl',
        itemType: ItemKind.chemical,
        action: InventoryAction.consume,
        amount: 120,
        note: '',
        loggedAt: DateTime(2026, 10, 4),
        createdAt: DateTime(2026, 10, 4),
      ),
      ConsumptionLog(
        id: 'l2',
        itemId: 'naoh',
        itemType: ItemKind.chemical,
        action: InventoryAction.consume,
        amount: 60,
        note: '',
        loggedAt: DateTime(2026, 10, 9),
        createdAt: DateTime(2026, 10, 9),
      ),
    ],
  );
}

class _SheetDemo extends StatelessWidget {
  const _SheetDemo();

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Scaffold(
      backgroundColor: lab.bone,
      body: Center(
        child: TextButton(
          onPressed: () => showItemSheet(
            context,
            itemId: 'hcl',
            kind: ItemKind.chemical,
          ),
          child: const Text('Open hydrochloric acid'),
        ),
      ),
    );
  }
}

const _demoBars = <UsageBar>[
  UsageBar(
    share: .92,
    row: ReportRow(
      id: 'hcl',
      name: 'Hydrochloric acid',
      subtitle: 'HCl',
      unit: 'mL',
      weHave: 500,
      added: 0,
      nowHave: 500,
      used: 460,
      left: 40,
    ),
  ),
  UsageBar(
    share: .64,
    row: ReportRow(
      id: 'naoh',
      name: 'Sodium hydroxide',
      subtitle: 'NaOH',
      unit: 'g',
      weHave: 500,
      added: 0,
      nowHave: 500,
      used: 320,
      left: 180,
    ),
  ),
  UsageBar(
    share: .38,
    row: ReportRow(
      id: 'cuso4',
      name: 'Copper sulfate',
      subtitle: 'CuSO₄·5H₂O',
      unit: 'g',
      weHave: 250,
      added: 0,
      nowHave: 250,
      used: 95,
      left: 155,
    ),
  ),
  UsageBar(
    share: .12,
    row: ReportRow(
      id: 'beaker',
      name: 'Beaker, 250 mL',
      subtitle: 'Glassware',
      unit: 'pcs',
      weHave: 8,
      added: 0,
      nowHave: 8,
      used: 1,
      left: 7,
    ),
  ),
];

class _BarsScreen extends StatelessWidget {
  const _BarsScreen();

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Scaffold(
      backgroundColor: lab.bone,
      body: RepaintBoundary(
        key: const ValueKey<String>('shot'),
        child: Container(
          width: 390,
          height: 844,
          color: lab.bone,
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'December 2026 · Chemicals',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 17,
                  color: lab.soft,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                decoration: BoxDecoration(
                  color: lab.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: lab.hair),
                ),
                child: const UsageBars(bars: _demoBars),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
