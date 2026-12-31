import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/chalk_theme.dart';
import 'chalk_geometry.dart';

/// Drawn marks for the Chalkboard theme.
///
/// Everything here is a stroke. Nothing in this theme is allowed a `Border`, a
/// `Divider` or a rounded corner — a frame is drawn, or it does not exist.
///
/// The look comes from the **double pass** in [ChalkPainter.paint]: one fat,
/// faint stroke, then a thin brighter one half a pixel away. That is what chalk
/// does on a board — the stick contacts one edge harder than the other and
/// leaves grit beside it. A single clean line is the failure mode this whole
/// theme exists to avoid, because it reads as "thin white vector" instead of
/// "someone wrote this".
///
/// Call sites pass a `seedKey` — an item id, a label, a row index — never a
/// random number or a timestamp, so a mark is identical on every rebuild.

/// Derives a stable drawing seed from a label or id.
int seedFrom(String key) => chalkSeed(key);

/// Which mark to draw. One painter handles them all so `shouldRepaint` can be a
/// plain value comparison instead of a closure identity check.
enum ChalkKind {
  line,
  doubleUnderline,
  rect,
  ellipse,
  tally,
  hatch,
  arrow,
  squiggle,
  tick,
  cross,
}

/// Paints one hand-drawn chalk mark, twice.
class ChalkPainter extends CustomPainter {
  ChalkPainter({
    required this.kind,
    required this.seed,
    required this.color,
    required this.primaryWidth,
    required this.secondaryWidth,
    required this.passes,
    this.progress = 1,
    this.count = 0,
    this.inset = 2.5,
    this.overshoot = 1.8,
    this.wobble,
    this.toRight = true,
    this.band = 0,
    this.bandOffset = 0,
    this.secondaryOffset = const Offset(.6, .5),
  });

  final ChalkKind kind;
  final int seed;
  final Color color;
  final double primaryWidth;
  final double secondaryWidth;
  final int passes;

  /// 0..1 of the stroke written on. 1 is finished.
  final double progress;

  /// Uses for [ChalkKind.tally].
  final int count;
  final double inset;
  final double overshoot;
  final double? wobble;
  final bool toRight;
  final Offset secondaryOffset;

  /// When greater than zero, the mark is drawn inside a strip this tall,
  /// anchored at [bandOffset] of the child's height, instead of the whole box.
  /// This is how an underline follows the text rather than the row.
  final double band;

  /// 0 = top of the child, 1 = bottom.
  final double bandOffset;

  Rect _box(Size size) {
    if (band <= 0) return Offset.zero & size;
    final top = size.height * bandOffset - band / 2;
    return Rect.fromLTWH(0, top, size.width, band);
  }

  Path _path(Size size) {
    final box = _box(size);
    if (size.isEmpty) return Path();
    return switch (kind) {
      ChalkKind.line => chalkLinePath(box, seed, wobble: wobble ?? 1.4, inset: inset),
      ChalkKind.doubleUnderline => chalkDoubleUnderlinePath(box, seed, wobble: wobble ?? 1.5),
      ChalkKind.rect => chalkRectPath(
        box,
        seed,
        inset: inset,
        overshoot: overshoot,
      ),
      ChalkKind.ellipse => chalkEllipsePath(box, seed, wobble: wobble ?? 1.7),
      ChalkKind.tally => chalkTallyPath(box, count, seed),
      ChalkKind.hatch => chalkHatchPath(
        box.deflate(inset),
        seed,
        spacing: wobble ?? 5.5,
      ),
      ChalkKind.arrow => chalkArrowPath(box, seed, toRight: toRight),
      ChalkKind.squiggle => chalkSquigglePath(box, seed),
      ChalkKind.tick => _tickPath(box, seed),
      ChalkKind.cross => _crossPath(box, seed),
    };
  }

