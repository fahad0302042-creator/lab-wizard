import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/home_tabs.dart';
import '../../../app/providers.dart';
import '../../../core/aurora_motion.dart';
import '../../../core/error_text.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/aurora_theme.dart';
import '../../../core/widgets/aurora.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../shelf/presentation/aurora_shelf_row.dart';

/// Aurora Bento — Quick log.
///
/// A card stack for rapid stock updates. It keeps the swipe directions the
/// app has always used: **swipe right to use, swipe left to restock** — the
/// same as the shelf rows. The cards carry large USE / RESTOCK stamps that
/// fade in as you drag, so the gesture reads itself, and the two round buttons
/// do the same thing for anyone who prefers tapping.
///
/// A stack is only as long as the items that actually need attention first:
/// empty items, then low items, then the rest alphabetically, capped so a
/// shelf of 200 chemicals does not become 200 swipes. The card in your hand
/// stays there after an action (it flies away and returns with the new
/// quantity) — an undo bar offers the last change for five seconds.
class AuroraQuickLogScreen extends ConsumerStatefulWidget {
  const AuroraQuickLogScreen({
    required this.onOpenTab,
    super.key,
  });

  final ValueChanged<HomeTab> onOpenTab;

  @override
  ConsumerState<AuroraQuickLogScreen> createState() =>
      _AuroraQuickLogScreenState();
}

