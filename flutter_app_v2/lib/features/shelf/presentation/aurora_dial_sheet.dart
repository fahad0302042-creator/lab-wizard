import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/aurora_motion.dart';
import '../../../core/error_text.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/jar_metrics.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import 'aurora_shelf_row.dart';

/// The Soft Dial — Aurora Bento's "dose before you commit" sheet.
///
/// Turn the knob (or tap along the arc) to choose an amount; the tank previews
/// the level change in the item's accent colour before anything is written.
/// Toggling Consume/Restock resets the knob. **Apply** calls
/// [InventoryProvider.applyAction], so the offline outbox and sync behave
/// exactly like every other entry point.
Future<ConsumptionLog?> showAuroraDialSheet(
  BuildContext context,
  ItemView item, {
  bool startRestock = false,
}) {
  return showModalBottomSheet<ConsumptionLog>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DialSheet(item: item, startRestock: startRestock),
  );
}

class _DialSheet extends ConsumerStatefulWidget {
  const _DialSheet({required this.item, this.startRestock = false});

  final ItemView item;

  /// Open straight in restock mode (a left swipe on the shelf row).
  final bool startRestock;

  @override
  ConsumerState<_DialSheet> createState() => _DialSheetState();
}

class _DialSheetState extends ConsumerState<_DialSheet> {
  /// true = restock, false = consume/breakage.
  late bool _restock = widget.startRestock;

  /// 0–1 position of the knob.
  double _fraction = 0;

  bool _dragging = false;
  bool _saving = false;

  /// Which knob "notch" the finger is on. The sweep is split into 10 steps;
  /// crossing one is a detent: a selection click in the hand and a soft tick
  /// in the ear. `SoundService` rate-limits to one sound per 60 ms, so a fast
  /// spin ticks and then settles rather than buzzing.
  int _detent = 0;

  ItemView get item => widget.item;

  /// The amount to start the knob at: the last logged dose for this item,
  /// when it fits the current range, otherwise 0. A lab pours 50 mL again and
  /// again, so opening at zero makes the dial retrace the same ground every
  /// time.
  double _initialFraction() {
    if (item.initialQuantity <= 0 || _range <= 0) return 0;
    final logs = ref
        .read(inventoryProvider)
        .logs
        .where(
          (log) =>
              log.itemId == item.id &&
              (_restock
                  ? log.action == InventoryAction.restock
                  : log.action != InventoryAction.restock),
        )
        .toList();
    if (logs.isEmpty) return 0;
    logs.sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
    final last = logs.first.amount;
    if (last <= 0 || last > _range) return 0;
    final fraction = (last / _range).clamp(0.0, 1.0).toDouble();
    return fraction < .04 ? 0 : fraction;
  }

  double get _upperBound {
    if (!_restock) return item.quantity;
    final reference = item.initialQuantity > 0
        ? item.initialQuantity
        : item.quantity + 10;
    return math.max(reference, item.quantity + 1) - item.quantity;
  }

  double get _range => _upperBound <= 0 ? 0 : _upperBound;

  double get _amount => _range <= 0 ? 0 : (_fraction * _range);

  double get _roundedAmount {
    final raw = _amount;
    if (item.isChemical && raw >= 10) return raw.roundToDouble();
    return (raw * 100).round() / 100;
  }

  double get _after {
    if (!_restock) {
      return (item.quantity - _roundedAmount)
          .clamp(0.0, double.infinity)
          .toDouble();
    }
    return item.quantity + _roundedAmount;
  }

  void _setAngle(Offset local, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final dx = local.dx - center.dx;
    final dy = local.dy - center.dy;
    final angle = math.atan2(dx, -dy) * 180 / math.pi;
    double next;
    if (angle > 135 || angle < -135) {
      // Dead zone at the bottom: snap to whichever end is closer.
      next = _fraction > .5 ? 1 : 0;
    } else {
      next = ((angle + 135) / 270).clamp(0.0, 1.0);
    }
    if ((next - _fraction).abs() < .004) return;
    final notch = (next * 10).round();
    if (notch != _detent) {
      _detent = notch;
      HapticFeedback.selectionClick();
      ref.read(soundServiceProvider).play(LabSound.tick);
    }
    if (mounted) setState(() => _fraction = next);
  }