  static Path _tickPath(Rect box, int seed) {
    final random = ChalkRandom(seed);
    final path = Path();
    strokeLine(
      path,
      random,
      Offset(box.width * .14, box.height * .55),
      Offset(box.width * .40, box.height * .84),
      1.1,
    );
    strokeLine(
      path,
      random,
      Offset(box.width * .40, box.height * .84),
      Offset(box.width * .90, box.height * .14),
      1.3,
    );
    return path;
  }

  static Path _crossPath(Rect box, int seed) {
    final random = ChalkRandom(seed);
    final path = Path();
    strokeLine(
      path,
      random,
      Offset(box.width * .18, box.height * .2),
      Offset(box.width * .82, box.height * .8),
      1.6,
    );
    strokeLine(
      path,
      random,
      Offset(box.width * .8, box.height * .22),
      Offset(box.width * .2, box.height * .82),
      1.6,
    );
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    var path = _path(size);
    if (chalkIsEmpty(path)) return;
    if (progress < 1) {
      path = chalkPartial(path, progress);
      if (chalkIsEmpty(path)) return;
    }

    final primary = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color
      ..strokeWidth = primaryWidth;
    canvas.drawPath(path, primary);

    if (passes < 2) return;

    canvas.save();
    canvas.translate(secondaryOffset.dx, secondaryOffset.dy);
    final secondary = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      // Fainter and thinner: the two passes fuse into one dusty line. Two full
      // opacity lines side by side just look like a double border.
      ..color = color.withValues(alpha: .45)
      ..strokeWidth = secondaryWidth;
    canvas.drawPath(path, secondary);
    canvas.restore();
  }

  @override
  bool shouldRepaint(ChalkPainter old) =>
      old.kind != kind ||
      old.seed != seed ||
      old.color != color ||
      old.primaryWidth != primaryWidth ||
      old.secondaryWidth != secondaryWidth ||
      old.passes != passes ||
      old.progress != progress ||
      old.count != count ||
      old.toRight != toRight ||
      old.band != band ||
      old.bandOffset != bandOffset;
}

/// Draws itself on, then stays.
///
/// Use when a mark appears as a *change* — a bottle going out gets its pink box
/// written, which is the only animation in the theme that means something.
/// Screen-entry animation on every mark at once is precisely the motion that
/// gets tired by Friday, so [ChalkMark.animate] defaults to false.
class ChalkWriteIn extends StatefulWidget {
  const ChalkWriteIn({
    required this.builder,
    super.key,
    this.duration = const Duration(milliseconds: 220),
    this.animate = true,
  });

  /// Gets the current write-on progress. Returning a `CustomPaint` here is the
  /// normal use; the painter is rebuilt with a new [ChalkPainter.progress].
  final Widget Function(BuildContext context, double progress) builder;

  final Duration duration;

  /// When false (or when the platform reports reduced motion) the finished
  /// mark is built once, at progress 1, with no controller at all.
  final bool animate;

  @override
  State<ChalkWriteIn> createState() => _ChalkWriteInState();
}

class _ChalkWriteInState extends State<ChalkWriteIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _controller = AnimationController(
        vsync: this,
        duration: widget.duration,
      )..forward();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.builder(context, 1);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => widget.builder(context, controller.value),
    );
  }
}

/// One chalk mark, sized or wrapping a child, resolved against the palette.
class ChalkMark extends StatelessWidget {
  const ChalkMark({
    required this.kind,
    required this.seedKey,
    super.key,
    this.color,
    this.width,
    this.size,
    this.count = 0,
    this.inset = 2.5,
    this.overshoot = 1.8,
    this.wobble,
    this.toRight = true,
    this.animate = false,
  });

  final ChalkKind kind;
  final String seedKey;
  final Color? color;
  final double? width;
  final Size? size;
  final int count;
  final double inset;
  final double overshoot;
  final double? wobble;
  final bool toRight;
  final bool animate;

