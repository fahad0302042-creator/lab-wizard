import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/home_tabs.dart';
import '../../../app/providers.dart';
import '../../../core/aurora_motion.dart';
import '../../../core/error_text.dart';
import '../../../core/motion.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/aurora_theme.dart';
import '../../../core/widgets/aurora.dart';
import '../../../core/widgets/aurora_sheet.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../shelf/presentation/aurora_shelf_row.dart';
import '../domain/last_use.dart';

/// Aurora Bento — Quick log, as an **apparatus bench**.
///
/// Chemicals already have their exact workflow (the Dial + the shelf's ± and
/// swipe-to-dial). Quick log is for the event that actually happens at the
/// bench: **a piece of glassware breaks**. Each card is one piece of apparatus
/// and a single swipe records exactly one piece — no amounts, no steps.
///
/// ## How it works
///
/// * **Swipe right** (or tap **Broke**) → stages a breakage of one piece;
///   **swipe left** (or tap **Back in**) → stages one piece returned to the
///   bench. A **BROKE** / **BACK IN** stamp fades in as you drag.
/// * **Swipe up** → the top card flies out and goes to the back of the stack,
///   so you can flick through the cards without logging anything.
/// * **Hold a card** → the bench behind blurs and the cards float as a 3D
///   globe: one card face at a time, drag left or right to turn it, and the
///   card you leave facing you comes to the top of the deck. Which cards are
///   on the bench is a **Settings → Quick log** setting and nowhere else.
/// * Staged entries collect in the round ledger ("This round — not saved
///   yet"); **Log round** commits them all with one Undo, and **Discard**
///   throws them away. Nothing is written before that.
///
/// The cards, the card count (1–9 pieces per swipe) and the bench membership
/// are all changed in Settings, never on this screen — the deck stays a clean
/// "break it and swipe" surface.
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

/// One staged line in the round. Not written until **Log round**.
class _StagedEntry {
  const _StagedEntry({
    required this.item,
    required this.action,
    required this.amount,
  });

  final ItemView item;
  final InventoryAction action;
  final double amount;
}

