import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Motion rules for the whole app, in one place so timing stays consistent and
/// "reduced motion" is honoured everywhere rather than screen by screen.
abstract final class LabMotion {
  /// Springs used for anything that settles into place.
  static const settle = SpringDescription(
    mass: 1,
    stiffness: 180,
    damping: 18,
  );

  static const quick = Duration(milliseconds: 220);
  static const standard = Duration(milliseconds: 320);
  static const listStagger = Duration(milliseconds: 40);

  /// A sheet rises a little slower than a row arrives, and leaves faster than
  /// it came — closing must never feel like waiting.
  static const sheet = Duration(milliseconds: 340);

  /// How far a page travels while it arrives on a tab change, in logical
  /// pixels. Small on purpose: the fade does the work, the slide only says
  /// which way the app moved.
  static const pageShift = 18.0;

  /// Crossing into "order" or "empty": the liquid lerps between accents rather
  /// than swapping them, so a change of state reads as something that happened
  /// *to* the jar.
  static const colourShift = Duration(milliseconds: 300);

  /// A word writing itself in, left to right.
  static const write = Duration(milliseconds: 260);

  /// The liquid surface settle. Long enough to read as liquid, short enough
  /// that logging five things in a row doesn't feel slow.
  static const wave = Duration(milliseconds: 460);

  /// How long the undo bar stays available.
  static const undoWindow = Duration(seconds: 5);

  /// True when animation should be skipped entirely — either the user turned it
  /// on in settings, or Android's own "remove animations" is set.
  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  /// Durations collapse to zero so callers can stay declarative.
  static Duration of(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;

  static Curve get enterCurve => Curves.easeOutCubic;
}

/// Fades and lifts a row on first paint, offset by [index] so a shelf arrives
/// like things being put down rather than all at once.
///
/// Skipped entirely under reduced motion, and only runs once per widget so
/// scrolling back to a row doesn't replay it.
class ShelfRowIn extends StatefulWidget {
  const ShelfRowIn({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  @override
  State<ShelfRowIn> createState() => _ShelfRowInState();
}

class _ShelfRowInState extends State<ShelfRowIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: LabMotion.standard,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: LabMotion.enterCurve,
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
      // Cap the stagger so a long shelf doesn't take forever to arrive.
      final delay = math.min(widget.index, 8) * 40;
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
      animation: _curve,
      builder: (context, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - _curve.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// Slides and fades the page that is arriving when the tab changes.
///
/// [IndexedStack] keeps every page alive so scroll position and search text
/// survive a tab change — which also means there is no outgoing page to
/// animate. The arriving page is therefore the whole transition: it lifts into
/// place from the direction of travel. Under reduced motion the controller is
/// never reset, so the page simply appears.
class LabTabArrival extends StatefulWidget {
  const LabTabArrival({required this.index, required this.child, super.key});

  /// Exposed so a test can read the arrival opacity without guessing at the
  /// widget tree.
  static const opacityKey = ValueKey<String>('lab-tab-arrival-opacity');

  /// Which tab is on screen. Any change starts an arrival.
  final int index;

  final Widget child;

  @override
  State<LabTabArrival> createState() => _LabTabArrivalState();
}

class _LabTabArrivalState extends State<LabTabArrival>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: LabMotion.standard,
    value: 1,
  );

  /// +1 when moving right through the tabs, -1 when moving back.
  int _direction = 1;

  @override
  void didUpdateWidget(covariant LabTabArrival oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    // Reduced motion leaves the controller at 1: nothing runs, nothing jumps.
    if (!LabMotion.reduced(context)) _controller.forward(from: 0);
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
        final t = LabMotion.enterCurve.transform(_controller.value);
        return Opacity(
          key: LabTabArrival.opacityKey,
          opacity: t,
          child: Transform.translate(
            offset: Offset(_direction * LabMotion.pageShift * (1 - t), 0),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Reveals its child left to right, like a pen finishing a word.
///
/// Only the paint is clipped, never the layout: a caption that changed width
/// while it appeared would nudge everything beside it. Under reduced motion
/// the child is returned untouched.
class WriteIn extends StatelessWidget {
  const WriteIn({required this.child, this.duration = LabMotion.write, super.key});

  final Widget child;

  /// Shorter for a single word, longer for a phrase.
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (LabMotion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: LabMotion.enterCurve,
      builder: (context, progress, child) => ClipRect(
        clipper: _WriteClipper(progress),
        child: child,
      ),
      child: child,
    );
  }
}

class _WriteClipper extends CustomClipper<Rect> {
  const _WriteClipper(this.progress);

  final double progress;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * progress, size.height);

  @override
  bool shouldReclip(_WriteClipper oldClipper) =>
      oldClipper.progress != progress;
}

/// Counts a number up or down instead of snapping.
///
/// Used for quantities and summary figures. Tabular figures in the theme keep
/// the text from reflowing while it runs.
class CountUp extends StatelessWidget {
  const CountUp({
    required this.value,
    required this.builder,
    this.duration = const Duration(milliseconds: 260),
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
      curve: Curves.easeOut,
      builder: (context, animated, _) => builder(context, animated),
    );
  }
}