class _AuroraQuickLogScreenState extends ConsumerState<AuroraQuickLogScreen>
    with SingleTickerProviderStateMixin {
  static const _deckLimit = 10;
  static const _flyDistance = 520.0;

  /// The order the cards are shuffled in; index 0 is the top card.
  final List<int> _order = [];
  String? _orderKey;

  /// Top-card drag offset while the finger is down.
  Offset _drag = Offset.zero;
  bool _dragging = false;
  bool _flying = false;
  int _actions = 0;

  ConsumptionLog? _undo;

  late final AnimationController _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );

  /// The direction of the current fly-out: 1 = use (right), -1 = restock.
  double _flyDirection = 1;

  @override
  void dispose() {
    _fly.dispose();
    super.dispose();
  }

  bool get _isBusy => _flying;

  /// Builds the priority deck from live state. Empty → low → the rest, takes
  /// the first [_deckLimit], and keeps the same order until the item set or
  /// their states change, so a swipe does not reshuffle the whole deck.
  List<ItemView> _deck(InventoryState state) {
    bool isApparatus(ItemView item) => !item.isChemical;
    final all = <ItemView>[
      ...state.chemicals.map(ItemView.fromChemical),
      ...state.apparatus.map(ItemView.fromApparatus),
    ];
    int rank(ItemView item) {
      final signal = item.metrics.signal;
      if (signal == StockSignal.empty) return 0;
      if (signal == StockSignal.order) return 1;
      return 2;
    }

    all.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    // Chemicals first within the deck for consistency, then apparatus.
    final deck = <ItemView>[
      ...all.where((item) => !isApparatus(item)),
      ...all.where(isApparatus),
    ].take(_deckLimit).toList();

    final key = deck.map((item) => '${item.id}:${item.metrics.signal.name}').join('|');
    if (key != _orderKey) {
      _orderKey = key;
      _order
        ..clear()
        ..addAll(List<int>.generate(deck.length, (i) => i));
    }
    return deck;
  }

  double _stepFor(ItemView item, bool restock) {
    if (!item.isChemical) return 1;
    if (item.initialQuantity > 0) {
      final base = (item.initialQuantity * .1)
          .roundToDouble()
          .clamp(1.0, 9999.0)
          .toDouble();
      return restock ? base * 2 : base;
    }
    return restock ? 2 : 1;
  }

  Future<void> _applyTop(List<ItemView> deck, int direction) async {
    if (_isBusy || deck.isEmpty) return;
    final item = deck[_order.first];
    final restock = direction < 0;
    final step = _stepFor(item, restock);

    if (!restock && item.quantity <= 0) {
      _bumpTop('${item.name} is empty');
      return;
    }
    if (restock && item.quantity >= _fullReference(item)) {
      _bumpTop('${item.name} is full');
      return;
    }

    final amount = restock
        ? step
        : math.min(step, item.quantity);

    // Fly the top card out in the stamp's direction.
    _flyDirection = direction.toDouble();
    if (LabMotion.reduced(context)) {
      setState(() => _flying = true);
      await _commit(item, amount, restock);
      _rotateTop();
      if (mounted) setState(() => _flying = false);
      return;
    }
    setState(() => _flying = true);
    final flight = _fly.forward(from: 0);
    await _commit(item, amount, restock);
    await flight;
    _fly.value = 0;
    _rotateTop();
    if (mounted) setState(() => _flying = false);
  }

  Future<void> _commit(ItemView item, double amount, bool restock) async {
    try {
      final log = await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: item.id,
            itemType: item.kind,
            action: restock
                ? InventoryAction.restock
                : (item.isChemical
                      ? InventoryAction.consume
                      : InventoryAction.breakage),
            amount: amount,
            note: '',
            date: DateTime.now(),
          );
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      setState(() {
        _actions++;
        _undo = log;
      });
    } catch (error) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  void _rotateTop() {
    if (_order.isEmpty) return;
    final first = _order.removeAt(0);
    _order.add(first);
  }

  void _bumpTop(String message) {
    HapticFeedback.selectionClick();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  double _fullReference(ItemView item) =>
      item.initialQuantity > 0
          ? math.max(item.initialQuantity, item.quantity)
          : double.infinity;

  Future<void> _undoLast() async {
    final log = _undo;
    if (log == null) return;
    setState(() => _undo = null);
    HapticFeedback.mediumImpact();
    try {
      await ref.read(inventoryProvider.notifier).undoAction(log);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryProvider);
    final deck = _deck(state);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Quick log', style: context.auroraEyebrow),
                    const SizedBox(height: 2),
                    Text('Swipe to update', style: context.auroraTitle),
                  ],
                ),
              ),
              GlassCard(
                radius: 20,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Column(
                  children: [
                    AuroraCount(
                      value: _actions.toDouble(),
                      duration: const Duration(milliseconds: 500),
                      builder: (context, value) => Text(
                        '${value.round()}',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 22,
                          height: 1.1,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text('actions', style: context.label.copyWith(fontSize: 9.5)),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: deck.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Nothing on the shelf to log',
                          style: context.aside.copyWith(fontSize: 17),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () => widget.onOpenTab(HomeTab.stock),
                          child: const Text('Open stock'),
                        ),
                      ],
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: _CardDeck(
                    deck: deck,
                    order: _order,
                    topIndex: _order.isEmpty ? 0 : _order.first,
                    drag: _drag,
                    dragging: _dragging,
                    flying: _flying,
                    flyDirection: _flyDirection,
                    flyAnimation: _fly,
                    onDragStart: () {
                      if (_flying) return;
                      setState(() {
                        _dragging = true;
                        _drag = Offset.zero;
                      });
                    },
                    onDragUpdate: (delta) {
                      if (_flying) return;
                      final next = Offset(_drag.dx + delta.dx, _drag.dy + delta.dy);
                      if (_drag.dx.abs() < 40 &&
                          next.dx.abs() >= 40) {
                        HapticFeedback.selectionClick();
                      }
                      setState(() => _drag = next);
                    },
                    onDragEnd: () {
                      if (_flying) return;
                      final dx = _drag.dx;
                      setState(() {
                        _dragging = false;
                        _drag = Offset.zero;
                      });
                      if (dx.abs() > 110) {
                        _applyTop(deck, dx > 0 ? 1 : -1);
                      }
                    },
                  ),
                ),
        ),
        SizedBox(
          height: 132,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_undo != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: _QuickUndoToast(
                    log: _undo!,
                    onUndo: _undoLast,
                    onDismiss: () => setState(() => _undo = null),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _ActionButton(
                      icon: Icons.remove_rounded,
                      label: 'Use',
                      color: const Color(0xFFFDA4AF),
                      onTap: _flying ? null : () => _applyTop(deck, 1),
                    ),
                    const SizedBox(width: 34),
                    _ActionButton(
                      icon: Icons.add_rounded,
                      label: 'Restock',
                      color: const Color(0xFF86EFAC),
                      onTap: _flying ? null : () => _applyTop(deck, -1),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 104),
      ],
    );
  }
}

