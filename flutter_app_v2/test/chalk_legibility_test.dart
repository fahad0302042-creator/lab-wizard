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
import 'package:lab_wizard_v2/features/history/presentation/history_screen.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_row.dart';
import 'package:lab_wizard_v2/features/shelf/presentation/aurora_shelf_screen.dart';

import 'font_fixture.dart';

/// Every word on a chalkboard has to be visible on the chalkboard.
///
/// This exists because a screen can pass every assertion in the suite and still
/// show nothing. The unit tests find `Sodium hydroxide` in the tree; the tree is
/// not the pixels. A `GlassCard` that stopped painting its surface, a text colour
/// that resolves to the board's own colour, a row collapsed to zero height by a
/// mark widget that never measured its child — all of those leave the widget tree
/// intact and the screen blank, and nothing in CI could tell me.
///
/// So this asks the only question that counts: rasterize the screen the way the app
/// composites it, then look inside the box each piece of text was laid out into and
/// require ink. Not colour equality — the composited result. That survives a
/// transparent layer, an `Opacity` nobody thought about, a blend mode, a colour that
/// is technically different from the board but two points away from it, and a widget
/// laid out beyond the edge.
///
/// The measure is the *range* of brightness inside the text's own rect. Chalk on
/// board spans 150 or more of the 255. A word painted in the colour of the board, or
/// not painted at all, leaves behind the gradient's smooth handful. Nothing else
/// about a real glyph behaves like that, which is why this needs to know nothing
/// about fonts, and why it cannot be satisfied by a widget that merely exists.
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
/// inside a Scaffold. Anything less tests a configuration nobody can run.
Widget _board(Widget screen) => RepaintBoundary(
  key: const ValueKey<String>('board'),
  child: ProviderScope(
    overrides: [inventoryProvider.overrideWith(_ThreeChemicals.new)],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ChalkTheme.dark(),
      builder: (context, child) =>
          ChalkBackdrop(child: child ?? const SizedBox.shrink()),
      home: Scaffold(body: screen),
    ),
  ),
);

class _Shot {
  _Shot(this.pixels, this.width, this.height);
  final Uint8List pixels;
  final int width;
  final int height;

  double luma(int x, int y) {
    final i = (y * width + x) * 4;
    return 0.2126 * pixels[i] + 0.7152 * pixels[i + 1] + 0.0722 * pixels[i + 2];
  }

  /// (range, brightest, average) brightness inside [box].
  ///
  /// The range alone cannot tell "the word was never painted" apart from "the word
  /// is white on white" — both span nearly nothing. The average can: a board sits
  /// low, a panel sits high, and an erased glyph sits exactly where its background
  /// is.
  (double range, double brightest, double average) spread(Rect box) {
    final left = box.left.round().clamp(0, width - 1);
    final top = box.top.round().clamp(0, height - 1);
    final right = box.right.round().clamp(0, width - 1);
    final bottom = box.bottom.round().clamp(0, height - 1);
    var min = 999.0, max = -1.0, total = 0.0;
    var n = 0;
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        final v = luma(x, y);
        if (v < min) min = v;
        if (v > max) max = v;
        total += v;
        n++;
      }
    }
    return (max - min, max, n == 0 ? 0 : total / n);
  }
}

/// `RenderRepaintBoundary.toImage` completes when the engine rasterizes, and the
/// test binding's fake async never delivers that frame — the call hangs forever.
/// `runAsync` opts out of fake async, which is how the golden matcher does it too.
/// The timeout is not decoration: without it a mistake in this file stalls the
/// whole pipeline instead of failing one test, which is what it just did for the
/// better part of twenty minutes.
Future<_Shot> _shoot(WidgetTester tester) async {
  final shot = await tester.runAsync(
    () async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey<String>('board')),
      );
      final image = await boundary
          .toImage(pixelRatio: 1.0)
          .timeout(const Duration(seconds: 30));
      try {
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (data == null) return null;
        return _Shot(data.buffer.asUint8List(), image.width, image.height);
      } finally {
        image.dispose();
      }
    },
  );
  if (shot == null) {
    fail('the screen could not be rasterized — no pixels came back');
  }
  return shot;
}

Future<void> _open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_board(screen));
  // The tiles animate in; let them arrive before judging the pixels.
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

