import 'dart:math' as math;
import 'dart:ui'
    show Offset, Path, PathMetric, PathOperation, Rect;

/// Hand-drawn geometry for the Chalkboard theme.
///
/// Every mark in the app is built here, and every mark takes a **seed**. The
/// seed comes from the thing being marked — an item id, a label, a row index —
/// so the same bottle is circled the same way every time the screen is built.
/// Wobble that changes on rebuild reads as visual noise; wobble that is stable
/// reads as something a person once drew and left there.
///
/// These are pure functions over [Path]s: no painting, no widgets, no
/// `BuildContext`. That keeps them unit-testable without a widget tree, which
/// is where the determinism guarantee actually gets enforced.

/// FNV-1a, 32-bit.
///
/// Deliberately not [String.hashCode]: that one is permitted to vary between
/// runs, which would redraw every circle differently on each launch. This one
/// is stable across runs and platforms, so a mark survives restarts.
int chalkSeed(String key) {
  var hash = 0x811c9dc5;
  for (var i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash == 0 ? 1 : hash;
}

/// A 32-bit linear congruential generator.
///
/// Not cryptographic, not even cross-host safe on the web build (Dart's `int`
/// is 64-bit on the VM and a double on dart2js, so the modulus can drift
/// there). What matters for chalk is only that a given seed yields the same
/// sequence every time on the platform the app ships to.
class ChalkRandom {
  ChalkRandom(int seed)
    : _state = (seed & 0xFFFFFFFF) == 0 ? 1 : (seed & 0xFFFFFFFF);

  int _state;

  /// Next value in `[0, 1)`.
  double next() {
    _state = (_state * 1664525 + 1013904223) & 0xFFFFFFFF;
    return _state / 4294967296;
  }

  /// Next value in `[-amount, amount)`.
  double signed(double amount) => (next() * 2 - 1) * amount;
}

/// Appends one chalk stroke from [from] to [to]: a chain of short quadratic
/// segments whose points and control points are both jittered. Two segments of
/// bowing is what makes a "straight" line look drawn by a wrist.
void strokeLine(
  Path path,
  ChalkRandom random,
  Offset from,
  Offset to,
  double wobble,
) {
  path.moveTo(from.dx + random.signed(wobble), from.dy + random.signed(wobble));
  const steps = 3;
  for (var i = 1; i <= steps; i++) {
    final t = i / steps;
    final mid = t - 0.5 / steps;
    path.quadraticBezierTo(
      from.dx + (to.dx - from.dx) * mid + random.signed(wobble * 1.5),
      from.dy + (to.dy - from.dy) * mid + random.signed(wobble * 1.5),
      from.dx + (to.dx - from.dx) * t + random.signed(wobble),
      from.dy + (to.dy - from.dy) * t + random.signed(wobble * 1.6),
    );
  }
}

/// A single drawn line across [box], vertically centred. Used for underlines,
/// rule lines, struck-through names and chart baselines.
Path chalkLinePath(Rect box, int seed, {double wobble = 1.4, double inset = 1.5}) {
  final random = ChalkRandom(seed);
  final path = Path();
  // `box.top` is not decoration. Callers position a line inside a band — an
  // underline lives in the last few pixels of a row — and centring on
  // `box.height / 2` alone drew every one of those lines above the band, into
  // the text it was supposed to sit under.
  final y = box.top + box.height / 2;
  // A line in a 3px band must not throw chalk 4px in either direction, so the
  // wobble is clamped to the band it was given.
  strokeLine(
    path,
    random,
    Offset(box.left + inset, y),
    Offset(box.right - inset, y),
    math.min(wobble, box.height * .45),
  );
  return path;
}

/// Two stacked lines, slightly different lengths — how a hand underlines
/// something it actually means. Used for the low-stock mark.
Path chalkDoubleUnderlinePath(Rect box, int seed, {double wobble = 1.5}) {
  final path = Path();
  final amplitude = math.min(wobble, box.height * .18);
  // Two lines in the lower third of the band, of unequal length and offset ends
  // — a hand goes back over the same word rather than drawing two identical
  // rules. Both are anchored to box.top so the pair stays inside the band.
  strokeLine(
    path,
    ChalkRandom(seed),
    Offset(box.left + 1.5, box.top + box.height * 0.62),
    Offset(box.right - 1.5, box.top + box.height * 0.62),
    amplitude,
  );
  strokeLine(
    path,
    ChalkRandom(seed + 7),
    Offset(box.left + box.width * 0.08, box.top + box.height * 0.9),
    Offset(box.right - box.width * 0.12, box.top + box.height * 0.9),
    amplitude,
  );
  return path;
}

/// A four-sided frame drawn as four separate strokes that each overshoot their
/// corners a little, which is exactly what happens when you draw a box with
/// chalk and lift the stick at the end of each side.
Path chalkRectPath(
  Rect box,
  int seed, {
  double inset = 2.5,
  double overshoot = 1.8,
  double wobble = 1.3,
}) {
  final random = ChalkRandom(seed);
  final path = Path();
  if (box.width <= inset * 2 || box.height <= inset * 2) return path;
  final inner = box.deflate(inset);
  final corners = <Offset>[
    inner.topLeft,
    inner.topRight,
    inner.bottomRight,
    inner.bottomLeft,
  ];
  for (var edge = 0; edge < 4; edge++) {
    final a = corners[edge];
    final b = corners[(edge + 1) % 4];
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length == 0) continue;
    final ux = dx / length;
    final uy = dy / length;
    strokeLine(
      path,
      random,
      Offset(a.dx - ux * overshoot, a.dy - uy * overshoot),
      Offset(b.dx + ux * overshoot, b.dy + uy * overshoot),
      wobble,
    );
  }
  return path;
}