/// The visual deck: the top card is interactive; the next three are stacked
/// behind it, scaled and dimmed, and spread apart as the top card is dragged.
class _CardDeck extends StatelessWidget {
  const _CardDeck({
    required this.deck,
    required this.order,
    required this.topIndex,
    required this.drag,
    required this.dragging,
    required this.flying,
    required this.flyDirection,
    required this.flyAnimation,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final List<ItemView> deck;
  final List<int> order;
  final int topIndex;
  final Offset drag;
  final bool dragging;
  final bool flying;
  final double flyDirection;
  final AnimationController flyAnimation;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = math.min(340.0, constraints.maxWidth);
        final usable = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 420.0;
        final cardHeight = math.max(280.0, usable - 44);
        final top = deck[topIndex];
        return Stack(
          alignment: Alignment.topCenter,
          clipBehavior: Clip.none,
          children: [
            // Cards behind the top one, furthest last.
            for (var q = math.min(3, order.length - 1); q >= 1; q--)
              _buildBackCard(context, deck[order[q]], q, maxWidth, cardHeight),
            // Top card, draggable.
            AnimatedBuilder(
              animation: flyAnimation,
              builder: (context, child) {
                if (!flying) return child!;
                final t = Aurora.fly.transform(flyAnimation.value);
                final offset = Offset(
                  flyDirection * _AuroraQuickLogScreenState._flyDistance * t,
                  -60 * t,
                );
                return Transform.translate(
                  offset: offset,
                  child: Transform.rotate(
                    angle: flyDirection * 30 * math.pi / 180 * t,
                    child: Opacity(opacity: 1 - t, child: child),
                  ),
                );
              },
              child: _buildTopCard(
                context,
                top,
                maxWidth,
                cardHeight,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBackCard(
    BuildContext context,
    ItemView item,
    int q,
    double maxWidth,
    double cardHeight,
  ) {
    final progress = dragging
        ? (drag.dx.abs() / 130).clamp(0.0, 1.0)
        : 0.0;
    final lift = q == 1 ? 14 * (1 - progress) : q * 14.0;
    final scale = (1 - q * .055) + (q == 1 ? .055 * progress : 0);
    return Positioned(
      top: lift,
      child: IgnorePointer(
        child: Opacity(
          opacity: q > 3 ? 0 : 1,
          child: Transform.scale(
            scale: scale,
            child: SizedBox(
              width: maxWidth,
              height: cardHeight,
              child: _CardFace(item: item),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopCard(
    BuildContext context,
    ItemView item,
    double maxWidth,
    double cardHeight,
  ) {
    final x = drag.dx;
    final y = drag.dy;
    // Right drag = use, left drag = restock — matches the shelf rows.
    final useStamp = (x / 90).clamp(0.0, 1.0);
    final restockStamp = (-x / 90).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => onDragStart(),
      onPanUpdate: (details) => onDragUpdate(details.delta),
      onPanEnd: (_) => onDragEnd(),
      onPanCancel: onDragEnd,
      child: Transform.translate(
        offset: Offset(x, y * .4),
        child: Transform.rotate(
          angle: x / 16 * math.pi / 180,
          child: SizedBox(
            width: maxWidth,
            height: cardHeight,
            child: Stack(
              children: [
                _CardFace(item: item),
                Positioned(
                  top: 128,
                  right: 18,
                  child: Opacity(
                    opacity: useStamp,
                    child: Transform.rotate(
                      angle: 14 * math.pi / 180,
                      child: const _Stamp(
                        label: 'USE',
                        color: Color(0xFFFB7185),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 128,
                  left: 18,
                  child: Opacity(
                    opacity: restockStamp,
                    child: Transform.rotate(
                      angle: -14 * math.pi / 180,
                      child: const _Stamp(
                        label: 'RESTOCK',
                        color: Color(0xFF4ADE80),
                      ),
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

class _CardFace extends StatelessWidget {
  const _CardFace({required this.item});

  final ItemView item;

  @override
  Widget build(BuildContext context) {
    final accent = AuroraShelfRow.accentFor(item.id);
    final metrics = item.metrics;
    final signal = metrics.signal;
    final signalColor = context.lab.forState(signal);
    final fill = metrics.fill.clamp(0.0, 1.0);

    return GlassCard(
      radius: 34,
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(34),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Colour band with the symbol tile.
            Container(
              height: 104,
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent,
                    Color.lerp(accent, const Color(0xFF1B1946), .55)!,
                  ],
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      _symbol(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 54,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      color: Colors.black.withValues(alpha: .35),
                    ),
                    child: Text(
                      switch (signal) {
                        StockSignal.fine => 'IN STOCK',
                        StockSignal.order => 'LOW',
                        StockSignal.empty => 'EMPTY',
                      },
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .6,
                        color: signal == StockSignal.fine
                            ? Colors.white
                            : signalColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 22, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 23,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle.isEmpty ? item.unit : item.subtitle,
                      style: TextStyle(
                        fontFamily: 'JetBrainsMono',
                        fontSize: 14,
                        color: Colors.white.withValues(alpha: .75),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                          width: 118,
                          height: 118,
                          child: CustomPaint(
                            painter: _CardRingPainter(
                              fraction: fill,
                              color: accent,
                            ),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    formatQuantity(item.quantity),
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 31,
                                      height: 1,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.unit,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                      color: Colors.white.withValues(alpha: .75),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        '${(fill * 100).round()}% full'
                        '${item.threshold > 0 ? ' · low below ${formatQuantity(item.threshold)} ${item.unit}' : ' · no order level'}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: .78),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _symbol(ItemView item) {
    final source = item.isChemical && item.subtitle.isNotEmpty
        ? item.subtitle
        : item.name;
    final letters = source.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.isEmpty) return '?';
    return letters.substring(0, math.min(2, letters.length));
  }
}

class _CardRingPainter extends CustomPainter {
  const _CardRingPainter({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 9;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..color = Colors.white.withValues(alpha: .14),
    );
    if (fraction <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_CardRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.color != color;
}

class _Stamp extends StatelessWidget {
  const _Stamp({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 4),
        color: Colors.black.withValues(alpha: .25),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.5,
          color: color,
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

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
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .08),
              border: Border.all(color: Colors.white.withValues(alpha: .17)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .25),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 28, color: color),
                const SizedBox(height: 1),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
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

class _QuickUndoToast extends StatelessWidget {
  const _QuickUndoToast({
    required this.log,
    required this.onUndo,
    required this.onDismiss,
  });

  final ConsumptionLog log;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isUse = log.action != InventoryAction.restock;
    return GestureDetector(
      onTap: onDismiss,
      child: GlassCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          Icon(
            isUse ? Icons.remove_rounded : Icons.add_rounded,
            size: 17,
            color: isUse ? context.lab.berry : context.lab.sage,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Logged ${formatQuantity(log.amount)} ${log.action.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13,
                color: Colors.white,
              ),
            ),
          ),
          TextButton(
            onPressed: onUndo,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 38),
            ),
            child: const Text('Undo'),
          ),
        ],
      ),
    ),
    );
  }
}
