import 'package:flutter/material.dart';

import '../../theme/chalk_theme.dart';
import 'chalk_marks.dart';

/// The board itself: surface, scuffs, dust, wooden frame and chalk tray.
///
/// Only one of these is ever on screen. It sits in `MaterialApp.builder` behind
/// the navigator, exactly where the Aurora backdrop sat, so every pushed route
/// keeps writing on the same board instead of standing up a new one.

/// The board surface, painted once behind everything.
class ChalkBackdrop extends StatelessWidget {
  const ChalkBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[palette.board, palette.boardDeep],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Order matters: scuffs sit on the board, dust sits on the scuffs,
          // content sits on top of both.
          const ChalkSmudges(),
          const ChalkGrain(),
          child,
        ],
      ),
    );
  }
}

/// A heading written in Caveat, with a line drawn under it.
///
/// [caption] is the pencil note that goes beside it — the app's voice lives in
/// those, and they are the only place a whole sentence is handwritten.
class ChalkTitle extends StatelessWidget {
  const ChalkTitle({
    required this.text,
    super.key,
    this.caption,
    this.size,
    this.color,
    this.underlined = true,
  });

  final String text;
  final String? caption;
  final double? size;
  final Color? color;
  final bool underlined;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final heading = Text(
      text,
      style: ChalkType.hand(
        palette,
        size: size ?? ChalkType.display,
        color: color,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (underlined)
          ChalkUnderline(seedKey: 'title:$text', color: palette.chalkDim, child: heading)
        else
          heading,
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: ChalkNote(caption!, color: palette.chalkDim),
          ),
      ],
    );
  }
}

/// A pencil-note line. Deliberately not used for anything you must act on —
/// handwriting at 17px is for tone, not for instructions.
class ChalkNote extends StatelessWidget {
  const ChalkNote(this.text, {super.key, this.color, this.size, this.rotate});

  final String text;
  final Color? color;
  final double? size;

  /// Degrees. A small tilt is what makes a note look written in place rather
  /// than laid out by a text engine.
  final double? rotate;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final note = Text(
      text,
      style: ChalkType.hand(
        palette,
        size: size ?? 18,
        color: color ?? palette.chalkDim,
        height: 1.1,
      ),
    );
    if (rotate == null) return note;
    return Transform.rotate(angle: rotate! * 3.141592653589793 / 180, child: note);
  }
}

/// A quantity. Big numbers are handwritten, because the number is the point.
class ChalkNumber extends StatelessWidget {
  const ChalkNumber({
    required this.value,
    required this.seedKey,
    super.key,
    this.unit,
    this.size,
    this.color,
    this.mark,
  });

  final String value;
  final String seedKey;
  final String? unit;
  final double? size;
  final Color? color;

  /// A decoration drawn around the number: none, an underline, a circle, a box.
  final ChalkNumberMark? mark;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final tone = color ?? palette.chalk;
    Widget number = Text.rich(
      TextSpan(
        text: value,
        style: ChalkType.hand(palette, size: size ?? ChalkType.title, color: tone),
        children: <InlineSpan>[
          if (unit != null)
            TextSpan(
              text: ' $unit',
              style: ChalkType.written(
                palette,
                size: ChalkType.micro,
                color: palette.chalkDim,
              ),
            ),
        ],
      ),
      textAlign: TextAlign.end,
    );
    final mark = this.mark;
    if (mark != null) {
      number = switch (mark) {
        ChalkNumberMark.underline => ChalkDoubleUnderline(
          seedKey: seedKey,
          color: tone,
          child: number,
        ),
        ChalkNumberMark.circle => ChalkCircle(
          seedKey: seedKey,
          color: tone,
          child: number,
        ),
        ChalkNumberMark.box => ChalkBox(
          seedKey: seedKey,
          color: tone,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          overshoot: 2.4,
          child: number,
        ),
      };
    }
    return number;
  }
}

enum ChalkNumberMark { underline, circle, box }

