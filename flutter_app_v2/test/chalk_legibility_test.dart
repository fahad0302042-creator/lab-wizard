import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_frame.dart';
import 'package:lab_wizard_v2/features/dashboard/presentation/aurora_home_screen.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/quicklog/presentation/aurora_quick_log_screen.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_screen.dart';

/// Every word on a chalkboard has to be visible on the chalkboard.
///
/// This exists because a screen can pass every assertion in the suite and still
/// show nothing. The unit tests find `Sodium hydroxide` in the tree; the tree is
/// not the pixels. A `GlassCard` that stopped painting its surface, a text colour
/// that resolves to the board's own colour, a row collapsed to zero height by a
/// mark widget that never measured its child — all of those leave the widget tree
/// intact and the screen blank, and the only reason I did not notice is that
/// nothing asked.
///
/// So this asks, the only way that counts: rasterize the screen the way the app
/// composites it, then look inside the box each piece of text was laid out into
/// and require ink. Not colour equality — the composited result. That survives a
/// transparent layer, an `Opacity` nobody thought about, a blend mode, a colour
/// that is technically different from the board but 2 luma away from it, and a
/// widget that is laid out off the edge.
///
/// The measure is the *range* of brightness inside the text's own rect. Chalk on
/// board swings 150 or more. Text painted in the colour of the board, or not
/// painted at all, leaves the gradient's smooth ~2 there. Nothing else about a
/// real glyph looks like that, which is why this does not need to know anything
/// about fonts.
class _ThreeChemicals extends InventoryController {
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
        quantity: 18,
        initialQuantity: 500,
        lowStockThreshold: 100,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
      Chemical(
        id: 'ethanol',
        name: 'Ethanol 95%',
        formula: 'C2H5OH',
        unit: 'mL',
        quantity: 0,
        initialQuantity: 500,
        lowStockThreshold: 200,
        notes: '',
        qrCode: '',
        createdAt: DateTime(2026),
      ),
    ],
    apparatus: const [],
    logs: const [],
  );
}

/// The app's real stack: chalk theme, one board behind the navigator, the screen
/// inside a Scaffold. Anything less tests a configuration the user cannot run.
Widget _board(Widget screen) => RepaintBoundary(
  key: const ValueKey<String>('board'),
  child: ProviderScope(
    overrides: [inventoryProvider.overrideWith(_ThreeChemicals.new)],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ChalkTheme.dark(),
      builder: (context, child) => ChalkBackdrop(child: child ?? const SizedBox.shrink()),
      home: Scaffold(body: screen),
    ),
  ),
);

class _Unpainted {
  _Unpainted(this.text, this.detail);
  final String text;
  final String detail;
  @override
  String toString() => '"$text" $detail';
}

/// Rasterizes the whole screen and reports every visible piece of text that has
/// no ink in its own box.
Future<List<_Unpainted>> _unpainted(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey<String>('board')),
  );
  final image = await boundary.toImage(pixelRatio: 1.0);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final width = image.width;
  final height = image.height;
  image.dispose();
  if (data == null) return <_Unpainted>[
    _Unpainted('<the screen>', 'could not be rasterized at all'),
  ];
  final pixels = data.buffer.asUint8List();

  double luma(int x, int y) {
    final i = (y * width + x) * 4;
    return 0.2126 * pixels[i] + 0.7152 * pixels[i + 1] + 0.0722 * pixels[i + 2];
  }

  final found = find.byType(RichText);
  final offenders = <_Unpainted>[];

  for (var n = 0; n < found.evaluate().length; n++) {
    final handle = found.at(n);
    final paragraph = tester.renderObject<RenderParagraph>(handle);
    final text = paragraph.text.toPlainText().trim();
    if (text.isEmpty) continue;

    final box = tester.getRect(handle);
    final left = box.left.round().clamp(0, width - 1);
    final top = box.top.round().clamp(0, height - 1);
    final right = box.right.round().clamp(0, width - 1);
    final bottom = box.bottom.round().clamp(0, height - 1);

    // A word pushed entirely off the board is a different problem (and normal for
    // a scrolled list), but one that was laid out with no room at all is this one.
    if (right - left < 2 || bottom - top < 2) {
      if (!box.isEmpty) {
        offenders.add(_Unpainted(text, 'is off the board at ${box}'));
      } else {
        offenders.add(_Unpainted(text, 'was laid out ${box}'));
      }
      continue;
    }

    var min = 999.0, max = -1.0;
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        final v = luma(x, y);
        if (v < min) min = v;
        if (v > max) max = v;
      }
    }
    if (max - min < 30) {
      offenders.add(
        _Unpainted(
          text,
          'has no ink in its own ${right - left}x${bottom - top} box '
          '(brightness spans only ${(max - min).toStringAsFixed(1)} of 255)',
        ),
      );
    }
  }
  return offenders;
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_board(screen));
  // The tiles animate in; settle before judging the pixels.
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

void _expectAllInk(String screen, List<_Unpainted> offenders) {
  expect(
    offenders,
    isEmpty,
    reason: '$screen paints words nobody can see:\n  ${offenders.join('\n  ')}',
  );
}

void main() {
  testWidgets('the board is legible on today', (tester) async {
    await _open(tester, AuroraHomeScreen(onOpenTab: (_) {}));
    final offenders = await _unpainted(tester);
    expect(find.byType(RichText), findsWidgets);
    _expectAllInk('today', offenders);
  });

  testWidgets('the board is legible on the shelf', (tester) async {
    await _open(tester, const AuroraStockScreen());
    final offenders = await _unpainted(tester);
    // Three chemicals: the names must be there, and a shelf that renders none of
    // them is the blank render this test was written to catch.
    expect(find.textContaining('Hydrochloric acid'), findsOneWidget);
    expect(find.textContaining('Sodium hydroxide'), findsOneWidget);
    expect(find.textContaining('Ethanol'), findsOneWidget);
    _expectAllInk('shelf', offenders);
  });

  testWidgets('the board is legible on quick log', (tester) async {
    await _open(tester, AuroraQuickLogScreen(onOpenTab: (_) {}));
    final offenders = await _unpainted(tester);
    _expectAllInk('quick log', offenders);
  });
}