  ChalkPainter _painter(ChalkPalette palette, double progress) => ChalkPainter(
    kind: kind,
    seed: seedFrom(seedKey),
    color: color ?? palette.chalk,
    primaryWidth: width ?? palette.strokePrimary,
    secondaryWidth: palette.strokeSecondary,
    passes: palette.strokePasses,
    progress: progress,
    count: count,
    inset: inset,
    overshoot: overshoot,
    wobble: wobble,
    toRight: toRight,
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    // CustomPaint lays out to `size` constrained by the parent, so an infinite
    // dimension simply means "fill what the row/column gives me" — which is
    // what a rule or an underline wants.
    final target = size ?? const Size(double.infinity, double.infinity);
    Widget frame(double progress) => CustomPaint(
      painter: _painter(palette, progress),
      size: target,
    );
    if (!animate) return frame(1);
    return ChalkWriteIn(builder: (context, progress) => frame(progress));
  }
}

/// A rule under [child], or on its own.
class ChalkUnderline extends StatelessWidget {
  const ChalkUnderline({
    required this.seedKey,
    super.key,
    this.child,
    this.color,
    this.gap = 3,
    this.thickness = 1.8,
    this.inset = 1.5,
  });

  final String seedKey;
  final Widget? child;
  final Color? color;
  final double gap;
  final double thickness;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final line = ChalkMark(
      kind: ChalkKind.line,
      seedKey: seedKey,
      color: color ?? palette.chalkDim,
      width: thickness,
      inset: inset,
      size: const Size(double.infinity, 6),
    );
    if (child == null) return line;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[child!, SizedBox(height: gap), line],
    );
  }
}

/// Two lines under [child]. The low-stock mark.
class ChalkDoubleUnderline extends StatelessWidget {
  const ChalkDoubleUnderline({
    required this.seedKey,
    super.key,
    this.child,
    this.color,
    this.animate = false,
  });

  final String seedKey;
  final Widget? child;
  final Color? color;
  final bool animate;

  @override
  Widget build(BuildContext context) => _ChalkOver(
    seedKey: seedKey,
    kind: ChalkKind.doubleUnderline,
    color: color ?? context.chalk.yellow,
    primaryWidth: context.chalk.strokePrimary,
    secondaryWidth: context.chalk.strokeSecondary,
    passes: context.chalk.strokePasses,
    band: 9,
    bandOffset: 1,
    animate: animate,
    child: child,
  );
}

/// Strikes through [child]. An item that is gone.
class ChalkStrike extends StatelessWidget {
  const ChalkStrike({
    required this.seedKey,
    required this.child,
    super.key,
    this.color,
  });

  final String seedKey;
  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) => _ChalkOver(
    // Sits a little above the middle: a hand crossing out a word tends to run
    // uphill left to right, and dead-centre looks computer-placed.
    seedKey: seedKey,
    kind: ChalkKind.line,
    color: color ?? context.chalk.pink,
    primaryWidth: 2.1,
    secondaryWidth: 1,
    passes: context.chalk.strokePasses,
    band: 7,
    bandOffset: .46,
    wobble: 1.9,
    animate: false,
    child: child,
  );
}

/// Paints a mark over its child, in a band of the child's box.
///
/// `CustomPaint.foregroundPainter` draws after the child, which is what an
/// underline, a strike, a circle or a frame all need — the ordinary `painter`
/// argument would hide them behind it.
class _ChalkOver extends StatelessWidget {
  const _ChalkOver({
    required this.seedKey,
    required this.kind,
    required this.color,
    required this.primaryWidth,
    required this.secondaryWidth,
    required this.passes,
    required this.band,
    required this.bandOffset,
    required this.animate,
    this.child,
    this.wobble,
  });

  final String seedKey;
  final ChalkKind kind;
  final Color color;
  final double primaryWidth;
  final double secondaryWidth;
  final int passes;
  final double band;
  final double bandOffset;
  final bool animate;
  final Widget? child;
  final double? wobble;

  ChalkPainter _painter(double progress) => ChalkPainter(
    kind: kind,
    seed: seedFrom(seedKey),
    color: color,
    primaryWidth: primaryWidth,
    secondaryWidth: secondaryWidth,
    passes: passes,
    band: band,
    bandOffset: bandOffset,
    wobble: wobble,
    progress: progress,
  );