/// A filter / navigation word written in chalk.
///
/// This replaces both the segmented control and the icon nav bar. There is a
/// real accessibility cost to that — text is easier to announce than glyphs, but
/// a wobbly underline is a weak selection indicator on its own, so every word
/// carries an explicit `selected` semantic state.
class ChalkWord extends StatelessWidget {
  const ChalkWord({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    final tone = color ?? (selected ? palette.chalk : palette.chalkDim);
    final text = Text(
      label,
      style: ChalkType.written(
        palette,
        size: ChalkType.small,
        weight: selected ? FontWeight.w700 : FontWeight.w400,
        color: tone,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      // Without this, a screen reader hears seven identical unlabelled
      // gestures and the nav is unusable.
      hint: selected ? 'currently shown' : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // The tap target is 44px tall even though the word is not.
        child: SizedBox(
          height: 44,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned.fill(
                // Six real words have to share one phone-width rail, and Caveat
                // is wide: 'apparatus' at the small size is already ~62px against
                // a ~57px segment, before the user turns the system text size up.
                // Without this the rail overflows into yellow-and-black stripes,
                // which is the one failure mode a chalkboard cannot recover from.
                //
                // The underline deliberately does not shrink with the word. A
                // line drawn a little longer than the thing it marks is what a
                // hand actually produces, and matching the glyph run exactly is
                // a typesetter's concern, not a board's.
                child: Center(
                  child: FittedBox(fit: BoxFit.scaleDown, child: text),
                ),
              ),
              Positioned(
                // Inset, not edge to edge. ChalkWord is laid out in equal cells
                // by ChalkNav, so a line spanning the cell would underline the
                // empty air on either side of the word and run into its
                // neighbours — in the render, 'chemicals' and 'apparatus' shared
                // one unbroken stroke, which reads as one word wrongly split.
                left: 11,
                right: 11,
                bottom: 7,
                child: SizedBox(
                  height: 7,
                  child: selected
                      ? ChalkMark(
                          kind: ChalkKind.line,
                          seedKey: 'word:$label',
                          color: palette.chalk,
                          width: 1.9,
                          inset: 2,
                          wobble: 1.6,
                          size: const Size.fromHeight(5),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chalk-written tab row. No icons, no pill, no Material nav bar.
class ChalkNav extends StatelessWidget {
  const ChalkNav({
    required this.labels,
    required this.index,
    required this.onChanged,
    super.key,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: ChalkWord(
            label: labels[i],
            selected: i == index,
            onTap: () => onChanged(i),
          ),
        ),
    ],
  );
}

/// One chalk stick lying in the tray.
///
/// The sticks are the app's status lights: a stick is *lit* (full colour,
/// faint glow of dust beneath it) when the thing it means is true. That keeps
/// the tray honest — it is decoration only when nothing needs you, and it is
/// information the moment something does.
class ChalkStick extends StatelessWidget {
  const ChalkStick({
    required this.color,
    required this.length,
    super.key,
    this.lit = false,
    this.label,
  });

  final Color color;
  final double length;
  final bool lit;
  final String? label;

  @override
  Widget build(BuildContext context) {
    // Rule 4: no glow. So "lit" cannot mean a shadow — on a board a fresh stroke
    // is simply denser than a dusty one, and a dead one is the same mark with
    // most of its chalk swept away. Rule 2: no rounded container either, which
    // is why this is a drawn bar and not an `AnimatedContainer`.
    // This used to be a `ChalkBar`, which is a hatched rectangle: correct for a
    // bar of chalk seen end-on, wrong here, and at nine pixels tall it rendered as
    // a scribble a few points wide — the thing the render showed me. A stick in a
    // tray is one long stroke lying down, so it is drawn as one line, twice, the
    // way every other mark on this board is drawn.
    final stick = TweenAnimationBuilder<double>(
      tween: Tween<double>(end: length.clamp(16.0, 120.0)),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => SizedBox(
        width: value,
        height: 13,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ChalkMark(
              kind: ChalkKind.line,
              seedKey: 'stick-${color.toARGB32()}',
              color: lit ? color : color.withValues(alpha: .22),
              width: 4.2,
              inset: 1.5,
              overshoot: 1.4,
            ),
            if (lit)
              // A fresh stroke is denser than a dusty one. Two passes, offset by
              // their own seeds, is what density looks like here — not a glow.
              ChalkMark(
                kind: ChalkKind.line,
                seedKey: 'stick-${color.toARGB32()}/second',
                color: color.withValues(alpha: .55),
                width: 2.4,
                inset: 3.4,
                overshoot: 1.1,
              ),
          ],
        ),
      ),
    );
    final labelled = label == null
        ? stick
        : Tooltip(message: label!, child: stick);
    return Semantics(
      // A lit stick that means "three things are out of stock" has to say so,
      // or the status system is invisible to anyone not looking at colour.
      label: lit ? '${label ?? 'indicator'} is on' : null,
      child: IgnorePointer(
        ignoring: true,
        child: SizedBox(
          height: 20,
          child: Center(
            child: labelled,
          ),
        ),
      ),
    );
  }
}

/// The tray, and with it the app's only undo affordance.
///
/// The eraser is not a metaphor bolted on for charm: it is reachable, it is
/// always in the same place, and it undoes the last logged action. The
/// alternative — a snackbar that expires while you are looking at the next
/// thing — is the pattern this app is replacing.
class ChalkTray extends StatelessWidget {
  const ChalkTray({
    required this.sticks,
    super.key,
    this.onUndo,
    this.undoEnabled = false,
    this.trailing,
  });

  final List<ChalkStick> sticks;
  final VoidCallback? onUndo;
  final bool undoEnabled;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    return Container(
      height: 42,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[palette.frameLight, palette.frameDark],
        ),
        border: Border(top: BorderSide(color: palette.chalk.withValues(alpha: .1), width: 1.5)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: <Widget>[
          for (final stick in sticks) ...<Widget>[stick, const SizedBox(width: 9)],
          const Spacer(),
          ?trailing,
          if (onUndo != null)
            Semantics(
              button: true,
              enabled: undoEnabled,
              label: undoEnabled ? 'Undo last logged use' : 'Nothing to undo',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: undoEnabled ? onUndo : null,
                child: Opacity(
                  opacity: undoEnabled ? 1 : .35,
                  child: const _Eraser(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Eraser extends StatelessWidget {
  const _Eraser();

  @override
  Widget build(BuildContext context) {
    final palette = context.chalk;
    // 86, not 62: the label used to sit on top of the felt, which in the render
    // read as a smudge over a smudge. The body keeps its width and the word gets
    // clear board to the right of it.
    return SizedBox(
      width: 86,
      height: 30,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            right: 32,
            top: 2,
            bottom: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    palette.frameMid,
                    palette.frameDark,
                  ],
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // The felt. A band of chalk grey along the bottom edge is
                  // what makes it read as an eraser rather than a dark button.
                  border: Border(
                    bottom: BorderSide(
                      color: palette.chalk.withValues(alpha: .55),
                      width: 5,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 5,
            child: Text(
              'undo',
              style: ChalkType.hand(
                palette,
                size: 15,
                color: palette.chalkDim,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