class _AuroraQuickLogScreenState extends ConsumerState<AuroraQuickLogScreen>
    with TickerProviderStateMixin {
  static const _benchLimit = 6;
  static const _cardHeight = 398.0;
  static const _navReserve = 104.0;

  /// Card ids currently on the deck; first is the top card.
  final List<String> _order = [];

  /// The bench in its canonical (chosen/Settings) order — what the dot row
  /// counts against, so the active dot does not jump when only the flick
  /// order rotates.
  List<String> _canonical = const [];
  String? _orderKey;

  /// The current round: staged entries in the order they were swiped.
  final List<_StagedEntry> _staged = [];

  /// The last committed round — powers the single Undo toast.
  List<ConsumptionLog> _undo = [];

  /// The Undo toast fades itself after a few seconds so the bottom of the
  /// screen is not pinned forever; tapping it early still dismisses it.
  Timer? _undoTimer;

  static const _undoLifetime = Duration(seconds: 8);

  void _setUndo(List<ConsumptionLog> logs) {
    _undoTimer?.cancel();
    if (logs.isEmpty) {
      if (mounted && _undo.isNotEmpty) setState(() => _undo = []);
      return;
    }
    if (mounted) setState(() => _undo = logs);
    _undoTimer = Timer(_undoLifetime, () {
      if (mounted && _undo.isNotEmpty) setState(() => _undo = []);
    });
  }

  /// Top-card drag offset while the finger is down.
  Offset _drag = Offset.zero;
  bool _dragging = false;
  bool _flying = false;

  /// The direction of the current fly-out: 1 = broke (right), -1 = back in
  /// (left), 2 = up (next card).
  double _flyDirection = 1;

  DateTime _now = DateTime.now();

  late final AnimationController _fly = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );

  late final AnimationController _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  Offset _snapFrom = Offset.zero;

  /// How far the bench has blurred behind the hold-to-browse globe (0 → 1).
  late final AnimationController _blur = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );

  @override
  void initState() {
    super.initState();
    _snap.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _undoTimer?.cancel();
    _fly.dispose();
    _snap.dispose();
    _blur.dispose();
    super.dispose();
  }

  bool get _isBusy => _flying;

  /// The bench: the pieces chosen in Settings (or, before anything is
  /// chosen, the first six pieces of apparatus, emptiest first). Always
  /// apparatus only — chemicals never appear here.
  List<ItemView> _bench(InventoryState state, List<String> chosen) {
    final all = state.apparatus.map(ItemView.fromApparatus).toList();
    final byId = {for (final item in all) item.id: item};

    // The bench membership is fixed by the preferences id list; items that
    // were removed from the shelf simply drop out. Until the user chooses,
    // seed it with the six most relevant pieces (empty/low first, then
    // alphabetical) so the screen is never empty on a fresh install.
    List<ItemView> picked;
    if (chosen.isEmpty) {
      final ranked = [...all]
        ..sort((a, b) {
          final ra = a.metrics.signal == StockSignal.empty
              ? 0
              : a.metrics.signal == StockSignal.order
              ? 1
              : 2;
          final rb = b.metrics.signal == StockSignal.empty
              ? 0
              : b.metrics.signal == StockSignal.order
              ? 1
              : 2;
          if (ra != rb) return ra.compareTo(rb);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      picked = ranked.take(_benchLimit).toList();
    } else {
      picked = [
        for (final id in chosen)
          if (byId[id] != null) byId[id]!,
      ].take(_benchLimit).toList();
    }

    final ids = picked.map((item) => item.id).toList();
    final key = ids.join('|');
    if (key != _orderKey) {
      _orderKey = key;
      _canonical = [...ids];
      _order
        ..removeWhere((id) => !ids.contains(id))
        ..addAll(ids.where((id) => !_order.contains(id)));
    }

    // _order is the user's flick order; it persists across a round.
    final ordered = [
      for (final id in _order)
        if (byId[id] != null) byId[id]!,
    ];
    return ordered.isEmpty ? picked : ordered;
  }

  double _fullReference(ItemView item) =>
      item.initialQuantity > 0 ? math.max(item.initialQuantity, item.quantity) : double.infinity;

  /// How much remains after the current round is accounted for.
  double _remaining(ItemView item) {
    var quantity = item.quantity;
    for (final entry in _staged) {
      if (entry.item.id != item.id) continue;
      quantity += entry.action == InventoryAction.restock
          ? entry.amount
          : -entry.amount;
    }
    return quantity < 0 ? 0 : quantity;
  }

  _StagedEntry? _stagedFor(String id) {
    for (final entry in _staged) {
      if (entry.item.id == id) return entry;
    }
    return null;
  }

  double _stepFor(ItemView item) {
    final pieces = ref.read(preferencesProvider).quickLogPieces;
    return pieces.clamp(1, 9).toDouble();
  }

  /// Stages a breakage (right swipe / Broke) or a return (left swipe / Back
  /// in) for the top card, then sends the card to the back of the stack.
  Future<void> _stage(int direction, List<ItemView> deck) async {
    if (_isBusy || deck.isEmpty) return;
    final item = deck.first;
    final restock = direction < 0;

    final remaining = _remaining(item);
    if (!restock && remaining <= 0) {
      _refuse('${item.name} is already out');
      return;
    }
    if (restock && remaining >= _fullReference(item)) {
      _refuse('${item.name} is already full');
      return;
    }

    final step = _stepFor(item);
    final amount = restock ? step : math.min(step, remaining);

    _flyDirection = direction.toDouble();
    _dragging = false;
    _drag = Offset.zero;

    final action = restock
        ? InventoryAction.restock
        : InventoryAction.breakage;
    final existing = _staged.indexWhere((e) => e.item.id == item.id);
    final entry = _StagedEntry(item: item, action: action, amount: amount);
    setState(() {
      if (existing >= 0) {
        _staged[existing] = entry;
      } else {
        _staged.add(entry);
      }
    });

    HapticFeedback.mediumImpact();
    ref.read(soundServiceProvider).play(
      restock ? LabSound.backIn : LabSound.broke,
    );
    _toast(
      '${restock ? 'Back in' : 'Broke'} ${formatQuantity(amount)} '
      '${item.unit} · ${item.name} — tap Log round to save',
      accent: restock ? const Color(0xFF4ADE80) : const Color(0xFFFB7185),
    );

    if (LabMotion.reduced(context)) {
      setState(() => _flying = true);
      _rotateTop();
      if (mounted) setState(() => _flying = false);
      return;
    }
    setState(() => _flying = true);
    await _fly.forward(from: 0);
    _fly.value = 0;
    _rotateTop();
    if (mounted) setState(() => _flying = false);
  }

  /// Swipe up: show the next card without logging anything.
  Future<void> _nextCard() async {
    if (_isBusy || _order.length < 2) return;
    _flyDirection = 2;
    _dragging = false;
    _drag = Offset.zero;
    HapticFeedback.selectionClick();
    ref.read(soundServiceProvider).play(LabSound.tick);
    if (LabMotion.reduced(context)) {
      _rotateTop();
      return;
    }
    setState(() => _flying = true);
    await _fly.forward(from: 0);
    _fly.value = 0;
    _rotateTop();
    if (mounted) setState(() => _flying = false);
  }

  Future<void> _commitRound() async {
    if (_staged.isEmpty || _isBusy) return;
    final entries = [
      for (final entry in _staged)
        (
          itemId: entry.item.id,
          itemType: entry.item.kind,
          action: entry.action,
          amount: entry.amount,
          note: 'Quick round',
          date: DateTime.now(),
        ),
    ];
    final count = entries.length;
    setState(() => _flying = true);
    try {
      final result = await ref
          .read(inventoryProvider.notifier)
          .applyRound(entries);
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      ref.read(soundServiceProvider).play(
        result.failures.isEmpty ? LabSound.saved : LabSound.error,
      );
      setState(() {
        _staged.clear();
        _flying = false;
        _now = DateTime.now();
      });
      _setUndo(result.logs);
      if (result.failures.isEmpty) {
        _toast(
          'Logged $count item${count == 1 ? '' : 's'} — saved',
          accent: const Color(0xFF34D399),
        );
      } else {
        _toast(
          '${result.logs.length} of $count saved; ${result.failures.length} '
          'could not be logged. ${result.failures.first}',
          accent: const Color(0xFFFBBF24),
        );
      }
    } catch (error) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      ref.read(soundServiceProvider).play(LabSound.error);
      setState(() => _flying = false);
      _toast(friendlyError(error));
    }
  }

  Future<void> _undoRound() async {
    final logs = _undo;
    if (logs.isEmpty) return;
    _setUndo(const []);
    HapticFeedback.mediumImpact();
    try {
      for (final log in logs.reversed) {
        await ref.read(inventoryProvider.notifier).undoAction(log);
      }
      if (mounted) {
        ref.read(soundServiceProvider).play(LabSound.undo);
        _toast('Round undone — nothing saved', accent: const Color(0xFFB4B2D8));
      }
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  void _unstage(int index) {
    if (index < 0 || index >= _staged.length) return;
    HapticFeedback.selectionClick();
    ref.read(soundServiceProvider).play(LabSound.tick);
    setState(() => _staged.removeAt(index));
  }

  void _discardRound() {
    if (_staged.isEmpty) return;
    HapticFeedback.selectionClick();
    ref.read(soundServiceProvider).play(LabSound.undo);
    setState(_staged.clear);
    _toast('Round cleared — nothing was saved', accent: const Color(0xFFB4B2D8));
  }

  void _rotateTop() {
    if (_order.isEmpty) return;
    _order.add(_order.removeAt(0));
  }

  /// A refused action: the same buzz as an error, and the reason on screen.
  /// Sound-wise this is the one moment the user needs to hear "no".
  void _refuse(String message) {
    HapticFeedback.heavyImpact();
    ref.read(soundServiceProvider).play(LabSound.error);
    _toast(message, accent: const Color(0xFFFB7185));
  }

  void _toast(String message, {Color accent = const Color(0xFFA78BFA)}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 2200),
          content: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent),
              ),
              const SizedBox(width: 9),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      );
  }

  // ---- hold a card: browse the bench as a globe --------------------------

  /// Long-press: the bench softens behind a 3D carousel of its cards — one
  /// card face at a time, the rest only as floating plates around the globe.
  /// Drag left or right to turn it; the card left facing you becomes the top
  /// card of the deck again. This only changes the order you browse in:
  /// *which* cards are on the bench is a Settings setting, never set here.
  Future<void> _openGlobe(List<ItemView> bench) async {
    if (_isBusy || bench.isEmpty) return;
    HapticFeedback.mediumImpact();
    ref.read(soundServiceProvider).play(LabSound.tick);
    if (!LabMotion.reduced(context)) {
      await _blur.forward(from: 0);
    }
    if (!mounted) return;
    final picked = await showAuroraSheet<String>(
      context: context,
      // The sheet is not dragged shut: every drag on it is a turn of the globe.
      enableDrag: false,
      builder: (_) => _BenchGlobe(
        items: bench,
        accentFor: AuroraShelfRow.accentFor,
        onTick: () => ref.read(soundServiceProvider).play(LabSound.tick),
      ),
    );
    if (mounted) {
      if (LabMotion.reduced(context)) {
        _blur.value = 0;
      } else {
        await _blur.reverse();
      }
    }
    if (picked == null || !mounted) return;
    // Bring the browsed card back to the top of the deck.
    final index = bench.indexWhere((item) => item.id == picked);
    if (index <= 0) return;
    setState(() {
      final id = bench[index].id;
      _order
        ..remove(id)
        ..insert(0, id);
    });
  }

  // ---- drag ------------------------------------------------------------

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
    final dy = _drag.dy;
    // Up first: a vertical flick is "next card", never a breakage.
    if (dy < -72 && dx.abs() < 72) {
      _nextCard();
      return;
    }
    if (dx.abs() > 96) {
      _stage(dx > 0 ? 1 : -1, deck);
      return;
    }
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
    final preferences = ref.watch(preferencesProvider);
    final bench = _bench(state, preferences.quickLogIds);
    final top = bench.isEmpty ? null : bench.first;

    return AnimatedBuilder(
      animation: _blur,
      builder: (context, child) {
        // Hold-to-browse: the whole bench softens behind the globe, the same
        // "the screen recedes" moment the preview shows.
        if (_blur.value == 0) return child!;
        final sigma = 12 * _blur.value;
        return ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: child,
        );
      },
      child: Column(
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
                    Text('Quick log · apparatus', style: context.auroraEyebrow),
                    const SizedBox(height: 2),
                    Text('Your bench round', style: context.auroraTitle),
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
                    Text(
                      '${_staged.length}',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 22,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'in round',
                      style: context.label.copyWith(fontSize: LabType.micro),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // One-line instructions, so neither gesture is a guess.
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: const [
              _HintChip(
                icon: Icons.swipe_right_alt_rounded,
                label: 'Right = Broke',
                color: Color(0xFFFB7185),
              ),
              _HintChip(
                icon: Icons.swipe_left_alt_rounded,
                label: 'Left = Back in',
                color: Color(0xFF4ADE80),
              ),
              _HintChip(
                icon: Icons.swipe_up_alt_rounded,
                label: 'Up = Next',
                color: Color(0xFFA78BFA),
              ),
            ],
          ),
        ),
        if (_staged.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _RoundLedger(entries: _staged, onRemove: _unstage),
          ),
        Expanded(
          child: bench.isEmpty
              ? _EmptyBench(
                  onOpenTab: widget.onOpenTab,
                  shelfHasApparatus: state.apparatus.isNotEmpty,
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    // The card always lays out at its full design height and
                    // is scaled down when the screen is shorter (a small
                    // phone, a keyboard, the ledger open) — never squeezed
                    // into an overflowing column.
                    final width = math.min(
                      _CardDeck._cardWidth,
                      MediaQuery.sizeOf(context).width - 40,
                    );
                    return Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: width,
                          height: _cardHeight + 24,
                          child: _CardDeck(
                            deck: bench,
                            height: _cardHeight,
                            drag: _shownDrag,
                            dragging: _dragging,
                            flying: _flying,
                            flyDirection: _flyDirection,
                            flyAnimation: _fly,
                            lastUseOf: (id) => LastUse.forItem(state.logs, id),
                            now: _now,
                            stagedFor: _stagedFor,
                            remainingFor: _remaining,
                            onHold: () => _openGlobe(bench),
                            onDragStart: _onDragStart,
                            onDragUpdate: _onDragUpdate,
                            onDragEnd: () => _onDragEnd(bench),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (bench.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: _DeckDots(
              count: bench.length,
              active: math.max(0, _canonical.indexOf(bench.first.id)),
            ),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _ActionButton(
                      icon: Icons.remove_rounded,
                      label: 'Broke',
                      amountLabel: top == null ? '—' : '− ${_piecesLabel(top)}',
                      color: const Color(0xFFFDA4AF),
                      onTap: _flying || top == null || _remaining(top) <= 0
                          ? null
                          : () => _stage(1, bench),
                    ),
                    const SizedBox(width: 30),
                    _ActionButton(
                      icon: Icons.add_rounded,
                      label: 'Back in',
                      amountLabel: top == null ? '—' : '+ ${_piecesLabel(top)}',
                      color: const Color(0xFF86EFAC),
                      onTap:
                          _flying ||
                              top == null ||
                              _remaining(top) >= _fullReference(top)
                          ? null
                          : () => _stage(-1, bench),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _CommitButton(
                        label: 'Discard',
                        icon: Icons.close_rounded,
                        primary: false,
                        onTap: _staged.isEmpty || _flying ? null : _discardRound,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: _CommitButton(
                        label: _staged.isEmpty
                            ? 'Log round'
                            : 'Log round (${_staged.length})',
                        icon: Icons.check_rounded,
                        primary: true,
                        busy: _flying && _staged.isNotEmpty,
                        onTap:
                            _staged.isEmpty || _flying ? null : _commitRound,
                      ),
                    ),
                  ],
                ),
                if (_undo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _RoundUndoToast(
                      count: _undo.length,
                      onUndo: _undoRound,
                      onDismiss: () => _setUndo(const []),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: _navReserve),
      ],
      ),
    );
  }

  String _piecesLabel(ItemView item) {
    final step = _stepFor(item);
    return '${formatQuantity(step)} pcs';
  }
}