/// A hand-drawn ellipse. With [overshoot] on, the stroke runs slightly past
/// where it started — a chalk circle is never quite closed.
Path chalkEllipsePath(
  Rect box,
  int seed, {
  double wobble = 1.7,
  bool overshoot = true,
}) {
  final radiusX = (box.width - 5) / 2;
  final radiusY = (box.height - 5) / 2;
  if (radiusX <= 0 || radiusY <= 0) return Path();
  final random = ChalkRandom(seed);
  final centre = Offset(box.left + box.width / 2, box.top + box.height / 2);
  const samples = 12;
  final turns = overshoot ? 1.14 : 1.0;
  final points = <Offset>[];
  for (var i = 0; i <= samples; i++) {
    final angle = (i / samples) * 2 * math.pi * turns - math.pi / 2;
    points.add(
      Offset(
        centre.dx + math.cos(angle) * radiusX + random.signed(wobble),
        centre.dy + math.sin(angle) * radiusY + random.signed(wobble),
      ),
    );
  }
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length - 1; i++) {
    final current = points[i];
    final next = points[i + 1];
    path.quadraticBezierTo(
      current.dx,
      current.dy,
      (current.dx + next.dx) / 2,
      (current.dy + next.dy) / 2,
    );
  }
  final last = points.last;
  path.lineTo(last.dx, last.dy);
  return path;
}

/// Tally marks: four uprights with a fifth stroke run across them, then the
/// next group. This is the app's "how much today" indicator, and it wraps into
/// rows so a long day still fits the box.
///
/// Groups beyond [maxGroups] are dropped: sixty uses in one day is twelve
/// groups of chalk, which is a wall of strokes rather than a reading. Callers
/// show the number alongside when the count is capped.
Path chalkTallyPath(
  Rect box,
  int count,
  int seed, {
  double groupWidth = 26,
  double groupGap = 8,
  int maxGroups = 6,
}) {
  final path = Path();
  if (count <= 0 || box.width <= 0 || box.height <= 0) return path;
  final fullGroups = count ~/ 5;
  final remainder = count % 5;
  var groups = fullGroups + (remainder > 0 ? 1 : 0);
  if (groups > maxGroups) groups = maxGroups;

  final perRow = math.max(1, (box.width / (groupWidth + groupGap)).floor());
  final rows = (groups / perRow).ceil();
  final rowHeight = box.height / rows;
  final random = ChalkRandom(seed);

  for (var g = 0; g < groups; g++) {
    final row = g ~/ perRow;
    final column = g % perRow;
    final originX = box.left + column * (groupWidth + groupGap);
    final originY = box.top + row * rowHeight;
    final strokes = (g == groups - 1 && remainder != 0) ? remainder : 4;
    final spacing = groupWidth / 4.2;
    for (var s = 0; s < strokes; s++) {
      final x = originX + s * spacing;
      strokeLine(
        path,
        random,
        Offset(x + 1.5, originY + rowHeight * 0.1),
        Offset(x, originY + rowHeight * 0.9),
        1.1,
      );
    }
    // The diagonal only crosses a completed group of five.
    if (strokes == 4 && (g < fullGroups || remainder == 0)) {
      strokeLine(
        path,
        random,
        Offset(originX - 2.5, originY + rowHeight * 0.78),
        Offset(originX + 3 * spacing + 3.5, originY + rowHeight * 0.16),
        1.4,
      );
    }
  }
  return path;
}