  Future<void> _apply() async {
    final amount = _roundedAmount;
    if (amount <= 0 || _saving) return;
    setState(() => _saving = true);
    try {
      final log = await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: item.id,
            itemType: item.kind,
            action: _restock
                ? InventoryAction.restock
                : (item.isChemical
                      ? InventoryAction.consume
                      : InventoryAction.breakage),
            amount: amount,
            note: '',
            date: DateTime.now(),
          );
      HapticFeedback.mediumImpact();
      ref.read(soundServiceProvider).play(
        _restock ? LabSound.backIn : LabSound.broke,
      );
      if (!mounted) return;
      Navigator.of(context).pop(log);
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    // Open at the last dose for this item (0 if none or out of range).
    _fraction = _initialFraction();
    _detent = (_fraction * 10).round();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AuroraShelfRow.accentFor(item.id);
    final metrics = jarMetrics(
      quantity: _after,
      initialQuantity: item.initialQuantity,
      threshold: item.threshold,
      piecewise: item.piecewise,
    );
    final signal = metrics.signal;
    final signalColor = context.lab.forState(signal);
    final unit = item.unit;
    final amount = _roundedAmount;
    final hasRoom = _range > 0;

    return _SheetFrame(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 24),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.vertical(top: Radius.circular(34)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF211F52), Color(0xFF15133A)],
            ),
            border: Border(
              top: BorderSide(color: Color(0x2EFFFFFF)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle.
              Container(
                width: 44,
                height: 5,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .3),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              // Header: symbol tile, name, state chip.
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent,
                          Color.lerp(accent, const Color(0xFF1B1946), .45)!,
                        ],
                      ),
                    ),
                    child: Text(
                      _symbol(item),
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF08071C),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.subtitle.isEmpty ? unit : item.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.formula,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      color: signalColor.withValues(alpha: .2),
                    ),
                    child: Text(
                      switch (signal) {
                        StockSignal.fine => 'IN STOCK',
                        StockSignal.order => 'LOW',
                        StockSignal.empty => 'EMPTY',
                      },
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .6,
                        color: signalColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // Tank + dial.
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _TankPreview(
                    accent: accent,
                    quantity: item.quantity,
                    after: _after,
                    reference: _referenceFor(item),
                    restock: _restock,
                    previewAmount: amount,
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: _DialKnob(
                      accent: accent,
                      fraction: _fraction,
                      dragging: _dragging,
                      modeLabel: _restock ? 'RESTOCK' : 'CONSUME',
                      amount: hasRoom ? formatQuantity(amount) : '—',
                      unit: unit,
                      onStart: () {
                        setState(() => _dragging = true);
                        HapticFeedback.selectionClick();
                      },
                      onEnd: () => setState(() => _dragging = false),
                      onAngle: _setAngle,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text.rich(
                TextSpan(
                  style: context.aside.copyWith(fontSize: 13.5),
                  children: [
                    const TextSpan(text: 'In stock '),
                    TextSpan(
                      text: formatQuantity(item.quantity),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(text: ' / ${formatQuantity(_referenceFor(item))} $unit'),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Consume / Restock segmented toggle.
              _SegmentedToggle(
                restock: _restock,
                accent: accent,
                onChanged: (value) => setState(() {
                  _restock = value;
                  _fraction = _initialFraction();
                }),
              ),
              const SizedBox(height: 14),
              // Apply.
              SizedBox(
                width: double.infinity,
                height: 58,
                child: FilledButton(
                  onPressed: (_saving || amount <= 0) ? null : _apply,
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: const Color(0xFF08071C),
                    disabledBackgroundColor: Colors.white.withValues(alpha: .10),
                    disabledForegroundColor: Colors.white.withValues(alpha: .45),
                    textStyle: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          !hasRoom
                              ? (_restock ? 'Already full' : 'Out of stock')
                              : amount <= 0
                              ? (_restock
                                    ? 'Turn the dial to add'
                                    : 'Turn the dial to use')
                              : '${_restock ? 'Add' : 'Use'} '
                                    '${formatQuantity(amount)} $unit',
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static double _referenceFor(ItemView item) => math.max(
    item.initialQuantity > 0 ? item.initialQuantity : item.quantity,
    item.quantity,
  );

  static String _symbol(ItemView item) {
    final source = item.isChemical && item.subtitle.isNotEmpty
        ? item.subtitle
        : item.name;
    final letters = source.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.isEmpty) return '?';
    return letters.substring(0, math.min(2, letters.length));
  }
}

/// Keeps the glass surface clear of the system gesture bar while still
/// meeting the top edge of the sheet.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SafeArea(top: false, child: child);
  }
}

class _SegmentedToggle extends StatelessWidget {
  const _SegmentedToggle({
    required this.restock,
    required this.accent,
    required this.onChanged,
  });

  final bool restock;
  final Color accent;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        color: const Color(0xFF1B1946),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .5),
            blurRadius: 10,
            offset: const Offset(5, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          _segment(
            context,
            selected: !restock,
            label: 'Consume',
            onTap: () => onChanged(false),
          ),
          _segment(
            context,
            selected: restock,
            label: 'Restock',
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }

  Widget _segment(
    BuildContext context, {
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: LabMotion.of(context, const Duration(milliseconds: 400)),
            curve: Aurora.segment,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: selected ? const Color(0xFF26245C) : Colors.transparent,
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .45),
                        blurRadius: 8,
                        offset: const Offset(3, 3),
                      ),
                    ]
                  : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: selected ? accent : Colors.white.withValues(alpha: .75),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A vertical vial that previews the change: solid fill is the resulting
/// level, the hatched "ghost" block is what the dial would remove (or add).
class _TankPreview extends StatelessWidget {
  const _TankPreview({
    required this.accent,
    required this.quantity,
    required this.after,
    required this.reference,
    required this.restock,
    required this.previewAmount,
  });

  final Color accent;
  final double quantity;
  final double after;
  final double reference;
  final bool restock;
  final double previewAmount;

  @override
  Widget build(BuildContext context) {
    final capacity = math.max(reference, math.max(quantity, after));
    final safeCapacity = capacity <= 0 ? 1.0 : capacity;
    final afterFraction = (after / safeCapacity).clamp(0.0, 1.0);
    final baseFraction = (quantity / safeCapacity).clamp(0.0, 1.0);
    final ghostFraction =
        (previewAmount / safeCapacity).clamp(0.0, 1.0);

    return SizedBox(
      width: 44,
      height: 200,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: const Color(0xFF16143B),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .55),
              blurRadius: 12,
              offset: const Offset(5, 5),
              spreadRadius: -2,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final usable = constraints.maxHeight - 10;
              final afterHeight = usable * afterFraction;
              final ghostHeight = usable * ghostFraction;
              final ghostBottom = restock
                  ? usable * baseFraction
                  : (afterHeight);
              return Stack(
                children: [
                  // Ghost block (what the dial would move).
                  if (ghostFraction > 0)
                    Positioned(
                      left: 5,
                      right: 5,
                      bottom: 5 + ghostBottom.clamp(0.0, usable),
                      height: math.min(
                        ghostHeight,
                        math.max(0, usable - ghostBottom),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(19),
                          color: restock
                              ? context.lab.sage.withValues(alpha: .35)
                              : context.lab.berry.withValues(alpha: .35),
                        ),
                      ),
                    ),
                  // Resulting fill.
                  AnimatedPositioned(
                    duration: LabMotion.of(context, const Duration(milliseconds: 420)),
                    curve: Aurora.spring,
                    left: 5,
                    right: 5,
                    bottom: 5,
                    height: afterHeight,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(19),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color.lerp(accent, Colors.white, .35)!,
                            accent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The rotary knob: a 270° sweep from −135° to +135°, a track, a progress arc
/// and a draggable knob. Tap or drag anywhere on it.
class _DialKnob extends StatelessWidget {
  const _DialKnob({
    required this.accent,
    required this.fraction,
    required this.dragging,
    required this.modeLabel,
    required this.amount,
    required this.unit,
    required this.onStart,
    required this.onEnd,
    required this.onAngle,
  });

  final Color accent;
  final double fraction;
  final bool dragging;
  final String modeLabel;
  final String amount;
  final String unit;
  final VoidCallback onStart;
  final VoidCallback onEnd;
  final void Function(Offset local, Size size) onAngle;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 240.0;
        final size = available.clamp(150.0, 240.0).toDouble();
        final face = size * .57;
        final dialSize = Size(size, size);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            onStart();
            onAngle(details.localPosition, dialSize);
          },
          onPanUpdate: (details) => onAngle(details.localPosition, dialSize),
          onPanEnd: (_) => onEnd(),
          onPanCancel: onEnd,
          onTapDown: (details) {
            onStart();
            onAngle(details.localPosition, dialSize);
          },
          onTapUp: (_) => onEnd(),
          onTapCancel: onEnd,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CustomPaint(
                  size: dialSize,
                  painter: _DialPainter(
                    fraction: fraction,
                    accent: accent,
                    dragging: dragging,
                  ),
                ),
                // Centre face.
                Container(
                  width: face,
                  height: face,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF1B1946),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .55),
                        blurRadius: 16,
                        offset: const Offset(6, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        modeLabel,
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 10,
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w700,
                          color: Colors.white.withValues(alpha: .7),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        amount,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: face * .31,
                          height: 1,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        unit,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: .75),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter({
    required this.fraction,
    required this.accent,
    required this.dragging,
  });

  final double fraction;
  final Color accent;
  final bool dragging;

  static const _startAngle = -135.0;
  static const _sweep = 270.0;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 240.0;
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 22 * scale;

    // Ticks, 28 of them, like the design's 10° ruler.
    final tickPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: .35);
    for (var i = 0; i < 28; i++) {
      final deg = _startAngle + i * 10;
      final rad = deg * math.pi / 180;
      final inner = radius + (i % 3 == 0 ? 8 : 13) * scale;
      final outer = radius + 18 * scale;
      tickPaint.strokeWidth = (i % 3 == 0 ? 2.2 : 1.2) * scale;
      canvas.drawLine(
        center + Offset(math.sin(rad) * inner, -math.cos(rad) * inner),
        center + Offset(math.sin(rad) * outer, -math.cos(rad) * outer),
        tickPaint,
      );
    }

    final trackRect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12 * scale
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF2A2862);
    canvas.drawArc(
      trackRect,
      (_startAngle - 90) * math.pi / 180,
      _sweep * math.pi / 180,
      false,
      track,
    );

    if (fraction > 0) {
      final progress = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12 * scale
        ..strokeCap = StrokeCap.round
        ..color = accent;
      canvas.drawArc(
        trackRect,
        (_startAngle - 90) * math.pi / 180,
        _sweep * fraction * math.pi / 180,
        false,
        progress,
      );
    }

    // Knob, riding the arc.
    final deg = _startAngle + _sweep * fraction;
    final rad = deg * math.pi / 180;
    final knobCenter =
        center + Offset(math.sin(rad) * radius, -math.cos(rad) * radius);
    final knobRadius = (dragging ? 17.0 : 14.0) * scale;
    canvas.drawCircle(
      knobCenter,
      knobRadius,
      Paint()..color = const Color(0xFFE9ECFF),
    );
    canvas.drawCircle(
      knobCenter,
      knobRadius * .42,
      Paint()..color = accent,
    );
  }

  @override
  bool shouldRepaint(_DialPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.accent != accent ||
      oldDelegate.dragging != dragging;
}
