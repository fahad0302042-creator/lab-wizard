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

  /// The slow 14 s drift from the design. Honoured only when animations are
  /// enabled; under reduced motion the background is painted once, still.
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
    // The mock-up drifts over 14 s; 9 s keeps the same slow feel while being
    // clearly alive when you glance at the screen.
    duration: const Duration(seconds: 9),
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
      _drift.repeat(reverse: true);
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
    final t = Curves.easeInOut.transform(progress);
    final span = math.max(size.width, size.height);
    // The three blobs from the design: violet top-left, cyan right-middle,
    // pink bottom-left. The CSS blurred 300 px circles with
    // `translate(70px,-90px) scale(1.3)`; a radial gradient fading to
    // transparent is the cheap equivalent — no blur layer at all — and the
    // drift is made deliberately readable so the page feels alive.
    _blob(
      canvas,
      size,
      color: violet.withValues(alpha: .46 * intensity),
      center: Offset(
        size.width * (-.10 + .18 * t),
        size.height * (.14 - .12 * t),
      ),
      radius: span * (.58 + .20 * t),
    );
    _blob(
      canvas,
      size,
      color: cyan.withValues(alpha: .32 * intensity),
      center: Offset(
        size.width * (1.06 - .18 * t),
        size.height * (.58 + .12 * t),
      ),
      radius: span * (.52 + .16 * (1 - t)),
    );
    _blob(
      canvas,
      size,
      color: pink.withValues(alpha: .24 * intensity),
      center: Offset(
        size.width * (.12 + .14 * t),
        size.height * (.96 - .10 * t),
      ),
      radius: span * (.44 + .16 * t),
    );
  }

  void _blob(
    Canvas canvas,
    Size size, {
    required Color color,
    required Offset center,
    required double radius,
  }) {
    final paint = Paint()
      ..shader = ui.Gradient.radial(center, radius, [
        color,
        color.withValues(alpha: color.a * .55),
        color.withValues(alpha: 0),
      ], const [0, .5, 1]);
    canvas.drawRect(Offset.zero & size, paint);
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