  @override
  Widget build(BuildContext context) {
    final body = child ?? const SizedBox(height: 9);
    if (!animate) {
      return CustomPaint(foregroundPainter: _painter(1), child: body);
    }
    return ChalkWriteIn(
      builder: (context, progress) =>
          CustomPaint(foregroundPainter: _painter(progress), child: body),
    );
  }
}

/// A drawn rectangle around [child]: panels, and the mark on an empty bottle.
class ChalkBox extends StatelessWidget {
  const ChalkBox({
    required this.seedKey,
    required this.child,
    super.key,
    this.color,
    this.width,
    this.padding = const EdgeInsets.all(12),
    this.overshoot = 1.8,
    this.animate = false,
  });

  final String seedKey;
  final Widget child;
  final Color? color;
  final double? width;
  final EdgeInsetsGeometry padding;
  final double overshoot;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final tone = color ?? palette.chalkDim;
    return CustomPaint(
      painter: ChalkPainter(
        kind: ChalkKind.rect,
        seed: seedFrom(seedKey),
        color: tone,
        primaryWidth: width ?? palette.strokePrimary,
        secondaryWidth: palette.strokeSecondary,
        passes: palette.strokePasses,
        overshoot: overshoot,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A drawn ellipse around [child]: circling a number that needs attention.
class ChalkCircle extends StatelessWidget {
  const ChalkCircle({
    required this.seedKey,
    required this.child,
    super.key,
    this.color,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
  });

  final String seedKey;
  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final tone = color ?? palette.yellow;
    return CustomPaint(
      painter: ChalkPainter(
        kind: ChalkKind.ellipse,
        seed: seedFrom(seedKey),
        color: tone,
        primaryWidth: palette.strokePrimary,
        secondaryWidth: palette.strokeSecondary,
        passes: palette.strokePasses,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Chalk tally marks.
class ChalkTally extends StatelessWidget {
  const ChalkTally({
    required this.count,
    required this.seedKey,
    super.key,
    this.color,
    this.height = 34,
  });

  final int count;
  final String seedKey;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    return ConstrainedBox(
      // Tallies want to fill the row they are on, but each group needs about
      // 34px or the strokes start merging into a smear.
      constraints: BoxConstraints(maxWidth: ((count / 5).ceil().clamp(1, 6)) * 34),
      child: SizedBox(
        height: height,
        child: ChalkMark(
          kind: ChalkKind.tally,
          seedKey: seedKey,
          color: color ?? palette.chalk,
          width: 2.2,
          count: count,
        ),
      ),
    );
  }
}

/// A hatched chalk bar, for the week chart. Solid fill would be ink.
class ChalkBar extends StatelessWidget {
  const ChalkBar({
    required this.seedKey,
    required this.height,
    required this.width,
    super.key,
    this.color,
  });

  final String seedKey;
  final double height;
  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final tone = color ?? palette.chalk;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ChalkMark(
            kind: ChalkKind.hatch,
            seedKey: seedKey,
            color: tone.withValues(alpha: .8),
            width: 1.3,
            inset: 1.5,
            wobble: 5.5,
          ),
          ChalkMark(
            kind: ChalkKind.rect,
            seedKey: '$seedKey/outline',
            color: tone,
            width: 1.7,
            inset: 1.5,
            overshoot: 1.2,
          ),
        ],
      ),
    );
  }
}

/// An arrow, for margin notes that point at the row they mean.
class ChalkArrow extends StatelessWidget {
  const ChalkArrow({
    required this.seedKey,
    required this.size,
    super.key,
    this.color,
    this.toRight = true,
  });

  final String seedKey;
  final Size size;
  final Color? color;
  final bool toRight;

