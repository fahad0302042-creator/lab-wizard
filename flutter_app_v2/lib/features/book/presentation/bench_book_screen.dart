import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/home_tabs.dart';
import '../../../app/providers.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_jar.dart';
import '../../../core/widgets/jar_metrics.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../session/presentation/session_screen.dart';
import '../../settings/presentation/settings_screen.dart';

/// The app as a lab notebook: one reagent per page.
///
/// The page is the product. Everything else — the shelf lists, the scanner, the
/// report — is a door off it. The gesture that matters is the one on the jar:
/// press and hold and the level falls while you hold, and stops where you let
/// go, so the amount recorded is the amount you poured rather than the amount
/// you typed.
class BenchBookScreen extends ConsumerStatefulWidget {
  const BenchBookScreen({required this.onOpenTab, super.key});

  final ValueChanged<HomeTab> onOpenTab;

  @override
  ConsumerState<BenchBookScreen> createState() => _BenchBookScreenState();
}

class _BenchBookScreenState extends ConsumerState<BenchBookScreen> {
  final _pages = PageController();

  /// The record just written, shown as a line of ink under the page's number
  /// until its undo window closes.
  ConsumptionLog? _ink;
  Timer? _inkTimer;

  @override
  void dispose() {
    _inkTimer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  List<ItemView> _items(InventoryState state) {
    final all = <ItemView>[
      ...state.chemicals.map(ItemView.fromChemical),
      ...state.apparatus.map(ItemView.fromApparatus),
    ];
    all.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return all;
  }

  void _showInk(ConsumptionLog log) {
    _inkTimer?.cancel();
    setState(() => _ink = log);
    _inkTimer = Timer(LabMotion.undoWindow, () {
      if (mounted) setState(() => _ink = null);
    });
  }

  Future<bool> _pour(ItemView item, double amount) => _apply(
        item,
        item.isChemical ? InventoryAction.consume : InventoryAction.breakage,
        amount,
      );

  Future<bool> _apply(
    ItemView item,
    InventoryAction action,
    double amount,
  ) async {
    final rounded = (amount * 10).round() / 10;
    if (rounded <= 0) return false;
    try {
      final log = await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: item.id,
            itemType: item.kind,
            action: action,
            amount: rounded,
            note: switch (action) {
              InventoryAction.restock => 'Added at the bench',
              InventoryAction.breakage => 'Broken at the bench',
              InventoryAction.consume => 'Poured by hand',
            },
            date: DateTime.now(),
          );
      _showInk(log);
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is StateError ? error.message : 'That did not save.',
          ),
        ),
      );
      return false;
    }
  }

  Future<void> _count(ItemView item, {required bool restock}) async {
    if (!restock && item.quantity < 1) return;
    HapticFeedback.selectionClick();
    await _apply(
      item,
      restock ? InventoryAction.restock : InventoryAction.breakage,
      1,
    );
  }

  Future<void> _undo() async {
    final log = _ink;
    if (log == null) return;
    _inkTimer?.cancel();
    setState(() => _ink = null);
    await ref.read(inventoryProvider.notifier).undoAction(log);
    if (mounted) HapticFeedback.mediumImpact();
  }

  void _jumpToShortest(List<ItemView> items) {
    final short = items.where((item) {
      final metrics = item.metrics;
      return metrics.signal != StockSignal.fine;
    }).toList()..sort((a, b) => a.metrics.fill.compareTo(b.metrics.fill));
    if (short.isEmpty) return;
    final at = items.indexWhere((item) => item.id == short.first.id);
    if (at < 0) return;
    _pages.jumpToPage(at);
  }

  String _contextLine(ItemView item, List<ConsumptionLog> all) {
    final logs = all.where((log) => log.itemId == item.id).toList()
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
    if (logs.isEmpty) return 'Nothing logged yet.';
    final last = logs.first;
    final days = DateTime.now().difference(last.loggedAt).inDays;
    final ago = days <= 0
        ? 'today'
        : days == 1
            ? 'yesterday'
            : '$days days ago';
    final verb = switch (last.action) {
      InventoryAction.restock => 'restocked',
      InventoryAction.breakage => 'broken',
      InventoryAction.consume => 'used',
    };
    return '$verb ${formatQuantity(last.amount)} ${item.unit} · $ago';
  }

  void _openMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.lab.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 6),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Batch log'),
              subtitle: const Text('Many items, one save'),
              onTap: () {
                Navigator.pop(sheetContext);
                openSession(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner),
              title: const Text('Scan a label'),
              onTap: () {
                Navigator.pop(sheetContext);
                widget.onOpenTab(HomeTab.scanner);
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Settings'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final state = ref.watch(inventoryProvider);
    final items = _items(state);

    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'The shelf is empty.\nAdd something from Settings, or scan a label.',
            textAlign: TextAlign.center,
            style: context.aside.copyWith(fontSize: 17, color: lab.soft),
          ),
        ),
      );
    }

    final short = items.where((item) {
      final metrics = item.metrics;
      return metrics.signal != StockSignal.fine;
    }).length;

    return Column(
      children: [
        _Ribbon(
          shortCount: short,
          onShort: () => _jumpToShortest(items),
          onMenu: _openMenu,
        ),
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: items.length,
            onPageChanged: (page) {
              HapticFeedback.selectionClick();
              setState(() => _ink = null);
            },
            itemBuilder: (context, page) {
              final item = items[page];
              return _PageTurn(
                page: _pages,
                index: page,
                child: _BookPage(
                  key: ValueKey<String>(item.id),
                  item: item,
                  index: page,
                  total: items.length,
                  ink: _ink != null && _ink!.itemId == item.id ? _ink : null,
                  contextLine: _contextLine(item, state.logs),
                  onPour: (amount) => _pour(item, amount),
                  onCount: (restock) => _count(item, restock: restock),
                  onUndo: _undo,
                  onPrev: page == 0
                      ? null
                      : () => _pages.previousPage(
                            duration: LabMotion.of(context, LabMotion.standard),
                            curve: LabMotion.enterCurve,
                          ),
                  onNext: page == items.length - 1
                      ? null
                      : () => _pages.nextPage(
                            duration: LabMotion.of(context, LabMotion.standard),
                            curve: LabMotion.enterCurve,
                          ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The line above the page: where you are, and what needs ordering.
class _Ribbon extends StatelessWidget {
  const _Ribbon({
    required this.shortCount,
    required this.onShort,
    required this.onMenu,
  });

  final int shortCount;
  final VoidCallback onShort;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Bench Book',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.01,
                color: lab.ink,
              ),
            ),
          ),
          if (shortCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: TextButton(
                onPressed: onShort,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: lab.wash(lab.clay),
                  foregroundColor: lab.clay,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                child: Text(
                  '$shortCount to order',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ),
          IconButton(
            onPressed: onMenu,
            tooltip: 'More',
            icon: Icon(Icons.more_horiz, size: 20, color: lab.soft),
          ),
        ],
      ),
    );
  }
}

/// The page turn: a real perspective rotation on the spine, driven by the
/// PageView's own offset so the paper stays under your finger.
class _PageTurn extends StatelessWidget {
  const _PageTurn({
    required this.page,
    required this.index,
    required this.child,
  });

  final PageController page;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (LabMotion.reduced(context)) return child;
    return AnimatedBuilder(
      animation: page,
      builder: (context, built) {
        var delta = 0.0;
        if (page.hasClients && page.position.haveDimensions) {
          delta = ((page.page ?? 0) - index).clamp(-1.0, 1.0);
        }
        final turn = delta * .5;
        return Transform(
          alignment: Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .0012)
            ..rotateY(turn),
          child: Opacity(
            opacity: (1 - delta.abs() * .35).clamp(0.0, 1.0),
            child: built,
          ),
        );
      },
      child: child,
    );
  }
}

