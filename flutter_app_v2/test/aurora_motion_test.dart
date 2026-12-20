import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/aurora_motion.dart';

/// The design's curve bezier control points have to stay inside the range
/// Flutter's Cubic accepts, and the easing helpers have to keep their ends.
void main() {
  test('the quartic ease-out runs 0 to 1 and is monotonic', () {
    expect(Aurora.easeOutQuart(0), 0);
    expect(Aurora.easeOutQuart(1), 1);
    var previous = 0.0;
    for (var i = 1; i <= 20; i++) {
      final v = Aurora.easeOutQuart(i / 20);
      expect(v, greaterThanOrEqualTo(previous));
      previous = v;
    }
    expect(Aurora.easeOutQuart(.5), greaterThan(.5));
  });

  test('curves settle exactly at both ends', () {
    for (final curve in [
      Aurora.settle,
      Aurora.popIn,
      Aurora.spring,
      Aurora.navPill,
      Aurora.dial,
      Aurora.segment,
      Aurora.fly,
    ]) {
      expect(curve.transform(0), closeTo(0, 1e-9));
      expect(curve.transform(1), closeTo(1, 1e-9));
    }
  });

  test('the springs overshoot past 1 mid-flight like the design', () {
    expect(Aurora.popIn.transform(.7), greaterThan(1));
    expect(Aurora.navPill.transform(.7), greaterThan(1));
    expect(Aurora.spring.transform(.7), greaterThan(1));
  });
}