  @override
  Widget build(BuildContext context) => ChalkMark(
    kind: ChalkKind.arrow,
    seedKey: seedKey,
    color: color ?? context.chalk.chalkDim,
    width: 1.9,
    size: size,
    toRight: toRight,
  );
}

/// "Not sure about this." A Copilot match that was a guess.
class ChalkSquiggle extends StatelessWidget {
  const ChalkSquiggle({required this.seedKey, super.key, this.color});

  final String seedKey;
  final Color? color;

  @override
  Widget build(BuildContext context) => ChalkMark(
    kind: ChalkKind.squiggle,
    seedKey: seedKey,
    color: color ?? context.chalk.yellow,
    width: 1.7,
    size: const Size(46, 7),
  );
}

/// A hand-drawn tick.
///
/// Replaces the ✓ glyph, which neither handwritten face carries — and typing a
/// check mark onto a blackboard is the wrong object anyway.
class ChalkTick extends StatelessWidget {
  const ChalkTick({required this.seedKey, super.key, this.color, this.size = 18});

  final String seedKey;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) => ChalkMark(
    kind: ChalkKind.tick,
    seedKey: seedKey,
    color: color ?? context.chalk.green,
    width: 2.2,
    size: Size(size, size),
  );
}

/// The dust tile, repeated.
///
/// One 128px PNG at low opacity is what stops a large dark surface reading as a
/// flat `Container`. It sits above the board and below the content, is never
/// animated, and disappears entirely in marker mode.
class ChalkGrain extends StatelessWidget {
  const ChalkGrain({super.key});

  // There is deliberately no BlendMode here. `BoxDecoration.backgroundBlendMode`
  // asserts unless a colour or gradient is present, and even then it composites
  // the decoration's background, never the `DecorationImage` — so the only blend
  // it could have named was one that would never have reached the dust. The tile
  // carries its own alpha, and the `Opacity` above is the strength control.
  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final opacity = palette.grainOpacity;
    if (opacity <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            image: DecorationImage(
              image: AssetImage('assets/images/chalk_grain.png'),
              repeat: ImageRepeat.repeat,
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// Wiped smudges, so the board looks used rather than rendered.
///
/// Fixed seeds and deliberately asymmetric placement: an evenly-spaced pair of
/// identical blobs reads as a gradient, and a real board keeps its scuffs in
/// the same places all term.
class ChalkSmudges extends StatelessWidget {
  const ChalkSmudges({super.key});

  static const List<Offset> _anchors = <Offset>[
    Offset(.16, .07),
    Offset(.86, .93),
    Offset(.71, .33),
    Offset(.29, .67),
    Offset(.55, .13),
  ];

  static const List<double> _scale = <double>[.62, .78, .44, .38, .3];

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    return IgnorePointer(
      child: CustomPaint(painter: _SmudgePainter(color: palette.chalk)),
    );
  }

  /// Exposed for the widget test, which checks the smudges never drift.
  static List<Offset> get anchors => _anchors;
  static List<double> get scale => _scale;
}

class _SmudgePainter extends CustomPainter {
  _SmudgePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (var i = 0; i < ChalkSmudges._anchors.length; i++) {
      final anchor = ChalkSmudges._anchors[i];
      final random = ChalkRandom(chalkSeed('smudge-$i'));
      final centre = Offset(anchor.dx * size.width, anchor.dy * size.height);
      final width = ChalkSmudges._scale[i] * size.width * .5;
      final height = width * (.26 + random.next() * .18);
      final paint = ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: .04 + random.next() * .03)
        ..strokeWidth = height * (.5 + random.next() * .4)
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, height * .4);
      // A smudge is a drag, not a stamp: one long shallow arc across the board.
      final path = Path()
        ..moveTo(centre.dx - width / 2, centre.dy + random.signed(height * .25));
      path.quadraticBezierTo(
        centre.dx + random.signed(width * .2),
        centre.dy - height * .5 + random.signed(height * .3),
        centre.dx + width / 2,
        centre.dy + random.signed(height * .25),
      );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SmudgePainter old) => old.color != color;
}