/// One small dot per card on the bench; the lit one is the card in front.
/// Without it, swipe-up is a guess and there is no way to tell that every
/// piece has been seen.
class _DeckDots extends StatelessWidget {
  const _DeckDots({required this.count, required this.active});

  final int count;
  final int active;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Card ${active + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: LabMotion.of(
                context,
                const Duration(milliseconds: 260),
              ),
              curve: Aurora.navPill,
              width: i == active ? 18 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: i == active
                    ? const Color(0xFFA78BFA)
                    : Colors.white.withValues(alpha: .24),
              ),
            ),
        ],
      ),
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

class _EmptyBench extends StatelessWidget {
  const _EmptyBench({
    required this.onOpenTab,
    required this.shelfHasApparatus,
  });

  final ValueChanged<HomeTab> onOpenTab;

  /// True when apparatus exists but none of the chosen cards do — the bench
  /// has to be re-picked in Settings, from the shelf's live apparatus list.
  final bool shelfHasApparatus;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              shelfHasApparatus
                  ? 'Your cards left the shelf'
                  : 'No apparatus on the shelf yet',
              style: context.aside.copyWith(fontSize: 17),
            ),
            const SizedBox(height: 6),
            Text(
              shelfHasApparatus
                  ? 'The pieces you picked are no longer here. Pick new cards in '
                        'Settings → Quick log.'
                  : 'Add a piece of apparatus and it can sit on the bench.',
              textAlign: TextAlign.center,
              style: context.label,
            ),
            const SizedBox(height: 12),
            if (shelfHasApparatus)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('Open Settings'),
              )
            else
              OutlinedButton(
                onPressed: () => onOpenTab(HomeTab.apparatus),
                child: const Text('Open apparatus'),
              ),
          ],
        ),
      ),
    );
  }
}

