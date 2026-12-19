import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';

/// Motion curves lifted straight out of the Aurora Bento design.
///
/// Each one matches a `cubic-bezier(...)` in the mock-up, so a tile arriving,
/// a nav pill sliding or a card flying keeps the exact feel it was designed
/// with — including the overshoot on the springs (control-point Y above 1).
abstract final class Aurora {
  /// `cubic-bezier(.2,.9,.2,1)` — panels, tiles and sheets settling.
  static const settle = Cubic(.2, .9, .2, 1);

  /// `cubic-bezier(.2,1.3,.4,1)` — a bento tile popping in.
  static const popIn = Cubic(.2, 1.3, .4, 1);

  /// `cubic-bezier(.3,1.6,.5,1)` — buttons, stamps, the toast.
  static const spring = Cubic(.3, 1.6, .5, 1);

  /// `cubic-bezier(.34,1.5,.5,1)` — the floating nav pill sliding across.
  static const navPill = Cubic(.34, 1.5, .5, 1);

  /// `cubic-bezier(.3,1.3,.4,1)` — the dial knob and the tank preview.
  static const dial = Cubic(.3, 1.3, .4, 1);

  /// `cubic-bezier(.34,1.6,.5,1)` — the consume/restock segmented toggle.
  static const segment = Cubic(.34, 1.6, .5, 1);

  /// `cubic-bezier(.5,0,.8,.4)` — a card leaving the deck.
  static const fly = Cubic(.5, 0, .8, .4);

  /// Tab panel slide: 44 px, 700 ms, `cubic-bezier(.2,.9,.2,1)`.
  static const panelShift = 44.0;
  static const panelDuration = Duration(milliseconds: 700);
  static const fadeDuration = Duration(milliseconds: 450);

  /// Nav pill slide: 700 ms.
  static const navDuration = Duration(milliseconds: 700);

  /// A bento tile's arrival: 800 ms, 80 ms apart.
  static const tileDuration = Duration(milliseconds: 800);
  static const tileStagger = Duration(milliseconds: 80);

  /// `tileIn` start offset.
  static const tileStartScale = .70;
  static const tileStartLift = 30.0;

  /// `rise` start offset.
  static const riseLift = 26.0;
  static const riseStartScale = .96;

  /// Count-up easing: `1 - (1-p)^4`.
  static double easeOutQuart(double p) => 1 - math.pow(1 - p, 4).toDouble();
}

/// Counts a number up with the design's quartic ease-out.
///
/// Falls back to the plain value under reduced motion. Tabular figures in the
/// theme keep the digits from reflowing while it runs.
class AuroraCount extends StatelessWidget {
  const AuroraCount({
    required this.value,
    required this.builder,
    this.duration = const Duration(milliseconds: 800),
    super.key,
  });

  final double value;
  final Widget Function(BuildContext context, double value) builder;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (LabMotion.reduced(context)) return builder(context, value);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: duration,
      curve: const _QuartCurve(),
      builder: (context, animated, _) => builder(context, animated),
    );
  }
}

class _QuartCurve extends Curve {
  const _QuartCurve();

  @override
  double transformInternal(double t) => Aurora.easeOutQuart(t);
}

/// A tile that pops into place — `tileIn`: scale .7 → 1, lift 30 → 0, 800 ms,
/// staggered 80 ms by [index], with the design's overshoot curve.
///
/// Only runs its first time on screen (so scrolling does not replay it) and
/// collapses to the plain child under reduced motion.
class TileIn extends StatefulWidget {
  const TileIn({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  @override
  State<TileIn> createState() => _TileInState();
}

class _TileInState extends State<TileIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Aurora.tileDuration,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (LabMotion.reduced(context)) {
        _controller.value = 1;
        return;
      }
      final delay = math.min(widget.index, 8) * 80;
      Future<void>.delayed(Duration(milliseconds: delay), () {
        if (mounted) _controller.forward();
      });
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Aurora.popIn.transform(_controller.value.clamp(0.0, 1.0));
        final clamped = _controller.isCompleted ? 1.0 : t;
        final scale = Aurora.tileStartScale +
            (1 - Aurora.tileStartScale) * clamped;
        final lift = Aurora.tileStartLift * (1 - clamped);
        return Opacity(
          opacity: _controller.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, lift),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// A `rise` entrance: fade in while lifting 26 px and scaling .96 → 1 over
/// 800 ms with the settle curve, staggered by [index].
class RiseIn extends StatefulWidget {
  const RiseIn({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  @override
  State<RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<RiseIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (LabMotion.reduced(context)) {
        _controller.value = 1;
        return;
      }
      final delay = math.min(widget.index, 8) * 80 + 50;
      Future<void>.delayed(Duration(milliseconds: delay), () {
        if (mounted) _controller.forward();
      });
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Aurora.settle.transform(_controller.value);
        return Opacity(
          opacity: _controller.value,
          child: Transform.translate(
            offset: Offset(0, Aurora.riseLift * (1 - t)),
            child: Transform.scale(
              scale: Aurora.riseStartScale +
                  (1 - Aurora.riseStartScale) * t,
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
