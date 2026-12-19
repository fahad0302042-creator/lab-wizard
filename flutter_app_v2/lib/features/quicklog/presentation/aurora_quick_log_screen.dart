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
/// ## How it works
///
/// A small **deck of cards**, one item per card. You always see only the top
/// card; the two cards behind it are solid, darker copies that peek out under
/// the bottom edge like a real stack — nothing from a card underneath is ever
/// visible through the one on top.
///
/// * **Swipe the card right** (or tap the pink **Use** button) → logs use of
///   that item by one step and the card flies off to the right.
/// * **Swipe the card left** (or tap the green **Restock** button) → logs a
///   restock and the card flies off to the left.
/// * Drag a little and let go → the card snaps back to the middle.
/// * The stamp on the card (**USE** / **RESTOCK**) appears as you drag, so you
///   can always see which way the gesture is taking you before you let go.
///
/// One step is 10% of the item's original amount for chemicals (doubled for
/// restock, exactly as the shelf's +/− buttons do), and 1 piece for apparatus.
/// Every action goes through [InventoryProvider.applyAction], so it is queued
/// offline and can be undone from the toast under the deck.
///
/// The deck is ordered by urgency — empty items first, then low, then the rest
/// alphabetically — and capped at 10 cards so a 200-item shelf does not become
/// 200 swipes. The deck loops: after the last card it starts again.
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
    with TickerProviderStateMixin {
  static const _deckLimit = 10;
  static const _flyDistance = 460.0;
  static const _flingThreshold = 96.0;
  static const _cardHeight = 360.0;

  /// Height reserved at the bottom for the floating nav pill.
  static const _navReserve = 104.0;

  /// Card ids in display order; first is the top card. Kept stable across
  /// actions so a card that was just handled does not jump straight back on
  /// top just because its status changed.
  final List<String> _order = [];
  String? _orderKey;

  /// Top-card drag offset while the finger is down.
  Offset _drag = Offset.zero;
  bool _dragging = false;
  bool _flying = false;
  int _actions = 0;

  ConsumptionLog? _undo;
  String? _undoItemName;

  late final AnimationController _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );

  /// The value the top card snaps back to when a drag is not committed.
  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  Offset _snapFrom = Offset.zero;

  /// The direction of the current fly-out: 1 = use (right), -1 = restock.
  double _flyDirection = 1;

  @override
  void initState() {
    super.initState();
    // The snap-back is driven by _snap, so the deck has to rebuild each tick
    // for _shownDrag to move the card home.
    _snap.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _fly.dispose();
    _snap.dispose();
    super.dispose();
  }

  bool get _isBusy => _flying;

  /// Builds the visible deck from live state. Priority sort is empty → low →
  /// the rest, alphabetical, capped at [_deckLimit]; [_order] then decides
  /// which of those is on top. The order only resets when the *membership* of
  /// the deck changes (an item enters or leaves the top 10), never when a
  /// status changes — so after a card is handled it goes to the back of the
  /// stack instead of bouncing back on top.
  List<ItemView> _deck(InventoryState state) {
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

    final deck = all.take(_deckLimit).toList();

    final ids = deck.map((item) => item.id).toList();
    final key = ([...ids]..sort()).join('|');
    if (key != _orderKey) {
      _orderKey = key;
      _order
        ..clear()
        ..addAll(ids);
    } else {
      // Keep the relative order, drop ids that left the deck, append new ones.
      _order.removeWhere((id) => !ids.contains(id));
      for (final id in ids) {
        if (!_order.contains(id)) _order.add(id);
      }
    }

    final byId = {for (final item in deck) item.id: item};
    return [
      for (final id in _order)
        if (byId[id] != null) byId[id]!,
    ];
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

  double _fullReference(ItemView item) =>
      item.initialQuantity > 0
          ? math.max(item.initialQuantity, item.quantity)
          : double.infinity;

  Future<void> _applyTop(List<ItemView> deck, int direction) async {
    if (_isBusy || deck.isEmpty) return;
    final item = deck.first;
    final restock = direction < 0;
    final step = _stepFor(item, restock);

    if (!restock && item.quantity <= 0) {
      _toast('${item.name} is already empty');
      return;
    }
    if (restock && item.quantity >= _fullReference(item)) {
      _toast('${item.name} is already full');
      return;
    }

    final amount = restock ? step : math.min(step, item.quantity);

    // Snap the drag away before the flight starts, so a swipe commits from
    // where the finger let go rather than jumping back to the middle.
    _flyDirection = direction.toDouble();
    _dragging = false;
    _drag = Offset.zero;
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
        _undoItemName = item.name;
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
    _order.add(_order.removeAt(0));
  }

  void _toast(String message) {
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

  Future<void> _undoLast() async {
    final log = _undo;
    if (log == null) return;
    setState(() {
      _undo = null;
      _undoItemName = null;
    });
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

  void _onDragStart() {
    if (_flying) return;
    _snap.stop();
    setState(() {
      _dragging = true;
      _drag = Offset.zero;
    });
  }

  void _onDragUpdate(Offset delta) {
    if (_flying) return;
    final next = Offset(_drag.dx + delta.dx, _drag.dy + delta.dy);
    if (_drag.dx.abs() < 36 && next.dx.abs() >= 36) {
      HapticFeedback.selectionClick();
    }
    setState(() => _drag = next);
  }

  void _onDragEnd(List<ItemView> deck) {
    if (_flying) return;
    final dx = _drag.dx;
    if (dx.abs() > _flingThreshold) {
      _applyTop(deck, dx > 0 ? 1 : -1);
      return;
    }
    // Not far enough: animate the card back to the middle.
    _snapFrom = _drag;
    _dragging = false;
    if (LabMotion.reduced(context)) {
      setState(() => _drag = Offset.zero);
      return;
    }
    _snap.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _drag = Offset.zero);
    });
  }

  Offset get _shownDrag {
    if (!_snap.isAnimating) return _drag;
    final t = Aurora.spring.transform(_snap.value);
    return Offset(_snapFrom.dx * (1 - t), _snapFrom.dy * (1 - t));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryProvider);
    final deck = _deck(state);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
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
                    Text(
                      'logged',
                      style: context.label.copyWith(fontSize: 9.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // One-line instructions, so the gesture is never a guess.
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: const [
              _HintChip(
                icon: Icons.swipe_right_alt_rounded,
                label: 'Right = Use',
                color: Color(0xFFFB7185),
              ),
              _HintChip(
                icon: Icons.swipe_left_alt_rounded,
                label: 'Left = Restock',
                color: Color(0xFF4ADE80),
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
                          onPressed: () =>
                              widget.onOpenTab(HomeTab.chemicals),
                          child: const Text('Open chemicals'),
                        ),
                      ],
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    // Shrink the card a little on short screens; the ring and
                    // text scale with FittedBox, so nothing clips.
                    final height = math.min(
                      _cardHeight,
                      math.max(220.0, constraints.maxHeight - _navReserve - 6),
                    );
                    return Center(
                      child: _CardDeck(
                        deck: deck,
                        height: height,
                        drag: _shownDrag,
                        dragging: _dragging,
                        flying: _flying,
                        flyDirection: _flyDirection,
                        flyAnimation: _fly,
                        onDragStart: _onDragStart,
                        onDragUpdate: _onDragUpdate,
                        onDragEnd: () => _onDragEnd(deck),
                      ),
                    );
                  },
                ),
        ),
        SizedBox(
          height: 144,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_undo != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: _QuickUndoToast(
                    log: _undo!,
                    itemName: _undoItemName,
                    onUndo: _undoLast,
                    onDismiss: () => setState(() {
                      _undo = null;
                      _undoItemName = null;
                    }),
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
                      onTap: _flying || deck.isEmpty
                          ? null
                          : () => _applyTop(deck, 1),
                    ),
                    const SizedBox(width: 34),
                    _ActionButton(
                      icon: Icons.add_rounded,
                      label: 'Restock',
                      color: const Color(0xFF86EFAC),
                      onTap: _flying || deck.isEmpty
                          ? null
                          : () => _applyTop(deck, -1),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: _navReserve),
      ],
    );
  }
}