/// The current round in one compact card: every staged entry with a tap-to-
/// remove cross, so a wrong swipe never needs a dialog.
class _RoundLedger extends StatelessWidget {
  const _RoundLedger({required this.entries, required this.onRemove});

  final List<_StagedEntry> entries;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'This round — not saved yet',
                  style: context.label.copyWith(
                    fontSize: 10,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${entries.length} item${entries.length == 1 ? '' : 's'}',
                style: context.label.copyWith(
                  fontSize: 10,
                  color: const Color(0xFFA78BFA),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 88),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < entries.length; i++)
                    _LedgerRow(entry: entries[i], onRemove: () => onRemove(i)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow({required this.entry, required this.onRemove});

  final _StagedEntry entry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final restock = entry.action == InventoryAction.restock;
    final color = restock ? const Color(0xFF4ADE80) : const Color(0xFFFB7185);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${restock ? 'Back in' : 'Broke'} ${entry.item.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13,
                color: Colors.white,
              ),
            ),
          ),
          Text(
            '${restock ? '+' : '−'} ${formatQuantity(entry.amount)} pcs',
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          Semantics(
            button: true,
            label: 'Remove ${entry.item.name} from the round',
            child: GestureDetector(
              onTap: onRemove,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.fromLTRB(8, 2, 4, 2),
                child: Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: Color(0xFFB4B2D8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The visual deck: the top card is interactive; the next three are stacked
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
    required this.lastUseOf,
    required this.now,
    required this.stagedFor,
    required this.remainingFor,
    required this.onHold,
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
  final LastUse? Function(String id) lastUseOf;
  final DateTime now;
  final _StagedEntry? Function(String id) stagedFor;
  final double Function(ItemView item) remainingFor;

  /// Long-press: open the 3D globe browser over the blurred page.
  final VoidCallback onHold;
  final VoidCallback onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;

  static const _cardWidth = 340.0;

  @override
  Widget build(BuildContext context) {
    final width = math.min(_cardWidth, MediaQuery.sizeOf(context).width - 40);
    final top = deck.first;
    return SizedBox(
      width: width,
      height: height + 24,
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: [
          for (var q = math.min(3, deck.length - 1); q >= 1; q--)
            _buildBackCard(q, width),
          AnimatedBuilder(
            animation: flyAnimation,
            builder: (context, child) {
              if (!flying) return child!;
              final t = Aurora.fly.transform(flyAnimation.value);
              if (flyDirection == 2) {
                // Swipe up: the card flies out the top, next one rises.
                return Transform.translate(
                  offset: Offset(0, -520 * t),
                  child: Transform.scale(
                    scale: 1 - .06 * t,
                    child: Opacity(opacity: 1 - t, child: child),
                  ),
                );
              }
              final offset = Offset(
                flyDirection * (460.0 + drag.dx) * t,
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

  Widget _buildBackCard(int q, double width) {
    final progress = dragging ? (drag.dx.abs() / 110).clamp(0.0, 1.0) : 0.0;
    // Up-drag peels the next card forward, same as a horizontal drag: the
    // stack should always respond to the thumb.
    final upProgress = dragging
        ? ((-drag.dy) / 90).clamp(0.0, 1.0) * .6
        : 0.0;
    final peel = q == 1 ? math.max(progress, upProgress) : 0.0;
    final translateY = 14.0 * q * (1 - peel);
    final scale = (1 - q * .055) + .055 * peel;
    final opacity = (1 - q * .10).clamp(0.0, 1.0);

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
                  borderRadius: BorderRadius.circular(34 * scale),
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
    // Right drag = broke, left drag = back in — matches the shelf rows.
    final brokeStamp = (x / 86).clamp(0.0, 1.0);
    final backStamp = (-x / 86).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onHold,
      onPanStart: (_) => onDragStart(),
      onPanUpdate: (details) => onDragUpdate(details.delta),
      onPanEnd: (_) => onDragEnd(),
      onPanCancel: onDragEnd,
      child: Transform.translate(
        offset: Offset(x, y * .45),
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
                    child: _CardFace(
                      item: item,
                      remaining: remainingFor(item),
                      lastUse: lastUseOf(item.id),
                      now: now,
                      staged: stagedFor(item.id) != null,
                    ),
                  ),
                ),
                Positioned(
                  top: height < 310 ? 140 : 128,
                  right: 16,
                  child: Opacity(
                    opacity: brokeStamp,
                    child: Transform.rotate(
                      angle: 12 * math.pi / 180,
                      child: const _Stamp(
                        label: 'BROKE',
                        color: Color(0xFFFB7185),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: height < 310 ? 140 : 128,
                  left: 16,
                  child: Opacity(
                    opacity: backStamp,
                    child: Transform.rotate(
                      angle: -12 * math.pi / 180,
                      child: const _Stamp(
                        label: 'BACK IN',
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
  const _CardFace({
    required this.item,
    required this.remaining,
    required this.lastUse,
    required this.now,
    required this.staged,
  });

  final ItemView item;
  final double remaining;
  final LastUse? lastUse;
  final DateTime now;
  final bool staged;

  @override
  Widget build(BuildContext context) {
    final accent = AuroraShelfRow.accentFor(item.id);
    final signal = item.metrics.signal;
    final signalColor = context.lab.forState(signal);
    final full = item.initialQuantity > 0
        ? math.max(item.initialQuantity, item.quantity)
        : 0.0;
    final fill = full > 0 ? (remaining / full).clamp(0.0, 1.0) : (remaining > 0 ? 1.0 : 0.0);

    // The top band is the card's identity: the symbol and the state chip are
    // white text on the accent. The raw palette accents are too light for
    // white (amber/yellow/cyan sit near 1.5–2.1:1), so the band blends the
    // accent ~45% into the ink base: every accent clears 4.9:1 for white text
    // while the card still reads as that colour.
    const bandInk = Color(0xFF08071C);
    final bandStart = Color.lerp(accent, bandInk, .45)!;
    final bandEnd = Color.lerp(bandStart, const Color(0xFF1B1946), .55)!;

    return LayoutBuilder(
      builder: (context, constraints) {
        // The deck scales the whole card to fit, so the face always has its
        // full design height here; `compact` only covers a very short card.
        final compact = constraints.maxHeight < 360;
        final bandHeight = compact ? 80.0 : 100.0;
        final ringSize = compact
            ? math.max(
                52.0,
                math.min(
                  100.0,
                  constraints.maxHeight - bandHeight - 150,
                ),
              )
            : 118.0;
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
              Container(
                height: bandHeight,
                padding: const EdgeInsets.fromLTRB(18, 10, 14, 10),
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(33),
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [bandStart, bandEnd],
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              _symbol(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: compact ? 38 : 48,
                                height: 1.05,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (staged) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                // .5, not .35: the berry OUT word measured
                                // 3.3:1 on the amber band at .35; darkening
                                // the chip to .5 clears 4.3:1 on every accent.
                                color: Colors.black.withValues(alpha: .5),
                              ),
                              // Violet on the dark chip measured as low as
                              // 3.3:1 over the amber/green bands; white clears
                              // 8.9:1 on every accent.
                              child: const Text(
                                'IN ROUND',
                                style: TextStyle(
                                  fontFamily: 'JetBrainsMono',
                                  fontSize: LabType.micro,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: .6,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        // Same .5 as the IN ROUND chip: the state word
                        // ("LOW"/"OUT") must clear 4.5:1 over every accent.
                        color: Colors.black.withValues(alpha: .5),
                      ),
                      child: Text(
                        switch (signal) {
                          StockSignal.fine => 'ON BENCH',
                          StockSignal.order => 'LOW',
                          StockSignal.empty => 'OUT',
                        },
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 10.5,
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
                    20,
                    compact ? 8 : 12,
                    20,
                    compact ? 8 : 12,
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
                          fontSize: compact ? 18 : 21,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        item.subtitle.isEmpty ? 'apparatus' : item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 12.5,
                          color: Colors.white.withValues(alpha: .78),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 13,
                            color: Colors.white.withValues(alpha: .6),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              lastUse == null
                                  ? 'Never broken'
                                  : lastUse!.action == InventoryAction.restock
                                  ? 'Last restocked ${lastUse!.ago(now)}'
                                  : 'Last broken ${lastUse!.ago(now)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: .7),
                              ),
                            ),
                          ),
                        ],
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
                                        formatQuantity(remaining),
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: compact ? 25 : 32,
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
                                        'pcs',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 11.5,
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
                        '${formatQuantity(remaining)} of '
                        '${formatQuantity(full > 0 ? full : item.quantity)} '
                        'on the bench'
                        '${item.threshold > 0 ? ' · low below ${formatQuantity(item.threshold)}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: .78),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'hold to browse cards',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'JetBrainsMono',
                          fontSize: 10,
                          letterSpacing: .4,
                          color: Colors.white.withValues(alpha: .45),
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
    final source = item.name;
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

/// The hold-to-browse globe: the bench cards on the surface of a turning
/// sphere. Only the card facing you shows its face; its neighbours are
/// text-free plates — edges and back-glow, nothing readable — so a glimpse of
/// the next card never looks like the front one.
///
/// Drag left or right to turn the globe one card per turn. The card left
/// facing you is returned to the caller, which brings it to the top of the
/// deck, so browsing is also "put this piece in front". Under Reduce motion
/// the globe does not spin: a drag or a tap on a neighbour swaps instantly.
class _BenchGlobe extends StatefulWidget {
  const _BenchGlobe({
    required this.items,
    required this.accentFor,
    required this.onTick,
  });

  final List<ItemView> items;
  final Color Function(String id) accentFor;

  /// The screen's tick sound, played once per card the globe turns past.
  final VoidCallback onTick;

  @override
  State<_BenchGlobe> createState() => _BenchGlobeState();
}

class _BenchGlobeState extends State<_BenchGlobe>
    with SingleTickerProviderStateMixin {
  /// How many cards the globe has turned from its starting position.
  /// Fractional while a turn is settling.
  double _turn = 0;

  /// Where a drag began, in turns — so a drag across the card is one step.
  double _turnAtStart = 0;
  bool _settling = false;

  /// One step: the time it takes to turn one card to the front.
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  double _from = 0;
  double _to = 0;

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  int get _count => widget.items.length;

  /// The front card's index, wrapped to 0..count-1.
  int get _front => _mod(_turn);

  int _mod(double value) {
    final whole = value.round();
    return ((whole % _count) + _count) % _count;
  }

  void _settleTo(double target) {
    _from = _turn;
    _to = target;
    _settling = true;
    _spin.forward(from: 0).whenComplete(() {
      if (mounted) {
        setState(() {
          _turn = _to;
          _settling = false;
        });
      }
    });
  }

  /// Turn one card in [direction] (+1 = next, −1 = previous).
  void _stepBy(int direction) {
    if (_count < 2 || _settling) return;
    HapticFeedback.selectionClick();
    widget.onTick();
    if (LabMotion.reduced(context)) {
      setState(() => _turn = (_turn + direction).roundToDouble());
      return;
    }
    _settleTo(_turn.roundToDouble() + direction);
  }

  void _onDragStart(DragStartDetails details) {
    if (_settling) return;
    _turnAtStart = _turn;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_settling || _count < 2) return;
    // A card's face is ~84 % of the screen wide; that much finger travel
    // turns the globe by one card. Dragging left (negative dx) advances.
    final width = MediaQuery.sizeOf(context).width;
    final next = _turnAtStart - details.localPosition.dx / (width * .84);
    final step = next.round();
    if (step != _turn.round()) {
      HapticFeedback.selectionClick();
      widget.onTick();
    }
    setState(() => _turn = next);
  }

  void _onDragEnd(DragEndDetails details) {
    if (_settling || _count < 2) return;
    // Snap to the nearest card, or one further in the direction of a flick.
    final velocity = details.primaryVelocity ?? 0;
    final nearest = _turn.roundToDouble();
    if (velocity.abs() > 240) {
      _settleTo(nearest + (velocity < 0 ? 1 : -1));
      return;
    }
    if ((_turn - nearest).abs() < .18) {
      if (_turn != nearest) {
        if (LabMotion.reduced(context)) {
          setState(() => _turn = nearest);
        } else {
          _settleTo(nearest);
        }
      }
      return;
    }
    final ahead = (_turn - nearest) > 0 ? nearest + 1 : nearest - 1;
    if (LabMotion.reduced(context)) {
      setState(() => _turn = ahead.toDouble());
    } else {
      _settleTo(ahead.toDouble());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: auroraSheetDecoration,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .3),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
            Text(
              'Browse the bench',
              style: context.auroraTitle.copyWith(fontSize: 22),
            ),
            const SizedBox(height: 2),
            Text(
              'Drag left or right to turn the globe. Put the card facing you '
              'on top. Which cards are on the bench is set in Settings → '
              'Quick log.',
              style: context.aside.copyWith(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 356,
              child: AnimatedBuilder(
                animation: _spin,
                builder: (context, _) {
                  final t = _settling
                      ? Aurora.settle.transform(_spin.value)
                      : 1.0;
                  final shown = _settling
                      ? _from + (_to - _from) * t
                      : _turn;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: _onDragStart,
                    onHorizontalDragUpdate: _onDragUpdate,
                    onHorizontalDragEnd: _onDragEnd,
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: _cards(context, shown),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 4),
            // Screen readers step the globe without a drag gesture.
            Semantics(
              label: 'Card ${_front + 1} of $_count, ${widget.items[_front].name}',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _GlobeArrow(
                    icon: Icons.chevron_left_rounded,
                    label: 'Previous card',
                    onTap: _count > 1 ? () => _stepBy(-1) : null,
                  ),
                  const SizedBox(width: 6),
                  for (var i = 0; i < _count; i++)
                    AnimatedContainer(
                      duration: LabMotion.of(
                        context,
                        const Duration(milliseconds: 260),
                      ),
                      curve: Aurora.navPill,
                      width: i == _front ? 18 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        color: i == _front
                            ? const Color(0xFFA78BFA)
                            : Colors.white.withValues(alpha: .24),
                      ),
                    ),
                  const SizedBox(width: 6),
                  _GlobeArrow(
                    icon: Icons.chevron_right_rounded,
                    label: 'Next card',
                    onTap: _count > 1 ? () => _stepBy(1) : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _CommitButton(
                    label: 'Close',
                    icon: Icons.close_rounded,
                    primary: false,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: _CommitButton(
                    label: 'Put ${widget.items[_front].name} on top',
                    icon: Icons.vertical_align_top_rounded,
                    primary: true,
                    onTap: () =>
                        Navigator.of(context).pop(widget.items[_front].id),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _cards(BuildContext context, double shown) {
    final front = _mod(shown);
    final glow = widget.accentFor(widget.items[front].id);
    final widgets = <Widget>[];

    // How far a card at [offset] positions from the front sits round the
    // globe, in −.5..+.5 turns.
    double deltaFor(int offset) {
      var delta = (offset - shown) % _count;
      if (delta > _count / 2) delta -= _count;
      if (delta < -_count / 2) delta += _count;
      return delta;
    }

    // The planet the cards sit on: a soft disc of light behind the plates so
    // the ring reads as a sphere rather than a row of cards.
    widgets.add(
      IgnorePointer(
        child: Container(
          width: 300,
          height: 300,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                glow.withValues(alpha: .24),
                glow.withValues(alpha: .07),
                Colors.transparent,
              ],
              stops: const [0, .55, 1],
            ),
          ),
        ),
      ),
    );

    // Plates first (farthest behind), then the front face on top. A plate is
    // drawn for every card up to half a turn away, and its turn is capped at
    // 78° so it stays a visible sliver instead of vanishing edge-on at the
    // crossover — the globe never flashes empty mid-turn.
    final plates = <(double, int)>[];
    for (var offset = 0; offset < _count; offset++) {
      final delta = deltaFor(offset);
      if (delta.abs() < .20) continue; // the front card draws its own face
      if (delta.abs() > .5) continue; // behind the globe: not drawn at all
      plates.add((delta.abs(), offset));
    }
    plates.sort((a, b) => b.$1.compareTo(a.$1));
    for (final (_, offset) in plates) {
      final delta = deltaFor(offset);
      final index = (front + offset) % _count;
      final rad = delta * math.pi * .86; // ±.5 turns → ±77°, never edge-on
      final depth = math.cos(rad * .96); // 1 facing, ~.2 at the crossover
      final scale = .72 + .24 * depth.clamp(0.0, 1.0);
      final x = math.sin(rad) * 168;
      widgets.add(
        Positioned(
          child: IgnorePointer(
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, .0012)
                ..translateByDouble(x, 8 * (1 - depth), 0, 1)
                ..rotateY(rad)
                ..scaleByDouble(scale, scale, 1, 1),
              child: _GlobePlate(
                width: 250,
                height: 330,
                accent: widget.accentFor(widget.items[index].id),
                opacity: (.42 * depth).clamp(.14, .42),
              ),
            ),
          ),
        ),
      );
    }

    // The front card: the only one with a face, full strength while it is
    // within a third of a turn of centre, then fading out by the crossover.
    final offCentre = deltaFor(0).abs();
    final facing = ((.5 - offCentre) / .2).clamp(0.0, 1.0);
    final faceRad = deltaFor(0) * math.pi * .92;
    widgets.add(
      Positioned(
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .0012)
            ..rotateY(faceRad),
          child: Opacity(
            opacity: facing.clamp(0.0, 1.0),
            child: Container(
              width: 250,
              height: 330,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                color: const Color(0xFF171540),
                border: Border.all(color: Colors.white.withValues(alpha: .16)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .45),
                    blurRadius: 30,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: _GlobeFace(item: widget.items[front], accent: glow),
              ),
            ),
          ),
        ),
      ),
    );
    return widgets;
  }
}

/// A small round arrow either side of the globe's dots: a second way to turn
/// the globe for anyone who prefers a tap to a drag.
class _GlobeArrow extends StatelessWidget {
  const _GlobeArrow({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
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
          duration: const Duration(milliseconds: 180),
          opacity: enabled ? 1 : .3,
          child: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .10),
              border: Border.all(color: Colors.white.withValues(alpha: .18)),
            ),
            child: Icon(icon, size: 20, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// A neighbour card on the globe: only its plate and the glow of its accent.
/// Nothing readable is drawn on it — a card behind the front one must never
/// be mistaken for the front one.
class _GlobePlate extends StatelessWidget {
  const _GlobePlate({
    required this.width,
    required this.height,
    required this.accent,
    required this.opacity,
  });

  final double width;
  final double height;
  final Color accent;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(accent, const Color(0xFF1C1A45), .72)!,
              const Color(0xFF12102E),
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: .12)),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: .25),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
      ),
    );
  }
}

/// The front card's face on the globe: the same identity a bench card shows,
/// at a size that fits inside the sheet.
class _GlobeFace extends StatelessWidget {
  const _GlobeFace({required this.item, required this.accent});

  final ItemView item;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final signal = item.metrics.signal;
    final signalColor = context.lab.forState(signal);
    final full = item.initialQuantity > 0
        ? math.max(item.initialQuantity, item.quantity)
        : 0.0;
    final fill = full > 0
        ? (item.quantity / full).clamp(0.0, 1.0)
        : (item.quantity > 0 ? 1.0 : 0.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 86,
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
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
            children: [
              Expanded(
                child: Text(
                  _symbol(item),
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 42,
                    height: 1.05,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: Colors.black.withValues(alpha: .35),
                ),
                child: Text(
                  switch (signal) {
                    StockSignal.fine => 'ON BENCH',
                    StockSignal.order => 'LOW',
                    StockSignal.empty => 'OUT',
                  },
                  style: TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 10,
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
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  item.subtitle.isEmpty ? 'apparatus' : item.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: .78),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SizedBox(
                      width: 112,
                      height: 112,
                      child: CustomPaint(
                        painter: _CardRingPainter(fraction: fill, color: accent),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                formatQuantity(item.quantity),
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 28,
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
                                'pcs',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11,
                                  color: Colors.white.withValues(alpha: .78),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  '${formatQuantity(item.quantity)} of '
                  '${formatQuantity(full > 0 ? full : item.quantity)} pcs on '
                  'the shelf',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: .78),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _symbol(ItemView item) {
    final letters = item.name.replaceAll(RegExp(r'[^A-Za-z]'), '');
    if (letters.isEmpty) return '?';
    return letters.substring(0, math.min(2, letters.length));
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.amountLabel,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String amountLabel;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: '$label $amountLabel',
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: enabled ? 1 : .45,
          child: Container(
            width: 84,
            height: 84,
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
                Icon(icon, size: 26, color: color),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 11,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amountLabel,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: color.withValues(alpha: .9),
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

class _CommitButton extends StatelessWidget {
  const _CommitButton({
    required this.label,
    required this.icon,
    required this.primary,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: enabled || busy ? 1 : .35,
          child: Container(
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: primary
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xF27C3AED), Color(0xD906B6D4)],
                    )
                  : null,
              color: primary ? null : Colors.white.withValues(alpha: .07),
              border: Border.all(
                color: Colors.white.withValues(alpha: primary ? .2 : .14),
              ),
              boxShadow: primary && enabled
                  ? [
                      BoxShadow(
                        color: const Color(0xFF7C3AED).withValues(alpha: .45),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  Icon(
                    icon,
                    size: 18,
                    color: primary ? Colors.white : const Color(0xFFB4B2D8),
                  ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: primary ? Colors.white : const Color(0xFFB4B2D8),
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

class _RoundUndoToast extends StatelessWidget {
  const _RoundUndoToast({
    required this.count,
    required this.onUndo,
    required this.onDismiss,
  });

  final int count;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onDismiss,
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
        child: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 17,
              color: Color(0xFF34D399),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Logged $count item${count == 1 ? '' : 's'}',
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
                minimumSize: const Size(0, 36),
              ),
              child: const Text('Undo'),
            ),
          ],
        ),
      ),
    );
  }
}
