import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../motion.dart';
import '../theme/app_theme.dart';
import 'chalk/chalk_frame.dart';
import 'chalk/chalk_marks.dart';

/// Aurora Bento surfaces: the drifting glow behind the page and the frosted
/// glass card that sits on top of it.
///
/// Performance rule for mid-range phones: **no `BackdropFilter` inside a
/// scrolling list**. The glass look is faked with layered translucent
/// gradients, a 1 px highlight border and a soft shadow — one draw call
/// instead of an offscreen `saveLayer` per card. The real blur is reserved for
/// the two places the eye rests: the floating nav pill and the hero tile.
class AuroraBackdrop extends StatefulWidget {
  const AuroraBackdrop({
    required this.child,
    this.animate = true,
    this.intensity = 1,
    super.key,
  });

  final Widget child;

  /// The aurora drift. Honoured only when animations are enabled; under
  /// reduced motion the background is painted once, still.
  final bool animate;

  /// 0–1 scale on the blob opacity. Lower for busy screens.
  final double intensity;

  @override
  State<AuroraBackdrop> createState() => _AuroraBackdropState();
}

class _AuroraBackdropState extends State<AuroraBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift = AnimationController(
    vsync: this,
    // One full orbit of the three blobs. 8 s is slow enough to read as a glow
    // and quick enough that a glance at any screen catches it moving: the
    // mock-up's 14 s alternate left half the cycle looking frozen.
    duration: const Duration(seconds: 8),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant AuroraBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final run = widget.animate && !LabMotion.reduced(context);
    if (run && !_drift.isAnimating) {
      // The painter's path is a closed loop, so it repeats without a seam —
      // the glow never pauses to turn round the way a ping-pong would.
      _drift.repeat();
    } else if (!run && _drift.isAnimating) {
      _drift.stop();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The midnight page itself. Every Scaffold in the app is transparent
        // so this one backdrop — behind the whole navigator — is what shows
        // through, including under pushed screens.
        const ColoredBox(color: Color(0xFF06070F)),
        // The glow is its own repaint layer, so a drifting blob never repaints
        // the page content on top of it.
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _drift,
            builder: (context, _) => CustomPaint(
              isComplex: true,
              willChange: true,
              painter: _AuroraPainter(
                progress: _drift.value,
                violet: lab.violet,
                cyan: lab.cyan,
                pink: lab.pink,
                intensity: widget.intensity,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  const _AuroraPainter({
    required this.progress,
    required this.violet,
    required this.cyan,
    required this.pink,
    required this.intensity,
  });

  final double progress;
  final Color violet;
  final Color cyan;
  final Color pink;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final span = math.max(size.width, size.height);
    // The three blobs from the design — violet top-left, cyan right-middle,
    // pink bottom-left — each travelling a wide orbit around its corner of
    // the page with its own phase, so there is always a blob mid-swing. The
    // CSS slid blurred 300 px circles by `translate(70px,-90px)` and pulsed
    // their scale; these are radial gradients (no blur layer) with a much
    // wider path and a breathing opacity, which is what makes the motion
    // readable at a glance instead of something you have to stare at.
    final turn = progress * math.pi * 2;

    _blob(
      canvas,
      color: violet,
      // Violet: a broad circle around the top-left third.
      alpha: .34 + .26 * _wave(turn, 0),
      center: Offset(
        size.width * (.10 + .26 * math.sin(turn)),
        size.height * (.16 + .20 * math.cos(turn)),
      ),
      radius: span * (.52 + .16 * _wave(turn, math.pi)),
    );
    _blob(
      canvas,
      color: cyan,
      // Cyan: half a turn behind, sweeping the right side up and down.
      alpha: .24 + .22 * _wave(turn, math.pi),
      center: Offset(
        size.width * (.86 - .24 * math.sin(turn)),
        size.height * (.55 + .22 * math.cos(turn + math.pi / 2)),
      ),
      radius: span * (.46 + .16 * _wave(turn, math.pi / 2)),
    );
    _blob(
      canvas,
      color: pink,
      // Pink: bottom-left, swinging the opposite way to violet.
      alpha: .20 + .20 * _wave(turn, math.pi / 2),
      center: Offset(
        size.width * (.24 + .22 * math.cos(turn + math.pi)),
        size.height * (.84 - .22 * math.sin(turn)),
      ),
      radius: span * (.42 + .14 * _wave(turn, 0)),
    );
  }

  /// 0–1 sine of the turn, shifted by [phase] in radians.
  static double _wave(double turn, double phase) =>
      .5 + .5 * math.sin(turn + phase);

  void _blob(
    Canvas canvas, {
    required Color color,
    required double alpha,
    required Offset center,
    required double radius,
  }) {
    final a = (alpha * intensity).clamp(0.0, 1.0);
    final paint = Paint()
      ..shader = ui.Gradient.radial(center, radius, [
        color.withValues(alpha: a),
        color.withValues(alpha: a * .55),
        color.withValues(alpha: 0),
      ], const [0, .5, 1]);
    // Only the blob's own disc needs blending: the gradient is fully
    // transparent past `radius`, so the rest of the screen is never touched.
    canvas.drawRect(Rect.fromCircle(center: center, radius: radius), paint);
  }

  @override
  bool shouldRepaint(_AuroraPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.violet != violet ||
      oldDelegate.cyan != cyan ||
      oldDelegate.pink != pink ||
      oldDelegate.intensity != intensity;
}

/// A group of content on the board.
///
/// This is the class the whole Aurora look ran through: eleven call sites across
/// Home, the shelf and Quick log, every one of them a translucent white gradient
/// with a 28px radius, a hairline border, a 28px drop shadow and — when [frosted]
/// was set — a real `BackdropFilter` blur. That is three of the design's seven
/// rules broken inside a single widget, which is also why fixing it here rather
/// than at the call sites is the whole point: the screens keep their layout, and
/// the surface underneath them changes once.
///
/// There are no cards on a blackboard. Content is grouped by proximity and by a
/// drawn rule; when a group genuinely needs enclosing, it gets a chalk rectangle,
/// traced twice and overshooting its corners. [tint] is the only signal that
/// survives, because colour is meaning and a tinted group is a group the app is
/// telling you something about.
///
/// [radius] and [frosted] remain in the signature so the eleven call sites did
/// not have to be rewritten to compile, and both are now ignored. They are the
/// two things a reviewer would expect to still work here, so the honesty is in
/// this comment rather than in a parameter nobody can see through.
class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 28,
    this.tint,
    this.frosted = false,
    this.onTap,
    this.semanticLabel,
    this.minHeight,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// The accent the card is washed with. Null is plain glass.
  final Color? tint;
  final bool frosted;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final tintColor = tint;
    Widget surface = tintColor == null
        ? Padding(padding: padding, child: child)
        : ChalkBox(
            // Keyed on the tint rather than on the child, so two groups washed
            // with the same accent do not draw with an identical wobble and start
            // reading as a stamped pattern.
            seedKey: 'glass:${tintColor.toARGB32()}',
            color: tintColor.withValues(alpha: .85),
            padding: padding,
            child: child,
          );

    if (minHeight != null) {
      surface = ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight!),
        child: surface,
      );
    }

    // `frosted` used to put a real BackdropFilter blur in front of this widget.
    // It is gone rather than emulated: a blurred rectangle is only legible as
    // depth-ordering when there is something behind it to blur, and the board is
    // one flat surface, so the effect cost a full-screen offstage render pass per
    // card to produce a smear. Mid-range phones were the reason the file already
    // warned against using it inside lists.
    if (onTap != null) {
      surface = Material(
        color: Colors.transparent,
        child: InkWell(
          // No radius: the chalk rectangle it would have clipped to is drawn by
          // ChalkBox and does not follow a clip path anyway.
          onTap: onTap,
          child: surface,
        ),
      );
    }

    if (semanticLabel != null) {
      surface = Semantics(
        button: onTap != null,
        label: semanticLabel,
        child: surface,
      );
    }

    return surface;
  }
}



/// The accent fill used by the weekly bars, the rings and the segmented
/// indicator.
///
/// It used to be violet→cyan, the signature of the old skin, and it is kept as a
/// shared constant rather than rewritten at each site for the same reason it was
/// introduced: changing it here removes the neon from three screens at once. The
/// tones are now chalk dust over board, so a filled bar reads as a swept patch of
/// chalk rather than as a light source.
const auroraGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  // 0xEB is 92%: chalk at the strength it has left on the board after the second
  // pass, then the dust-grey it fades to. Both are ARGB constants, because this is
  // a const and `.withValues()` would have taken the constness away.
  colors: [Color(0xEBF1EFE4), Color(0xFFB9C4BC)],
);

/// A round gradient badge with initials — the avatar in a screen header.
class AuroraAvatar extends StatelessWidget {
  const AuroraAvatar({required this.label, this.size = 46, super.key});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: auroraGradient,
        
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'ArchitectsDaughter',
          fontSize: size * .34,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF08071C),
        ),
      ),
    );
  }
}