/// What the widget tree says about a piece of text that produced no pixels:
/// the colour it asked for, and the opacity of everything it is nested in. The
/// colour alone is not the answer — a `Colors.white` figure with no ink means
/// something between it and the board is swallowing it — so the whole chain goes
/// into the message and the failure reads as a diagnosis instead of a mystery.
String _explain(WidgetTester tester, Finder handle) {
  final element = tester.element(handle);
  final style = handle.evaluate().first.widget is RichText
      ? (handle.evaluate().first.widget as RichText).text.style
      : null;
  final asked = style?.color ?? DefaultTextStyle.of(element).style.color;
  final paint = <String>[
    'colour ${asked == null ? "inherited" : "#${asked.toARGB32().toRadixString(16).padLeft(8, "0")}"}',
    'alpha ${asked == null ? "?" : asked.a.toStringAsFixed(2)}',
  ];
  final chain = <String>[];
  element.visitAncestorElements((a) {
    final name = a.widget.runtimeType.toString();
    if (const {'Semantics', 'RepaintBoundary', 'Padding', 'KeyedSubtree', 'IgnorePointer', '_InheritedSemantics', 'StandardAssetBundle', 'RawKeyboardListener', 'Focus', 'FocusScope', 'PrimaryScrollController', 'NotificationListener', 'LayoutBuilder', 'Builder', 'RawTooltip'}.contains(name)) return true;
    chain.add(name);
    return chain.length < 9;
  });
  paint.add('under ${chain.join(' < ')}');
  for (final ancestor in find.ancestor(of: handle, matching: find.byType(Opacity)).evaluate()) {
    paint.add('opacity ${(ancestor.widget as Opacity).opacity.toStringAsFixed(2)}');
  }
  for (final ancestor in find.ancestor(of: handle, matching: find.byType(Transform)).evaluate()) {
    final matrix = (ancestor.widget as Transform).transform;
    paint.add('offset ${matrix.getTranslation().x.round()},${matrix.getTranslation().y.round()}');
  }
  return paint.join(', ');
}

/// Reports every piece of text on screen that has no ink in its own box.
Future<void> _expectAllInk(WidgetTester tester, String screen) async {
  final found = find.byType(RichText);
  final count = found.evaluate().length;
  if (count == 0) {
    fail('$screen rendered no text at all');
  }

  // Layout first, while the tree is still ours to walk.
  final pending = <(String, Rect, String)>[];
  final offenders = <String>[];
  for (var n = 0; n < count; n++) {
    final handle = found.at(n);
    final text = tester
        .renderObject<RenderParagraph>(handle)
        .text
        .toPlainText()
        .trim();
    if (text.isEmpty) continue;
    final box = tester.getRect(handle);
    if (box.isEmpty || box.width < 2 || box.height < 2) {
      offenders.add('"$text" was laid out at $box — no room for a glyph');
      continue;
    }
    if (box.bottom < 0 || box.top > 844 || box.right < 0 || box.left > 390) {
      // Off the board entirely. Normal for a scrolled list, not a legibility bug.
      continue;
    }
    pending.add((text, box, _explain(tester, handle)));
  }

  final shot = await _shoot(tester);
  for (final (text, box, why) in pending) {
    final (range, brightest, average) = shot.spread(box);
    if (range < 30) {
      offenders.add(
        '"$text" has no ink in its own '
        '${box.width.round()}x${box.height.round()} box at '
        '(${box.left.round()},${box.top.round()}) — '
        'brightness spans ${range.toStringAsFixed(1)} of 255, brightest '
        '${brightest.round()}, average ${average.round()} — '
        '${average > 200 ? "the surface behind it is brighter than the word" : "nothing was painted here"}; $why',
      );
    }
  }
  expect(
    offenders,
    isEmpty,
    reason:
        '$screen paints ${offenders.length} word(s) nobody can see:\n'
        '  ${offenders.join('\n  ')}',
  );
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('the board is legible on today', (tester) async {
    await _open(tester, AuroraHomeScreen(onOpenTab: (_) {}));
    await _expectAllInk(tester, 'today');
  });

  testWidgets('the board is legible on the shelf', (tester) async {
    await _open(tester, const AuroraStockScreen());
    // Three chemicals: all three names have to be on the board, and a shelf that
    // shows none of them is the blank render this file was written to catch.
    // TEMPORARY, one line so it survives the CI log cap: which branch did the
    // shelf render, and how much text came with it?
    final diag = <String>[
      'rows=${find.byType(AuroraShelfRow).evaluate().length}',
      'fields=${find.byType(TextField).evaluate().length}',
      'texts=${find.byType(Text).evaluate().length}',
      'first=${find.byType(Text).evaluate().isNotEmpty ? tester.widget<Text>(find.byType(Text).first).data : '-'}',
    ];
    fail('shelf board | ${diag.join(' | ')}');
    expect(find.textContaining('Hydrochloric acid'), findsOneWidget);
    expect(find.textContaining('Sodium hydroxide'), findsOneWidget);
    expect(find.textContaining('Ethanol'), findsOneWidget);
    await _expectAllInk(tester, 'shelf');
  });

  testWidgets('the board is legible on the log', (tester) async {
    await _open(tester, const HistoryScreen());
    await _expectAllInk(tester, 'log');
  });
}
