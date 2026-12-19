import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/home_tabs.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/widgets/glass_jar.dart';
import 'package:lab_wizard_v2/core/widgets/jar_metrics.dart';
import 'package:lab_wizard_v2/core/widgets/shelf_row.dart';
import 'package:lab_wizard_v2/features/inventory/domain/item_view.dart';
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
          child: _app(dark: false, child: const _SheetDemo()),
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
      _app(dark: false, child: const _BarsScreen()),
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
          dark: false,
          child: const RepaintBoundary(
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
          dark: false,
          child: const RepaintBoundary(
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
            dark: true,
            child: const AuroraBackdrop(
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
            dark: true,
            child: const AuroraBackdrop(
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
            dark: true,
            child: const AuroraBackdrop(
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

  for (final dark in [false, true]) {
    testWidgets('porcelain ${dark ? 'dark' : 'light'}', (tester) async {
      await _setUpView(tester);
      await tester.pumpWidget(
        _app(dark: dark, child: _PaletteScreen(dark: dark)),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(const ValueKey<String>('shot')),
        matchesGoldenFile(
          dark ? 'goldens/porcelain_dark.png' : 'goldens/porcelain_light.png',
        ),
      );
    });
  }
}

/// The OFL faces the app bundles. Without them the test font draws every
/// glyph as a box, which makes a screenshot worthless.
Future<void> _loadFonts() async {
  final outfit = FontLoader('Outfit')
    ..addFont(rootBundle.load('assets/fonts/Outfit-Variable.ttf'));
  final mono = FontLoader('JetBrainsMono')
    ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Variable.ttf'));
  final caveat = FontLoader('Caveat')
    ..addFont(rootBundle.load('assets/fonts/Caveat-Variable.ttf'));
  final kalam = FontLoader('Kalam')
    ..addFont(rootBundle.load('assets/fonts/Kalam-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Kalam-Bold.ttf'));
  await Future.wait([
    outfit.load(),
    mono.load(),
    caveat.load(),
    kalam.load(),
  ]);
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

Widget _app({required bool dark, required Widget child}) {
  final base = dark ? LabTheme.dark() : LabTheme.light();
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _themeForShots(base),
    // Buttons and other widgets that inherit rather than read the theme would
    // otherwise fall back to the test font, which draws every glyph as a box.
    builder: (context, route) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'Outfit'),
      child: route ?? const SizedBox.shrink(),
    ),
    home: child,
  );
}

String _hex(Color color) {
  String part(double channel) =>
      (channel * 255).round().toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#${part(color.r)}${part(color.g)}${part(color.b)}';
}

class _PaletteScreen extends StatelessWidget {
  const _PaletteScreen({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final tokens = <(String, Color)>[
      ('bone', lab.bone),
      ('card', lab.card),
      ('ink', lab.ink),
      ('soft', lab.soft),
      ('hair', lab.hair),
      ('sage', lab.sage),
      ('clay', lab.clay),
      ('berry', lab.berry),
    ];

    return Scaffold(
      backgroundColor: lab.bone,
      body: RepaintBoundary(
        key: const ValueKey<String>('shot'),
        // The background belongs inside the boundary: everything outside it is
        // transparent, and a transparent golden is saved with black behind it.
        child: Container(
          width: 390,
          height: 844,
          color: lab.bone,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dark ? 'after dark' : 'daylight',
                  style: TextStyle(
                    fontFamily: 'Caveat',
                    fontSize: 18,
                    color: lab.soft,
                  ),
                ),
                Text(
                  'Porcelain',
                  style: TextStyle(
                    fontFamily: 'Caveat',
                    fontSize: 34,
                    height: .95,
                    letterSpacing: -.4,
                    fontWeight: FontWeight.w600,
                    color: lab.ink,
                  ),
                ),
                const SizedBox(height: 16),
                for (var row = 0; row < 2; row++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        for (final token in tokens.skip(row * 4).take(4))
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _Swatch(
                                name: token.$1,
                                color: token.$2,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  'JARS',
                  style: TextStyle(
                    fontFamily: 'Kalam',
                    fontSize: 10,
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w700,
                    color: lab.soft,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: _JarCase(
                      label: 'full',
                      metrics: jarMetrics(
                        quantity: 500,
                        initialQuantity: 500,
                        threshold: 100,
                      ),
                    )),
                    Expanded(child: _JarCase(
                      label: '90%',
                      metrics: jarMetrics(
                        quantity: 450,
                        initialQuantity: 500,
                        threshold: 100,
                      ),
                    )),
                    Expanded(child: _JarCase(
                      label: 'order',
                      metrics: jarMetrics(
                        quantity: 80,
                        initialQuantity: 500,
                        threshold: 100,
                      ),
                    )),
                    Expanded(child: _JarCase(
                      label: 'empty',
                      metrics: jarMetrics(
                        quantity: 0,
                        initialQuantity: 500,
                        threshold: 100,
                      ),
                    )),
                    Expanded(child: _JarCase(
                      label: 'no limit',
                      metrics: jarMetrics(
                        quantity: 300,
                        initialQuantity: 500,
                        threshold: 0,
                      ),
                    )),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'THE SHELF',
                  style: TextStyle(
                    fontFamily: 'Kalam',
                    fontSize: 10,
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w700,
                    color: lab.soft,
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in _rows) ...[
                  ShelfRow(item: item, onTap: () {}, onSwipe: (_) {}),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 44,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: lab.hair),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          name,
          style: TextStyle(
            fontFamily: 'Kalam',
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: lab.ink,
          ),
        ),
        Text(
          _hex(color),
          style: TextStyle(
            fontFamily: 'Kalam',
            fontSize: 9,
            color: lab.soft,
          ),
        ),
      ],
    );
  }
}

class _JarCase extends StatelessWidget {
  const _JarCase({required this.label, required this.metrics});

  final String label;
  final JarMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassJar(metrics: metrics, width: 34, height: 44),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Kalam',
            fontSize: 10,
            color: lab.soft,
          ),
        ),
      ],
    );
  }
}

const _rows = <ItemView>[
  ItemView(
    id: 'hcl',
    kind: ItemKind.chemical,
    name: 'Hydrochloric acid',
    subtitle: 'HCl',
    notes: '',
    unit: 'mL',
    quantity: 450,
    initialQuantity: 500,
    threshold: 100,
  ),
  ItemView(
    id: 'naoh',
    kind: ItemKind.chemical,
    name: 'Sodium hydroxide',
    subtitle: 'NaOH',
    notes: '',
    unit: 'g',
    quantity: 80,
    initialQuantity: 500,
    threshold: 100,
  ),
  ItemView(
    id: 'cuso4',
    kind: ItemKind.chemical,
    name: 'Copper sulfate',
    subtitle: 'CuSO₄·5H₂O',
    notes: '',
    unit: 'g',
    quantity: 0,
    initialQuantity: 250,
    threshold: 50,
  ),
  ItemView(
    id: 'beaker',
    kind: ItemKind.apparatus,
    name: 'Beaker, 250 mL',
    subtitle: 'Glassware',
    notes: '',
    unit: 'pcs',
    quantity: 3,
    initialQuantity: 5,
    threshold: 2,
  ),
];

/// One shelf's worth of data, so the sheet can be rendered without a database.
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
                  fontFamily: 'Caveat',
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
