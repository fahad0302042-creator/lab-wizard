import 'package:flutter/material.dart';

import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';

/// One item, swipeable in both directions.
///
/// Swiping right uncovers **restock**, swiping left uncovers **use**; both
/// drawers show the same thing on the inside — how much this item has consumed
/// in the last three weeks. That number is the reason to swipe at all: the two
/// buttons could have been a long-press menu, but then the drawer would carry
/// nothing the row didn't already say.
///
/// The drawer paints *over* the row rather than behind it. With translucent
/// panels, "behind" means the row's own glass lets the drawer show through, and
/// the row text ends up printed over the buttons.
class GlassItemRow extends StatefulWidget {
  const GlassItemRow({
    required this.item,
    required this.used,
    required this.onOpen,
    required this.onAction,
    this.showDivider = true,
    super.key,
  });

  final ItemView item;

  /// Amount consumed (consume + breakage) in the last 21 days.
  final double used;

  final VoidCallback onOpen;
  final ValueChanged<InventoryAction> onAction;
  final bool showDivider;

  @override
  State<GlassItemRow> createState() => _GlassItemRowState();
}

class _GlassItemRowState extends State<GlassItemRow>
    with SingleTickerProviderStateMixin {
  /// How far the row travels to uncover a drawer.
  static const double _reveal = 184;

  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 230),
    value: 0,
  );

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final delta = (details.primaryDelta ?? 0) / _reveal;
    _slide.value = (_slide.value + delta).clamp(-1.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final value = _slide.value;
    var target = 0.0;
    if (velocity < -260 || value < -.28) {
      target = -1;
    } else if (velocity > 260 || value > .28) {
      target = 1;
    }
    _slide.animateTo(target, curve: Curves.easeOutCubic);
  }

  void _act(InventoryAction action) {
    _slide.animateTo(0, curve: Curves.easeOutCubic);
    widget.onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return ClipRect(
      child: Stack(
        children: [
          AnimatedBuilder(
            animation: _slide,
            builder: (context, child) => Transform.translate(
              offset: Offset(_slide.value * _reveal, 0),
              child: child,
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpen,
              onHorizontalDragUpdate: _onDragUpdate,
              onHorizontalDragEnd: _onDragEnd,
              child: _RowBody(item: widget.item, divider: widget.showDivider),
            ),
          ),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _slide,
              builder: (context, _) {
                final value = _slide.value;
                if (value.abs() < .02) return const SizedBox.shrink();
                final restock = value > 0;
                return Align(
                  alignment:
                      restock ? Alignment.centerLeft : Alignment.centerRight,
                  child: IgnorePointer(
                    ignoring: value.abs() < .55,
                    child: SizedBox(
                      width: _reveal * value.abs(),
                      child: _Drawer(
                        restock: restock,
                        used: widget.used,
                        unit: widget.item.unit,
                        onTap: () => _act(
                          restock
                              ? InventoryAction.restock
                              : InventoryAction.consume,
                        ),
                        glass: glass,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RowBody extends StatelessWidget {
  const _RowBody({required this.item, required this.divider});

  final ItemView item;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final signal = _signalOf(item);
    final tone = switch (signal) {
      StockState.empty => glass.red,
      StockState.low => glass.orange,
      StockState.healthy => glass.blue,
    };
    final fill = item.metrics.fill.clamp(0.0, 1.0);

    return DecoratedBox(
      decoration: BoxDecoration(
        border: divider
            ? Border(bottom: BorderSide(color: glass.hairline, width: .5))
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tone.withValues(alpha: .18),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tone.withValues(alpha: .32), width: .5),
              ),
              child: Text(
                item.isChemical ? 'R' : 'A',
                style: GlassType.mono.copyWith(
                  color: tone,
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassType.rowTitle.copyWith(color: glass.text),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _subtitle(item, signal),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassType.caption.copyWith(color: glass.textSoft),
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: fill,
                      minHeight: 4,
                      backgroundColor: Colors.white.withValues(alpha: .16),
                      valueColor: AlwaysStoppedAnimation<Color>(tone),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${formatQuantity(item.quantity)} ${item.unit}',
                  style: GlassType.numeral.copyWith(color: glass.text),
                ),
                const SizedBox(height: 4),
                Text(
                  '›',
                  style: GlassType.body.copyWith(
                    color: glass.textDim,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _subtitle(ItemView item, StockState signal) {
    final detail = item.subtitle.isEmpty ? 'no detail' : item.subtitle;
    return switch (signal) {
      StockState.empty => 'empty · $detail',
      StockState.low => 'low · order ${formatQuantity(item.threshold)} ${item.unit}',
      StockState.healthy => detail,
    };
  }

  static StockState _signalOf(ItemView item) {
    if (item.quantity <= 0) return StockState.empty;
    if (item.threshold > 0 && item.quantity <= item.threshold) {
      return StockState.low;
    }
    return StockState.healthy;
  }
}

class _Drawer extends StatelessWidget {
  const _Drawer({
    required this.restock,
    required this.used,
    required this.unit,
    required this.onTap,
    required this.glass,
  });

  final bool restock;
  final double used;
  final String unit;
  final VoidCallback onTap;
  final GlassPalette glass;

  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
      onTap: onTap,
      child: Container(
        width: 66,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: (restock ? glass.green : glass.orange).withValues(alpha: .24),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: (restock ? glass.green : glass.orange).withValues(alpha: .42),
            width: .5,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              restock ? 'Restock' : 'Use',
              style: GlassType.caption.copyWith(
                color: restock ? const Color(0xFFD8FFE4) : const Color(0xFFFFE8C8),
                fontWeight: FontWeight.w600,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              unit,
              style: GlassType.mono.copyWith(
                color: glass.textSoft,
                fontSize: 9,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );

    final peek = Column(
      crossAxisAlignment:
          restock ? CrossAxisAlignment.start : CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          formatQuantity(used),
          style: GlassType.numeral.copyWith(
            color: glass.text,
            fontSize: 17,
            letterSpacing: -.6,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '$unit used · 21d',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GlassType.mono.copyWith(
            color: glass.textSoft,
            fontSize: 9,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );

    return GlassPanel(
      radius: GlassRadius.row,
      blur: 18,
      gradient: glass.liftGradient,
      padding: const EdgeInsets.all(7),
      child: Row(
        children: restock
            ? [button, const SizedBox(width: 8), Expanded(child: peek)]
            : [Expanded(child: peek), const SizedBox(width: 8), button],
      ),
    );
  }
}
