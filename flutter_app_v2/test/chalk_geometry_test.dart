import 'dart:ui' show Path, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_geometry.dart';

/// The Chalkboard design rests on one promise: a mark is drawn once and then it
/// stays. These tests enforce that promise at the geometry layer, where it can
/// actually be checked, rather than hoping a widget test notices a jittering
/// circle.
void main() {
  group('seeds are stable', () {
    test('the same key always yields the same seed', () {
      expect(chalkSeed('bottle-17'), chalkSeed('bottle-17'));
      expect(chalkSeed(''), greaterThan(0));
    });

    test('different keys yield different seeds', () {
      final seeds = <String>{
        for (final key in <String>['hcl', 'naoh', 'ethanol', 'mg-ribbon'])
          chalkSeed(key).toString(),
      };
      expect(seeds.length, 4);
    });

    test('a seed is never zero, so ChalkRandom never degenerates', () {
      for (final key in <String>['a', 'ab', '', ' ', 'x' * 40, '₂', 'µg']) {
        expect(chalkSeed(key), isNot(0));
      }
    });
  });

  group('ChalkRandom', () {
    test('yields the identical sequence for the same seed', () {
      final a = ChalkRandom(4242);
      final b = ChalkRandom(4242);
      for (var i = 0; i < 50; i++) {
        expect(a.next(), b.next());
      }
    });

    test('stays inside its declared range', () {
      final random = ChalkRandom(7);
      for (var i = 0; i < 500; i++) {
        final value = random.next();
        expect(value, inInclusiveRange(0.0, 1.0));
      }
      final signed = ChalkRandom(9);
      for (var i = 0; i < 200; i++) {
        expect(signed.signed(2), inInclusiveRange(-2.0, 2.0));
      }
    });

    test('a zero seed is repaired instead of sticking at zero', () {
      final random = ChalkRandom(0);
      expect(random.next(), isNot(0));
    });
  });

  group('lines', () {
    test('a line with the same seed and box is the same line', () {
      final box = Rect.fromLTWH(0, 0, 200, 6);
      expect(
        chalkLength(chalkLinePath(box, 1234)),
        chalkLength(chalkLinePath(box, 1234)),
      );
    });

    test('a different seed draws a different line', () {
      final box = Rect.fromLTWH(0, 0, 200, 6);
      final a = chalkLength(chalkLinePath(box, 1234));
      final b = chalkLength(chalkLinePath(box, 987654));
      expect(a, isNot(closeTo(b, 0.001)));
    });

    test('never wanders outside its box by more than the wobble', () {
      final box = Rect.fromLTWH(10, 20, 180, 8);
      final path = chalkLinePath(box, 5150, wobble: 2.5);
      final bounds = path.getBounds();
      expect(bounds.left, greaterThanOrEqualTo(box.left - 4));
      expect(bounds.right, lessThanOrEqualTo(box.right + 4));
      expect(bounds.top, greaterThanOrEqualTo(box.top - 6));
      expect(bounds.bottom, lessThanOrEqualTo(box.bottom + 6));
    });
  });

  group('boxes and ellipses', () {
    test('a box overshoots its corners, which is what makes it drawn', () {
      final box = Rect.fromLTWH(0, 0, 120, 60);
      final bounds = chalkRectPath(box, 33, inset: 2.5, overshoot: 1.8).getBounds();
      // Overshoot means it extends slightly past the inset corners.
      expect(bounds.width, greaterThan(box.width - 8));
      expect(bounds.height, greaterThan(box.height - 8));
    });

    test('a degenerate box draws nothing instead of throwing', () {
      expect(chalkIsEmpty(chalkRectPath(Rect.fromLTWH(0, 0, 2, 2), 5)), isTrue);
      expect(chalkIsEmpty(chalkEllipsePath(Rect.fromLTWH(0, 0, 1, 1), 5)), isTrue);
    });

    test('an ellipse is deterministic and finite', () {
      final box = Rect.fromLTWH(0, 0, 90, 40);
      final a = chalkEllipsePath(box, 777);
      final b = chalkEllipsePath(box, 777);
      expect(a.getBounds(), b.getBounds());
      expect(a.getBounds().width.isFinite, isTrue);
    });
  });

  group('tallies', () {
    test('zero uses draw nothing', () {
      expect(
        chalkIsEmpty(chalkTallyPath(Rect.fromLTWH(0, 0, 120, 30), 0, 5)),
        isTrue,
      );
    });

    test('more uses always draw more chalk, up to the cap', () {
      final box = Rect.fromLTWH(0, 0, 200, 34);
      final one = chalkLength(chalkTallyPath(box, 1, 5));
      final four = chalkLength(chalkTallyPath(box, 4, 5));
      final five = chalkLength(chalkTallyPath(box, 5, 5));
      expect(four, greaterThan(one));
      // The fifth is a diagonal across the group, so it adds length too.
      expect(five, greaterThan(four));
    });

    test('a capped tally stops growing instead of filling the board', () {
      final box = Rect.fromLTWH(0, 0, 200, 34);
      final capped = chalkLength(
        chalkTallyPath(box, 40, 5, maxGroups: 3),
      );
      final more = chalkLength(chalkTallyPath(box, 400, 5, maxGroups: 3));
      expect(capped, more);
    });

    test('an empty box draws nothing rather than producing NaN', () {
      expect(chalkIsEmpty(chalkTallyPath(Rect.zero, 9, 5)), isTrue);
    });
  });

  group('write-on animation', () {
    test('progress 1 is the whole mark, progress 0 is nothing', () {
      final path = chalkRectPath(Rect.fromLTWH(0, 0, 100, 50), 12);
      expect(chalkIsEmpty(chalkPartial(path, 0)), isTrue);
      expect(
        chalkLength(chalkPartial(path, 1)),
        closeTo(chalkLength(path), 0.5),
      );
    });

    test('the drawn length grows monotonically with progress', () {
      final path = chalkEllipsePath(Rect.fromLTWH(0, 0, 80, 40), 21);
      final total = chalkLength(path);
      var previous = -1.0;
      for (var step = 0; step <= 10; step++) {
        final grown = chalkLength(chalkPartial(path, step / 10));
        expect(grown, greaterThanOrEqualTo(previous - 0.001));
        previous = grown;
      }
      expect(previous, closeTo(total, 1.0));
    });

    test('a partial path is finite, never NaN', () {
      final path = chalkTallyPath(Rect.fromLTWH(0, 0, 140, 30), 13, 88);
      for (final t in <double>[0, .1, .37, .99, 1]) {
        final bounds = chalkPartial(path, t).getBounds();
        expect(bounds.left.isNaN, isFalse);
        expect(bounds.top.isNaN, isFalse);
      }
    });
  });

  group('hatching and arrows', () {
    test('hatching is clipped to its box', () {
      final box = Rect.fromLTWH(0, 0, 40, 60);
      final bounds = chalkHatchPath(box, 5).getBounds();
      expect(bounds.left, greaterThanOrEqualTo(-1));
      expect(bounds.top, greaterThanOrEqualTo(-1));
      expect(bounds.right, lessThanOrEqualTo(box.width + 1));
      expect(bounds.bottom, lessThanOrEqualTo(box.height + 1));
    });

    test('a zero-area hatch is empty, not a crash', () {
      expect(chalkIsEmpty(chalkHatchPath(Rect.zero, 5)), isTrue);
    });

    test('an arrow flips with its direction', () {
      final box = Rect.fromLTWH(0, 0, 60, 40);
      final right = chalkArrowPath(box, 3, toRight: true).getBounds();
      final left = chalkArrowPath(box, 3, toRight: false).getBounds();
      expect(right.right, greaterThan(left.right));
    });
  });

  group('no mark is ever degenerate', () {
    test('tiny and huge boxes both produce finite geometry', () {
      for (final side in <double>[0.5, 1, 6, 400, 4000]) {
        final box = Rect.fromLTWH(0, 0, side, side);
        for (final path in <Path>[
          chalkLinePath(box, 4),
          chalkRectPath(box, 4),
          chalkEllipsePath(box, 4),
          chalkTallyPath(box, 7, 4),
          chalkSquigglePath(box, 4),
          chalkArrowPath(box, 4),
        ]) {
          final bounds = path.getBounds();
          expect(bounds.left.isInfinite, isFalse, reason: 'box $side');
          expect(bounds.top.isNaN, isFalse, reason: 'box $side');
        }
      }
    });

    test('offsets stay finite at the extremes', () {
      final huge = chalkRectPath(Rect.fromLTWH(0, 0, 10000, 10000), 12345);
      expect(huge.getBounds().width.isFinite, isTrue);
    });
  });
}
