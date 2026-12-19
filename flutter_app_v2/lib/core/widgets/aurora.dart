import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../motion.dart';
import '../theme/app_theme.dart';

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

/// A frosted glass card in the Aurora style.
///
/// [frosted] turns on the real `BackdropFilter`. Leave it off inside lists and
/// use [tint] to colour the card (the bento tiles pass their own accent).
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
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        if (tintColor != null)
          Color.alphaBlend(
            tintColor.withValues(alpha: .38),
            Colors.white.withValues(alpha: .04),
          )
        else
          Colors.white.withValues(alpha: .10),
        Colors.white.withValues(alpha: .05),
      ],
    );

    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withValues(alpha: .17)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .28),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );

    if (minHeight != null) {
      surface = ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight!),
        child: surface,
      );
    }

    if (frosted) {
      surface = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: surface,
        ),
      );
    }

    if (onTap != null) {
      surface = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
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

/// The violet→cyan accent gradient used on the nav indicator, rings and the
/// primary action.
const auroraGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFA78BFA), Color(0xFF22D3EE)],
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
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C3AED).withValues(alpha: .45),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: size * .34,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF08071C),
        ),
      ),
    );
  }
}