/// One item, one page.
class _BookPage extends StatefulWidget {
  const _BookPage({
    required this.item,
    required this.index,
    required this.total,
    required this.ink,
    required this.contextLine,
    required this.onPour,
    required this.onCount,
    required this.onUndo,
    required this.onPrev,
    required this.onNext,
    super.key,
  });

  final ItemView item;
  final int index;
  final int total;
  final ConsumptionLog? ink;
  final String contextLine;
  final Future<bool> Function(double amount) onPour;
  final Future<void> Function(bool restock) onCount;
  final VoidCallback onUndo;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  State<_BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<_BookPage>
    with SingleTickerProviderStateMixin {
  /// What the jar shows while a pour is running. Null means "whatever the
  /// shelf says".
  double? _shown;
  bool _pouring = false;
  double _poured = 0;
  Timer? _ticker;

  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );

  double get _level => _shown ?? widget.item.quantity;

  @override
  void didUpdateWidget(covariant _BookPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The shelf is the truth: once a pour is written, the page follows it.
    if (!_pouring) _shown = null;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ring.dispose();
    super.dispose();
  }

  void _startPour() {
    if (_pouring || widget.item.quantity <= 0) return;
    HapticFeedback.selectionClick();
    if (!LabMotion.reduced(context)) _ring.forward(from: 0);
    setState(() {
      _pouring = true;
      _poured = 0;
      _shown = widget.item.quantity;
    });

    // About a third of the bottle a second, so a full bottle takes ~3 s and a
    // top-up is a tap-and-release.
    final rate = math.max(28.0, widget.item.initialQuantity * .32);
    _ticker = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      setState(() {
        final step = math.min(rate * .05, _shown ?? 0);
        _shown = (_shown ?? 0) - step;
        _poured += step;
      });
      if ((_shown ?? 0) <= 0) _release();
    });
  }

  Future<void> _release() async {
    if (!_pouring) return;
    _ticker?.cancel();
    _ticker = null;
    final poured = _poured;
    setState(() => _pouring = false);

    // A brush of the thumb is not a pour.
    if (poured < 1.5) {
      setState(() => _shown = null);
      _poured = 0;
      return;
    }

    HapticFeedback.mediumImpact();
    final ok = await widget.onPour(poured);
    if (!mounted) return;
    setState(() {
      _shown = ok ? math.max(0, widget.item.quantity - poured) : null;
      _poured = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final item = widget.item;
    final metrics = jarMetrics(
      quantity: _level,
      initialQuantity: item.initialQuantity,
      threshold: item.threshold,
      piecewise: item.piecewise,
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      decoration: BoxDecoration(
        color: lab.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: lab.hair),
        boxShadow: [
          BoxShadow(
            color: lab.ink.withValues(alpha: .05),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: CustomPaint(
          painter: _RuledPaper(lab.hair),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  item.name,
                  style: TextStyle(
                    fontSize: 21,
                    height: 1.12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.02,
                    color: lab.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (item.subtitle.isNotEmpty) item.subtitle,
                    if (item.threshold > 0)
                      'order at ${formatQuantity(item.threshold)} '
                          '${item.unit}',
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    letterSpacing: 0.02,
                    color: lab.soft,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (item.isChemical)
                          _PourTarget(
                            item: item,
                            metrics: metrics,
                            ring: _ring,
                            level: _level,
                            pouring: _pouring,
                            onDown: _startPour,
                            onUp: _release,
                          )
                        else
                          _CountTarget(
                            item: item,
                            onMinus: () => widget.onCount(false),
                            onPlus: () => widget.onCount(true),
                          ),
                        const SizedBox(height: 12),
                        // Held open so the entry does not shove the page up
                        // when it appears.
                        SizedBox(
                          height: 26,
                          child: widget.ink == null
                              ? null
                              : _InkLine(
                                  log: widget.ink!,
                                  unit: item.unit,
                                  onUndo: widget.onUndo,
                                ),
                        ),
                        Text(
                          widget.contextLine,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: lab.soft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    Text(
                      '${widget.index + 1} / ${widget.total}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: lab.soft,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    _Arrow(
                      icon: Icons.chevron_left,
                      enabled: widget.onPrev != null,
                      onTap: widget.onPrev,
                      label: 'Previous item',
                    ),
                    const SizedBox(width: 8),
                    _Arrow(
                      icon: Icons.chevron_right,
                      enabled: widget.onNext != null,
                      onTap: widget.onNext,
                      label: 'Next item',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The jar you hold. The ring is ink appearing, not a timer running out.
class _PourTarget extends StatelessWidget {
  const _PourTarget({
    required this.item,
    required this.metrics,
    required this.ring,
    required this.level,
    required this.pouring,
    required this.onDown,
    required this.onUp,
  });

  final ItemView item;
  final JarMetrics metrics;
  final AnimationController ring;
  final double level;
  final bool pouring;
  final VoidCallback onDown;
  final VoidCallback onUp;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Listener(
          // The jar is a painting, not a button: without this the press falls
          // through the paper and nothing pours.
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => onDown(),
          onPointerUp: (_) => onUp(),
          onPointerCancel: (_) => onUp(),
          child: Semantics(
            button: true,
            label: '${item.name}, hold to pour',
            child: SizedBox(
              width: 190,
              height: 190,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedBuilder(
                    animation: ring,
                    builder: (context, _) => CustomPaint(
                      size: const Size(190, 190),
                      painter: _PenRing(ring.value, lab.sage),
                    ),
                  ),
                  AnimatedScale(
                    scale: pouring ? .985 : 1,
                    duration: LabMotion.of(context, LabMotion.quick),
                    curve: LabMotion.enterCurve,
                    child: GlassJar(
                      metrics: metrics,
                      width: 112,
                      height: 158,
                      semanticLabel: '$level ${item.unit} left',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Text(
          formatQuantity(level),
          style: TextStyle(
            fontSize: 38,
            height: 1,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.04,
            color: lab.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          item.unit,
          style: TextStyle(fontSize: 13, color: lab.soft),
        ),
        const SizedBox(height: 8),
        Text(
          pouring
              ? 'POURING… LET GO TO LOG'
              : level <= 0
                  ? 'EMPTY'
                  : 'HOLD THE BOTTLE TO POUR',
          style: context.label.copyWith(
            fontSize: LabType.micro,
            letterSpacing: 1.2,
            color: level <= 0 ? lab.berry : lab.soft,
          ),
        ),
      ],
    );
  }
}

/// Apparatus has no liquid to pour, so it counts: one piece per tap, logged at
/// once and undoable like everything else.
class _CountTarget extends StatelessWidget {
  const _CountTarget({
    required this.item,
    required this.onMinus,
    required this.onPlus,
  });

  final ItemView item;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          formatQuantity(item.quantity),
          style: TextStyle(
            fontSize: 56,
            height: 1,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.05,
            color: lab.ink,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Text(item.unit, style: TextStyle(fontSize: 13, color: lab.soft)),
        const SizedBox(height: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Round(
              icon: Icons.remove,
              label: 'One broken',
              onTap: item.quantity > 0 ? onMinus : null,
            ),
            const SizedBox(width: 22),
            _Round(icon: Icons.add, label: 'One added', onTap: onPlus),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'ONE PIECE AT A TIME',
          style: context.label.copyWith(
            fontSize: LabType.micro,
            letterSpacing: 1.2,
            color: lab.soft,
          ),
        ),
      ],
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: InkResponse(
        onTap: onTap,
        radius: 30,
        child: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: lab.bone,
            border: Border.all(color: lab.hair),
          ),
          child: Icon(
            icon,
            size: 22,
            color: onTap == null ? lab.hair : lab.ink,
          ),
        ),
      ),
    );
  }
}

/// The line of ink under the page: what was written, and the way back.
class _InkLine extends StatelessWidget {
  const _InkLine({required this.log, required this.unit, required this.onUndo});

  final ConsumptionLog log;
  final String unit;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final verb = switch (log.action) {
      InventoryAction.restock => 'added',
      InventoryAction.breakage => 'broken',
      InventoryAction.consume => 'poured',
    };
    final at = log.loggedAt;
    final clock =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    return SizedBox(
      height: 26,
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$verb ${formatQuantity(log.amount)} $unit · $clock',
              style: TextStyle(
                fontFamily: 'Caveat',
                fontSize: 16,
                height: 1.1,
                color: lab.clay,
              ),
            ),
          ),
          TextButton(
            onPressed: onUndo,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 26),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: lab.sage,
            ),
            child: const Text('Undo', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.icon,
    required this.enabled,
    required this.onTap,
    required this.label,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkResponse(
        onTap: enabled ? onTap : null,
        radius: 22,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: lab.hair),
          ),
          child: Icon(
            icon,
            size: 18,
            color: enabled ? lab.ink : lab.hair,
          ),
        ),
      ),
    );
  }
}

/// The ring that draws itself once when the pour starts.
class _PenRing extends CustomPainter {
  const _PenRing(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: .55);
    canvas.drawArc(
      rect.deflate(12),
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _PenRing old) =>
      old.progress != progress || old.color != color;
}

/// Ruled lines, at the same weight as the paper in the report.
class _RuledPaper extends CustomPainter {
  const _RuledPaper(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .45)
      ..strokeWidth = 1;
    for (var y = 58.0; y < size.height; y += 27) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RuledPaper old) => old.color != color;
}
