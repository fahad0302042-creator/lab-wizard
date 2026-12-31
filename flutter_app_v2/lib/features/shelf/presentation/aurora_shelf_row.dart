import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/aurora_motion.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/chalk_theme.dart';
import '../../../core/widgets/aurora.dart';
import '../../../core/widgets/chalk/chalk_frame.dart';
import '../../../core/widgets/chalk/chalk_marks.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../inventory/domain/last_use.dart';

/// One expandable row on the Aurora stock shelf.
///
/// Collapsed it shows the item's name, formula and quantity, marked up by what
/// its stock level is asking for, and
/// a quiet "last used 2 d ago" line when the log history has one.
///
/// Tapping the header opens the row: a fill bar, the −/+ stepping buttons and a
/// **write** button that opens the amount panel.
///
/// Swiping works the way a shelf does: **drag right-to-left to take something**
/// (a use, or a breakage for apparatus), **drag left-to-right to put something
/// back** (a restock). The row shows which of the two it understood while the
/// finger is still down, and a swipe never writes anything on its own — it opens
/// the panel where the amount is typed. That is what makes a mis-swipe cheap, and
/// it is why the gesture is allowed to be the fast path at all.
///
/// The row never mutates anything itself — the screen owns every write.
class AuroraShelfRow extends StatelessWidget {
  const AuroraShelfRow({
    required this.index,
    required this.item,
    required this.expanded,
    required this.onToggle,
    required this.onStep,
    required this.onLog,
    this.onSwipe,
    this.lastUse,
    this.now,
    super.key,
  });

  final int index;
  final ItemView item;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<int> onStep;
  final VoidCallback onLog;

  /// Called when the row is swiped. `< 0` means the finger travelled left, which
  /// is *taking* — a use; `> 0` means it travelled right, which is *putting* — an
  /// add. The screen opens the amount panel in that mode.
  final ValueChanged<int>? onSwipe;

  /// The last entry for this item, shown as "last used 2 d ago".
  final LastUse? lastUse;
  final DateTime? now;

