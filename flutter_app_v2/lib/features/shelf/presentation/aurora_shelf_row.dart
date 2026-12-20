import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/aurora_motion.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/aurora.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../quicklog/domain/last_use.dart';

/// One expandable row on the Aurora stock shelf.
///
/// Collapsed it shows the item's accent dot, name, formula and quantity, and
/// a quiet "last used 2 d ago" line when the log history has one.
///
/// Tapping the header opens the row: a fill bar and the −/+ stepping buttons
/// plus the **Dial** button that opens the soft-dial sheet. Swiping the row
/// **right** opens the Dial sheet in consume mode and swiping **left** opens
/// it in restock mode — the same direction convention as Quick log, and like
/// the old shelf a swipe opens the confirmation panel rather than logging on
/// its own. The row never mutates anything itself — the screen owns every
/// write.
class AuroraShelfRow extends StatelessWidget {
  const AuroraShelfRow({
    required this.index,
    required this.item,
    required this.expanded,
    required this.onToggle,
    required this.onStep,
    required this.onDial,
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
  final VoidCallback onDial;

  /// Called when the row is swiped: `< 0` = restock (left), `> 0` = use
  /// (right). The screen opens the Dial in that mode.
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
    final accent = accentFor(item.id);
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
          tint: accent,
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
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent,
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: .9),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      item.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.itemName.copyWith(
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  if (signal != StockSignal.fine) ...[
                                    const SizedBox(width: 6),
                                    _StateChip(
                                      label: signal == StockSignal.empty
                                          ? 'EMPTY'
                                          : 'LOW',
                                      color: signalColor,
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
                                    label: 'Dial',
                                    icon: Icons.rotate_right_rounded,
                                    primary: true,
                                    onTap: onDial,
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
    // A horizontal drag is the shortcut to the Dial panel: right = use,
    // left = restock, and nothing is written until the Dial's Apply.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity.abs() < 240) return;
        HapticFeedback.selectionClick();
        swipe(velocity > 0 ? 1 : -1);
      },
      child: body,
    );
  }
}

class _StateChip extends StatelessWidget {
  const _StateChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: color.withValues(alpha: .22),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: .8,
          color: color,
        ),
      ),
    );
  }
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
                      fontFamily: 'Outfit',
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