/// Diagonal chalk hatching clipped to a rectangle. Bars and fill levels are
/// hatched rather than solid: solid colour is ink, and chalk is never solid.
Path chalkHatchPath(Rect box, int seed, {double spacing = 5.5}) {
  final body = Path()..addRect(box);
  final strokes = Path();
  final random = ChalkRandom(seed);
  final span = box.width + box.height;
  for (double d = 0; d < span; d += spacing) {
    final from = Offset(box.left + d, box.bottom);
    final to = Offset(box.left + d - box.height, box.top);
    strokeLine(strokes, random, from, to, 0.9);
  }
  return Path.combine(PathOperation.intersect, strokes, body);
}

/// A curved arrow with a two-stroke head, used for margin notes that point at
/// the row they mean.
Path chalkArrowPath(Rect box, int seed, {bool toRight = true, double wobble = 2}) {
  final random = ChalkRandom(seed);
  final path = Path();
  final startX = toRight ? box.left : box.right;
  final endX = toRight ? box.right : box.left;
  final control = Offset(
    box.left + box.width * 0.45 + random.signed(wobble),
    box.top - box.height * 0.15 + random.signed(wobble),
  );
  path.moveTo(startX, box.bottom + random.signed(wobble));
  path.quadraticBezierTo(
    control.dx,
    control.dy,
    endX + random.signed(wobble),
    box.top + random.signed(wobble),
  );
  final direction = toRight ? -1.0 : 1.0;
  strokeLine(
    path,
    random,
    Offset(endX, box.top),
    Offset(endX + direction * 6, box.top + 5),
    wobble / 2,
  );
  strokeLine(
    path,
    random,
    Offset(endX, box.top),
    Offset(endX + direction * 7, box.top + 8),
    wobble / 2,
  );
  return path;
}

/// A short squiggle, for "not sure about this" states.
Path chalkSquigglePath(Rect box, int seed, {double amplitude = 2.2}) {
  final path = Path();
  const bumps = 5;
  final step = box.width / bumps;
  path.moveTo(box.left, box.height / 2 + (ChalkRandom(seed).signed(0.6)));
  final random = ChalkRandom(seed + 3);
  for (var i = 0; i < bumps; i++) {
    final x = box.left + step * (i + 1);
    final peak = box.height / 2 + (i.isEven ? -amplitude : amplitude);
    path.quadraticBezierTo(
      box.left + step * (i + 0.5) + random.signed(0.8),
      peak,
      x + random.signed(0.6),
      box.height / 2 + random.signed(0.6),
    );
  }
  return path;
}

/// Trims [path] to the fraction [t] of its total drawn length, so a mark can
/// appear to be written rather than faded in.
///
/// Multi-subpath marks (a box is four strokes, a tally is many) are walked
/// stroke by stroke, which is what a hand actually does — it never draws two
/// lines at once.
Path chalkPartial(Path path, double t) {
  final out = Path();
  if (t >= 1) {
    out.addPath(path, Offset.zero);
    return out;
  }
  if (t <= 0) return out;
  final metrics = path.computeMetrics().toList();
  if (metrics.isEmpty) return out;
  var total = 0.0;
  for (final metric in metrics) {
    total += metric.length;
  }
  var budget = total * t;
  for (final PathMetric metric in metrics) {
    if (budget <= 0) break;
    final take = budget < metric.length ? budget : metric.length;
    out.addPath(metric.extractPath(0, take), Offset.zero);
    budget -= take;
  }
  return out;
}

/// Total drawn length of [path], for callers that want to scale an animation
/// duration to the size of a mark instead of picking a constant.
double chalkLength(Path path) {
  var total = 0.0;
  for (final metric in path.computeMetrics()) {
    total += metric.length;
  }
  return total;
}

/// Whether a path will paint nothing.
///
/// `Path` has no `isEmpty` getter, and `getBounds().isEmpty` would be wrong
/// here: a single horizontal chalk line has a real length and a height of
/// about zero, so a bounds test would throw away every underline. Emptiness is
/// asked of the metrics instead — a path with no contours has none.
bool chalkIsEmpty(Path path) {
  for (final _ in path.computeMetrics()) {
    return false;
  }
  return true;
}