  /// The accent an item's row and dial sheet are drawn in. Deterministic so a
  /// row keeps its colour between rebuilds and screens.
  static Color accentFor(String id) {
    const palette = [
      Color(0xFF38BDF8),
      Color(0xFFFB7185),
      Color(0xFFA78BFA),
      Color(0xFF22D3EE),
      Color(0xFFF0ABFC),
      Color(0xFFD946EF),
      Color(0xFFFBBF24),
      Color(0xFFFACC15),
      Color(0xFF4ADE80),
    ];
    var hash = 0;
    for (final code in id.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }

  double _stepSize() {
    if (!item.isChemical) return 1;
    if (item.initialQuantity <= 0) return 1;
    return (item.initialQuantity * .1).roundToDouble().clamp(1.0, 9999.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = item.metrics;
    final signal = metrics.signal;
    final signalColor = context.lab.forState(signal);
    final step = _stepSize();
    final bar = (metrics.fill * 100).clamp(0.0, 100.0);

    final swipe = onSwipe;
    final body = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TileIn(
        index: index,
        child: GlassCard(
          radius: 22,
          padding: EdgeInsets.zero,
          // Null, not `accent`. GlassCard draws a chalk rectangle when it is
          // tinted, and a shelf of twenty boxed rows is the opposite of the
          // design: on a board a list is separated by space and by the marks on
          // the items that need them, not by enclosing everything. The accent is
          // still used below, where it means something.
          tint: null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                button: true,
                expanded: expanded,
                label:
                    '${item.name}, ${formatQuantity(item.quantity)} ${item.unit}'
                    '${signal == StockSignal.order ? ', low' : signal == StockSignal.empty ? ', empty' : ''}',
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onToggle();
                  },
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                    child: Row(
                      children: [
                        // The accent dot is gone. It was a coloured circle whose
                        // colour was the only statement of an item's state, which
                        // is the pattern the whole status system replaced: fine
                        // items now carry no mark at all, and the two that need it
                        // are underlined or struck through and say so in words.
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    // IntrinsicWidth so the stroke ends where the
                                    // name does, and loose fit because it still has
                                    // to give way to a name longer than the row.
                                    child: IntrinsicWidth(
                                      child: _markedName(item.name, signal, signalColor),
                                    ),
                                  ),
                                  if (signal != StockSignal.fine) ...[
                                    const SizedBox(width: 8),
                                    // Words, not a pill. The spec's exact vocabulary,
                                    // lowercase, handwritten, because a board says
                                    // 'gone!!!' rather than rendering a badge.
                                    ChalkNote(
                                      signal == StockSignal.empty
                                          ? 'gone!!!'
                                          : 'low!',
                                      color: signalColor,
                                      size: 15,
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.subtitle.isEmpty
                                    ? (item.isChemical ? 'no formula' : 'apparatus')
                                    : item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.formula,
                              ),
                              if (lastUse != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    lastUse!.action == InventoryAction.restock
                                        ? 'Restocked ${lastUse!.ago(now ?? DateTime.now())}'
                                        : 'Last used ${lastUse!.ago(now ?? DateTime.now())}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.label.copyWith(fontSize: 10),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // The quantity of an empty item is the one number worth
                        // circling: it is the thing the order list exists to fix.
                        if (signal == StockSignal.empty)
                          ChalkNumber(
                            value: formatQuantity(item.quantity),
                            unit: item.unit,
                            seedKey: 'qty:${item.id}',
                            color: signalColor,
                            size: 17,
                            mark: ChalkNumberMark.box,
                          )
                        else
                          Text(
                            '${formatQuantity(item.quantity)} ${item.unit}',
                            style: context.figure.copyWith(fontSize: 15),
                          ),
                        const SizedBox(width: 4),
                        AnimatedRotation(
                          turns: expanded ? .5 : 0,
                          duration: LabMotion.of(
                            context,
                            const Duration(milliseconds: 450),
                          ),
                          curve: Aurora.spring,
                          child: Icon(
                            Icons.expand_more_rounded,
                            size: 20,
                            color: Colors.white.withValues(alpha: .75),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AnimatedSize(
                duration: LabMotion.of(
                  context,
                  const Duration(milliseconds: 520),
                ),
                curve: Aurora.settle,
                alignment: Alignment.topCenter,
                child: expanded
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(9),
                              child: SizedBox(
                                height: 8,
                                // Fill carries the stock state, not a fixed
                                // violet: a LOW/EMPTY row should not read the
                                // same as a healthy one, and violet on the
                                // white .12 track measured 1.76:1.
                                child: LinearProgressIndicator(
                                  value: bar / 100,
                                  backgroundColor: signalColor.withValues(
                                    alpha: .18,
                                  ),
                                  valueColor: AlwaysStoppedAnimation(
                                    signalColor,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _StepButton(
                                    label:
                                        '− ${formatQuantity(step)} ${item.unit}',
                                    onTap: item.quantity <= 0
                                        ? null
                                        : () => onStep(-1),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _StepButton(
                                    label:
                                        '+ ${formatQuantity(step)} ${item.unit}',
                                    onTap: () => onStep(1),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _StepButton(
                                    label: 'write',
                                    icon: Icons.edit_outlined,
                                    primary: true,
                                    onTap: onLog,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
    if (swipe == null) return body;
    return _SwipeToLog(
      onSwipe: swipe,
      takeWord: item.isChemical ? 'use' : 'broke',
      putWord: 'add',
      child: body,
    );
  }
}

/// The shelf's name, carrying the mark its stock state earns.
///
/// Fine is plain chalk with no stroke at all — silence is the default state on a
/// board, and a list where every row is decorated says nothing. Low gets a yellow
/// double underline because it is a thing to act on soon. Empty strikes the name
/// through in pink, which is how a lab board has always marked a bottle that is
/// done: the item is still on the shelf as a record, and it is crossed off.
Widget _markedName(String name, StockSignal signal, Color color) {
  final label = Text(
    name,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontFamily: 'ArchitectsDaughter',
      fontSize: 16,
      color: signal == StockSignal.empty
          ? color.withValues(alpha: .72)
          : null,
    ),
  );
  return switch (signal) {
    StockSignal.fine => label,
    StockSignal.order => ChalkDoubleUnderline(
      seedKey: 'low:$name',
      color: color,
      child: label,
    ),
    StockSignal.empty => ChalkStrike(
      seedKey: 'gone:$name',
      color: color,
      child: label,
    ),
  };
}


class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: enabled ? 1 : .45,
          child: Container(
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: primary
                  ? const LinearGradient(
                      colors: [Color(0xBF7C3AED), Color(0x9906B6D4)],
                    )
                  : null,
              color: primary ? null : Colors.white.withValues(alpha: .12),
              border: Border.all(
                color: Colors.white.withValues(alpha: primary ? .25 : .15),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: Colors.white),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'ArchitectsDaughter',
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Right-to-left takes, left-to-right puts, and the row says so mid-drag.
///
/// The old shelf's swipes deleted rows, so they needed a confirmation dialog and a
/// paragraph of documentation. These swipes only *open* the panel that writes, which
/// is the reason the gesture can be the fast path without being scary.
///
/// The feedback is a drawn rectangle around the row plus the verb and an arrow at the
/// end the finger is pulling towards. A rectangle is the right instrument here even
/// though permanent boxed rows are the anti-pattern this design rejected: circling the
/// thing you are acting on is what a person does on a board, and it exists only for as
/// long as the finger is down. No filled panel, because the row has no background of
/// its own to slide over — the text would end up inside a coloured slab.
class _SwipeToLog extends StatefulWidget {
  const _SwipeToLog({
    required this.onSwipe,
    required this.takeWord,
    required this.putWord,
    required this.child,
  });

  /// `< 0` = took (use), `> 0` = put (add).
  final ValueChanged<int> onSwipe;
  final String takeWord;
  final String putWord;
  final Widget child;

  @override
  State<_SwipeToLog> createState() => _SwipeToLogState();
}

class _SwipeToLogState extends State<_SwipeToLog> {
  /// How far past the edge of the row the drag has travelled, in logical pixels.
  static const double _commit = 56;
  static const double _max = 104;

  double _dx = 0;

  void _update(double delta) {
    final next = (_dx + delta).clamp(-_max, _max).toDouble();
    // Crossing the commit line is a detent, so the hand knows the swipe will land
    // before the eye has read the word.
    if ((_dx.abs() >= _commit) != (next.abs() >= _commit)) {
      HapticFeedback.selectionClick();
    }
    setState(() => _dx = next);
  }

  void _end() {
    final dx = _dx;
    setState(() => _dx = 0);
    if (dx.abs() < _commit) return;
    HapticFeedback.mediumImpact();
    widget.onSwipe(dx < 0 ? -1 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final chalk = context.chalk;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => setState(() => _dx = 0),
      onHorizontalDragUpdate: (details) =>
          _update(details.primaryDelta ?? 0),
      onHorizontalDragEnd: (_) => _end(),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _dx),
        // The row's own content, handed to the builder as its third argument.
        // Without this the builder's `child` is null, Transform.translate renders
        // nothing, and the shelf is silently blank — no exception, no text, just
        // an empty board. A widget that builds nothing throws nothing.
        child: widget.child,
        duration: const Duration(milliseconds: 170),
        curve: Curves.easeOut,
        builder: (context, dx, child) => Stack(
          children: [
            Positioned.fill(child: _feedback(chalk, dx)),
            Transform.translate(offset: Offset(dx * .16, 0), child: child),
          ],
        ),
      ),
    );
  }

  Widget _feedback(ChalkPalette chalk, double dx) {
    final progress = (dx.abs() / _commit).clamp(0.0, 1.0).toDouble();
    if (progress <= 0) return const SizedBox.shrink();
    final taking = dx < 0;
    final tone = taking ? chalk.pink : chalk.green;
    final word = taking ? widget.takeWord : widget.putWord;
    final stroke = Opacity(
      opacity: progress,
      child: Row(
        children: [
          if (taking) ...[
            const SizedBox(width: 6),
            SizedBox(
              width: 19,
              height: 19,
              child: ChalkMark(
                kind: ChalkKind.arrow,
                seedKey: 'swipe-arrow',
                color: tone,
                width: 2,
                toRight: false,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              word,
              style: ChalkType.written(
                chalk,
                size: ChalkType.lead,
                weight: FontWeight.w700,
                color: tone,
              ),
            ),
          ],
          const Spacer(),
          if (!taking) ...[
            Text(
              word,
              style: ChalkType.written(
                chalk,
                size: ChalkType.lead,
                weight: FontWeight.w700,
                color: tone,
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 19,
              height: 19,
              child: ChalkMark(
                kind: ChalkKind.arrow,
                seedKey: 'swipe-arrow',
                color: tone,
                width: 2,
                toRight: true,
              ),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 16),
        child: ChalkBox(
          seedKey: 'swipe-frame',
          color: tone,
          width: 2,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          overshoot: 2.2,
          animate: false,
          child: stroke,
        ),
      ),
    );
  }
}