class _HintChip extends StatelessWidget {
  const _HintChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: color.withValues(alpha: .14),
        border: Border.all(color: color.withValues(alpha: .3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The visual deck: the top card is interactive; the next cards are stacked
/// *behind* it, scaled down and darkened so only their edges peek out.
class _CardDeck extends StatelessWidget {
  const _CardDeck({
    required this.deck,
    required this.height,
    required this.drag,
    required this.dragging,
    required this.flying,
    required this.flyDirection,
    required this.flyAnimation,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  /// Top card first, then the cards behind it.
  final List<ItemView> deck;

  /// The actual card height for this screen size.
  final double height;
  final Offset drag;
  final bool dragging;
  final bool flying;
  final double flyDirection;
  final AnimationController flyAnimation;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  static const _cardWidth = 320.0;

  @override
  Widget build(BuildContext context) {
    final width = math.min(
      _cardWidth,
      MediaQuery.sizeOf(context).width - 56,
    );
    final top = deck.first;
    return SizedBox(
      width: width,
      height: height + 24,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          // Cards behind the top one, furthest last. They are opaque dark
          // plates — not glass — so the card on top never shows their text.
          for (var q = math.min(3, deck.length - 1); q >= 1; q--)
            _buildBackCard(context, q, width),
          // Top card, draggable.
          AnimatedBuilder(
            animation: flyAnimation,
            builder: (context, child) {
              if (!flying) return child!;
              final t = Aurora.fly.transform(flyAnimation.value);
              final offset = Offset(
                flyDirection *
                    (_AuroraQuickLogScreenState._flyDistance + drag.dx) *
                    t,
                -50 * t,
              );
              return Transform.translate(
                offset: offset,
                child: Transform.rotate(
                  angle: flyDirection * 26 * math.pi / 180 * t,
                  child: Opacity(opacity: 1 - t, child: child),
                ),
              );
            },
            child: _buildTopCard(context, top, width),
          ),
        ],
      ),
    );
  }

  Widget _buildBackCard(BuildContext context, int q, double width) {
    final progress = dragging
        ? (drag.dx.abs() / 110).clamp(0.0, 1.0)
        : 0.0;
    // Each deeper card sits lower and is slightly smaller, like the stack in
    // the HTML mock-up: translateY(q * 14px) scale(1 - q * .055).
    final peel = q == 1 ? progress : 0.0;
    final translateY = 14.0 * q * (1 - peel);
    final scale = (1 - q * .055) + .055 * peel;
    final opacity = (1 - q * .10).clamp(0.0, 1.0);
    final radius = 34.0 * scale;

    return Positioned(
      top: 0,
      child: IgnorePointer(
        child: Transform.translate(
          offset: Offset(0, translateY),
          child: Transform.scale(
            scale: scale,
            child: Opacity(
              opacity: opacity,
              child: Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  // Solid dark plate, deliberately opaque: the top card is a
                  // glass card, and anything painted behind it would show
                  // through. A quiet gradient + hairline reads as "another
                  // card" without competing with the one in front.
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1C1A45), Color(0xFF12102E)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .10),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .35),
                      blurRadius: 22,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopCard(BuildContext context, ItemView item, double width) {
    final x = drag.dx;
    final y = drag.dy;
    // Right drag = use, left drag = restock — matches the shelf rows.
    final useStamp = (x / 80).clamp(0.0, 1.0);
    final restockStamp = (-x / 80).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => onDragStart(),
      onPanUpdate: (details) => onDragUpdate(details.delta),
      onPanEnd: (_) => onDragEnd(),
      onPanCancel: onDragEnd,
      child: Transform.translate(
        offset: Offset(x, y * .35),
        child: Transform.rotate(
          angle: x / 18 * math.pi / 180,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(34),
                    child: _CardFace(item: item),
                  ),
                ),
                Positioned(
                  top: height < 310 ? 140 : 122,
                  right: 18,
                  child: Opacity(
                    opacity: useStamp,
                    child: Transform.rotate(
                      angle: 12 * math.pi / 180,
                      child: const _Stamp(
                        label: 'USE',
                        color: Color(0xFFFB7185),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: height < 310 ? 140 : 122,
                  left: 18,
                  child: Opacity(
                    opacity: restockStamp,
                    child: Transform.rotate(
                      angle: -12 * math.pi / 180,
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 310;
        final bandHeight = compact ? 74.0 : 100.0;
        final ringSize = compact ? 88.0 : 112.0;
        // An opaque dark base with a tinted header band: the card's own
        // colours are solid enough that nothing behind it can bleed through.
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF171540), Color(0xFF0E0C26)],
            ),
            borderRadius: BorderRadius.circular(34),
            border: Border.all(color: Colors.white.withValues(alpha: .16)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .45),
                blurRadius: 34,
                offset: const Offset(0, 18),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Colour band with the symbol tile.
              Container(
                height: bandHeight,
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(33),
                  ),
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
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        _symbol(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: compact ? 38 : 52,
                          height: 1.05,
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
                  padding: EdgeInsets.fromLTRB(
                    22,
                    compact ? 8 : 14,
                    22,
                    compact ? 10 : 16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: compact ? 18 : 22,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle.isEmpty ? item.unit : item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 13,
                          color: Colors.white.withValues(alpha: .78),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: ringSize,
                              height: ringSize,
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
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: compact ? 25 : 30,
                                          height: 1,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                          fontFeatures: const [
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
                                          color: Colors.white.withValues(
                                            alpha: .78,
                                          ),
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
                      Text(
                        '${(fill * 100).round()}% full'
                        '${item.threshold > 0 ? ' · low below ${formatQuantity(item.threshold)} ${item.unit}' : ' · no order level'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: .80),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
        color: const Color(0xFF0E0C26).withValues(alpha: .72),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 26,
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
                  maxLines: 1,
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
    required this.itemName,
    required this.onUndo,
    required this.onDismiss,
  });

  final ConsumptionLog log;
  final String? itemName;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final isUse = log.action != InventoryAction.restock;
    final verb = switch (log.action) {
      InventoryAction.restock => 'Restocked',
      InventoryAction.consume => 'Used',
      InventoryAction.breakage => 'Broken',
    };
    final name = itemName == null ? '' : ' · $itemName';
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
                '$verb ${formatQuantity(log.amount)}$name',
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
