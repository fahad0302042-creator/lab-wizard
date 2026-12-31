import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/home_tabs.dart';
import '../../../app/providers.dart';
import '../../../core/aurora_motion.dart';
import '../../../core/error_text.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/aurora_theme.dart';
import '../../../core/widgets/aurora.dart';
import '../../home/domain/home_metrics.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../shelf/presentation/aurora_add_item_sheet.dart';
import '../../shelf/presentation/aurora_dial_sheet.dart';
import '../../shelf/presentation/log_sheet.dart';

/// Aurora Bento — Home.
///
/// A bento grid of live tiles: stock health ring, running low, out of stock,
/// weekly usage, apparatus, most used and live activity. Tapping any tile
/// expands it into a full-screen detail view (the shared-element morph).
/// Every number is derived from the real shelf through [HomeMetrics] — there
/// are no demo arrays here.
class AuroraHomeScreen extends ConsumerWidget {
  const AuroraHomeScreen({
    required this.onOpenTab,
    super.key,
  });

  final ValueChanged<HomeTab> onOpenTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(inventoryProvider);
    final auth = ref.watch(authProvider);
    final metrics = HomeMetrics.from(state);
    final name = _firstName(auth.user?.userMetadata?['name']?.toString());
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final initials = _initials(
      auth.user?.userMetadata?['name']?.toString(),
      name,
    );
    final lab = context.lab;

    return RefreshIndicator(
      color: lab.cyan,
      backgroundColor: lab.card,
      onRefresh: () => ref.read(inventoryProvider.notifier).refresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 140),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
            child: RiseIn(
              index: 0,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$greeting, ${name ?? 'Chemist'}',
                          style: context.auroraEyebrow,
                        ),
                        const SizedBox(height: 2),
                        Text('Today in the lab', style: context.auroraTitle),
                      ],
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Profile and settings',
                    child: GestureDetector(
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const SettingsScreen(),
                          ),
                        );
                      },
                      child: AuroraAvatar(label: initials),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (state.chemicals.isEmpty && state.apparatus.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: _FirstRunCard(onOpenTab: onOpenTab),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _BentoGrid(metrics: metrics, onOpenTab: onOpenTab),
            ),
        ],
      ),
    );
  }

  static String? _firstName(String? name) {
    final trimmed = name?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.split(RegExp(r'\s+')).first;
  }

  static String _initials(String? name, String? first) {
    final source = (name ?? first ?? 'LW').trim();
    if (source.isEmpty) return 'LW';
    final parts = source.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.length == 1) {
      return parts.first.substring(0, math.min(2, parts.first.length)).toUpperCase();
    }
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

/// The first thing a fresh install shows instead of a wall of zeros: one
/// card that says where to start, with the two add buttons at hand.
class _FirstRunCard extends StatelessWidget {
  const _FirstRunCard({required this.onOpenTab});

  final ValueChanged<HomeTab> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return TileIn(
      index: 1,
      child: GlassCard(
        tint: lab.violet,
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your bench is empty',
              style: context.auroraTitle.copyWith(fontSize: 22),
            ),
            const SizedBox(height: 4),
            Text(
              'Add the first reagent or piece of apparatus, and this page '
              'will fill in on its own.',
              style: context.aside.copyWith(fontSize: 14),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        showAuroraAddItemSheet(context, ItemKind.chemical),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add a reagent'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onOpenTab(HomeTab.apparatus),
                    icon: const Icon(Icons.science_outlined, size: 18),
                    label: const Text('Apparatus'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BentoGrid extends StatelessWidget {
  const _BentoGrid({required this.metrics, required this.onOpenTab});

  final HomeMetrics metrics;
  final ValueChanged<HomeTab> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    // The bento grid: wide tiles span both columns, narrow tiles pair up.
    // Laid out as rows rather than a grid so every row keeps its own height
    // (a wide tile is taller than a counter tile).
    final wide = <Widget>[
      _BentoWide(
        index: 1,
        tint: lab.violet,
        label: 'Overall stock',
        minHeight: 228,
        onTap: () => _openTile(context, _TileKind.overall, onOpenTab),
        // The mock-up's sparkline: a smooth line across the bottom of the
        // hero tile that draws itself in from the left, so the tile is alive
        // before you touch anything.
        backdrop: _UsageWave(metrics: metrics),
        child: _StockHero(metrics: metrics),
      ),
    ];
    final pairs = <List<Widget>>[
      [
        _BentoTile(
          index: 2,
          tint: const Color(0xFFF59E0B),
          label: 'Running low',
          minHeight: 132,
          onTap: () => _openTile(context, _TileKind.low, onOpenTab),
          child: _Counter(value: metrics.low, caption: 'tap to restock'),
        ),
        _BentoTile(
          index: 3,
          tint: const Color(0xFFEF4444),
          label: 'Out of stock',
          minHeight: 132,
          onTap: () => _openTile(context, _TileKind.empty, onOpenTab),
          child: _Counter(value: metrics.empty, caption: 'needs attention'),
        ),
      ],
      [
        _BentoTile(
          index: 4,
          tint: const Color(0xFF6366F1),
          label: 'Weekly usage',
          minHeight: 164,
          onTap: () => _openTile(context, _TileKind.week, onOpenTab),
          // The white-violet wave from the mock-up: the week's entries as a
          // smooth line that draws itself in under the bars.
          backdrop: _UsageWave(metrics: metrics),
          child: _MiniBars(metrics: metrics),
        ),
        _BentoTile(
          index: 5,
          tint: const Color(0xFF10B981),
          label: 'Apparatus',
          minHeight: 132,
          onTap: () => _openTile(context, _TileKind.apparatus, onOpenTab),
          child: _ApparatusCounter(metrics: metrics),
        ),
      ],
      [
        _BentoTile(
          index: 6,
          tint: lab.pink,
          label: 'Most used',
          minHeight: 132,
          onTap: () => _openTile(context, _TileKind.mostUsed, onOpenTab),
          child: _MostUsed(metrics: metrics),
        ),
        _BentoTile(
          index: 7,
          tint: lab.violet,
          label: 'Avg stock',
          minHeight: 132,
          onTap: () => _openTile(context, _TileKind.overall, onOpenTab),
          child: _Counter(
            value: metrics.health,
            caption: '% stocked',
            suffix: '%',
          ),
        ),
      ],
    ];
    final wideBottom = _BentoWide(
      index: 8,
      tint: lab.cyan,
      label: 'Live activity',
      minHeight: 108,
      onTap: () => _openTile(context, _TileKind.activity, onOpenTab),
      child: _Activity(metrics: metrics),
    );

    Widget pairRow(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: children.first),
            const SizedBox(width: 12),
            Expanded(child: children.last),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final tile in wide)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: tile,
          ),
        for (final pair in pairs) pairRow(pair),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: wideBottom,
        ),
      ],
    );
  }
}

enum _TileKind { overall, low, empty, week, apparatus, mostUsed, activity }

void _openTile(
  BuildContext context,
  _TileKind kind,
  ValueChanged<HomeTab> onOpenTab,
) {
  HapticFeedback.selectionClick();
  Navigator.of(context).push(
    _TileSheetRoute(kind: kind, onOpenTab: onOpenTab),
  );
}

/// The shared-element morph: the sheet lifts its hero from the tile's rect to
/// the full screen. In Flutter a full-screen page route that fades + scales
/// from the tapped tile is the cheap equivalent; it also gives predictive back
/// for free.
class _TileSheetRoute extends PageRoute<void> {
  _TileSheetRoute({required this.kind, required this.onOpenTab});

  final _TileKind kind;
  final ValueChanged<HomeTab> onOpenTab;

  @override
  bool get opaque => false;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  String? get barrierLabel => 'Back';

  @override
  Duration get transitionDuration => Aurora.panelDuration;

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 420);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _TileDetail(kind: kind, onOpenTab: onOpenTab);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (LabMotion.reduced(context)) return child;
    final curved = CurvedAnimation(
      parent: animation,
      curve: Aurora.settle,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(begin: .92, end: 1).animate(curved),
        child: child,
      ),
    );
  }
}

class _TileDetail extends ConsumerWidget {
  const _TileDetail({required this.kind, required this.onOpenTab});

  final _TileKind kind;
  final ValueChanged<HomeTab> onOpenTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lab = context.lab;
    final state = ref.watch(inventoryProvider);
    final metrics = HomeMetrics.from(state);
    final title = switch (kind) {
      _TileKind.overall => 'Overall stock',
      _TileKind.low => 'Running low',
      _TileKind.empty => 'Out of stock',
      _TileKind.week => 'Weekly usage',
      _TileKind.apparatus => 'Apparatus',
      _TileKind.mostUsed => 'Most used',
      _TileKind.activity => 'Activity',
    };
    final tint = switch (kind) {
      _TileKind.overall => lab.violet,
      _TileKind.low => const Color(0xFFF59E0B),
      _TileKind.empty => const Color(0xFFEF4444),
      _TileKind.week => const Color(0xFF6366F1),
      _TileKind.apparatus => const Color(0xFF10B981),
      _TileKind.mostUsed => lab.pink,
      _TileKind.activity => lab.cyan,
    };

    // The shell's aurora stays visible behind this non-opaque route; painting a
    // second drifting backdrop here would double the animation for no gain.
    return Scaffold(
      // Translucent so the drifting glow stays visible through the detail.
      backgroundColor: const Color(0x990B0A22),
      body: SafeArea(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: context.auroraTitle.copyWith(fontSize: 28),
                      ),
                    ),
                    Semantics(
                      button: true,
                      label: 'Close',
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: .14),
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 22,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
                  children: _detailBody(context, ref, state, metrics, tint),
                ),
              ),
            ],
          ),
        ),
      );
  }

  List<Widget> _detailBody(
    BuildContext context,
    WidgetRef ref,
    InventoryState state,
    HomeMetrics metrics,
    Color tint,
  ) {
    switch (kind) {
      case _TileKind.overall:
        return [
          for (var i = 0; i < state.chemicals.length; i++)
            _DetailRow(
              index: i,
              color: tint,
              title: state.chemicals[i].name,
              value:
                  '${formatQuantity(state.chemicals[i].quantity)} ${state.chemicals[i].unit}',
              fraction: ItemView.fromChemical(state.chemicals[i]).metrics.fill,
            ),
          const SizedBox(height: 8),
          Center(
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                onOpenTab(HomeTab.chemicals);
              },
              icon: const Icon(Icons.layers_rounded, size: 17),
              label: const Text('Open chemicals'),
            ),
          ),
        ];
      case _TileKind.low:
        final low = state.chemicals
            .map(ItemView.fromChemical)
            .where((item) => item.metrics.signal == StockSignal.order)
            .toList();
        if (low.isEmpty) {
          return [const _DetailEmpty(message: 'Everything is stocked')];
        }
        return [
          for (var i = 0; i < low.length; i++)
            _DetailRow(
              index: i,
              color: const Color(0xFFFBBF24),
              title: low[i].name,
              value:
                  '${formatQuantity(low[i].quantity)} / ${formatQuantity(low[i].initialQuantity)} ${low[i].unit}',
              fraction: low[i].metrics.fill,
              actions: [
                _RestockAction(
                  item: low[i],
                  onDone: () {},
                ),
              ],
            ),
        ];
      case _TileKind.empty:
        final empty = state.chemicals
            .map(ItemView.fromChemical)
            .where((item) => item.metrics.signal == StockSignal.empty)
            .toList();
        if (empty.isEmpty) {
          return [const _DetailEmpty(message: 'Nothing is empty')];
        }
        return [
          for (var i = 0; i < empty.length; i++)
            _DetailRow(
              index: i,
              color: context.lab.berry,
              title: empty[i].name,
              value: '0 ${empty[i].unit}',
              fraction: 0,
              actions: [
                _RestockAction(
                  item: empty[i],
                  onDone: () {},
                ),
              ],
            ),
        ];
      case _TileKind.week:
        final peak = metrics.weekPeak;
        return [
          SizedBox(
            height: 260,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < metrics.weekUsage.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            formatQuantity(metrics.weekUsage[i]),
                            style: context.label.copyWith(color: Colors.white),
                          ),
                          const SizedBox(height: 6),
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: AnimatedContainer(
                                duration: LabMotion.of(
                                  context,
                                  const Duration(milliseconds: 800),
                                ),
                                curve: Aurora.popIn,
                                height: math.max(
                                  4,
                                  190 * (metrics.weekUsage[i] / peak),
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: auroraGradient,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            metrics.weekLabels[i],
                            style: context.label,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Each bar counts the entries logged on that day — consumes and '
            'breakages, not restocks — so different units never get added '
            'together.',
            style: context.aside,
          ),
        ];
      case _TileKind.apparatus:
        final items = state.apparatus;
        if (items.isEmpty) {
          return [const _DetailEmpty(message: 'No apparatus recorded')];
        }
        return [
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              '${items.length} apparatus kind${items.length == 1 ? '' : 's'} '
              'recorded. Each one lists its own count — Breakage −1 and '
              'Restock +1 change it.',
              style: context.aside.copyWith(fontSize: 13.5),
            ),
          ),
          for (var i = 0; i < items.length; i++)
            _DetailRow(
              index: i,
              color: items[i].stockState == StockState.healthy
                  ? context.lab.sage
                  : items[i].stockState == StockState.low
                  ? context.lab.clay
                  : context.lab.berry,
              title: items[i].name,
              value: '${formatQuantity(items[i].quantity)} pcs',
              fraction: ItemView.fromApparatus(items[i]).metrics.fill,
              actions: [
                _ApparatusAction(
                  item: items[i],
                  onDone: () {},
                ),
              ],
            ),
        ];
      case _TileKind.mostUsed:
        final items = [...metrics.orderedItems]
          ..sort((a, b) => (1 - b.metrics.fill).compareTo(1 - a.metrics.fill));
        return [
          for (var i = 0; i < items.length && i < 8; i++)
            _DetailRow(
              index: i,
              color: context.lab.pink,
              title: '${i + 1}. ${items[i].name}',
              value: '${(100 * (1 - items[i].metrics.fill)).round()}% used',
              fraction: 1 - items[i].metrics.fill,
              trailing: _DialChip(item: items[i]),
            ),
        ];
      case _TileKind.activity:
        final logs = metrics.activity;
        if (logs.isEmpty) {
          return [const _DetailEmpty(message: 'No activity yet')];
        }
        final names = <String, String>{
          for (final c in state.chemicals) c.id: c.name,
          for (final a in state.apparatus) a.id: a.name,
        };
        final units = <String, String>{
          for (final c in state.chemicals) c.id: c.unit,
          for (final a in state.apparatus) a.id: 'pcs',
        };
        return [
          for (var i = 0; i < logs.length; i++)
            _ActivityRow(
              index: i,
              log: logs[i],
              name: names[logs[i].itemId],
              unit: units[logs[i].itemId] ?? '',
            ),
        ];
    }
  }
}

/// One line in a tile detail. Fades and lifts 8 dp on arrival, staggered.
class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.index,
    required this.color,
    required this.title,
    required this.value,
    required this.fraction,
    this.actions = const [],
    this.trailing,
  });

  final int index;
  final Color color;
  final String title;
  final String value;
  final double fraction;
  final List<Widget> actions;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RiseIn(
        index: index,
        child: GlassCard(
          radius: 20,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.itemName.copyWith(fontSize: 15.5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    value,
                    style: context.figure.copyWith(
                      fontSize: 15,
                      color: color,
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 7,
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    backgroundColor: Colors.white.withValues(alpha: .10),
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The shortest path from "most used" to the dial: one tap opens the Soft
/// Dial for that item with its last dose already turned in, and the toast
/// offers a real Undo of the log it wrote.
class _DialChip extends ConsumerStatefulWidget {
  const _DialChip({required this.item});

  final ItemView item;

  @override
  ConsumerState<_DialChip> createState() => _DialChipState();
}

class _DialChipState extends ConsumerState<_DialChip> {
  Future<void> _open() async {
    HapticFeedback.selectionClick();
    final log = await showAuroraDialSheet(context, widget.item);
    if (log == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '${log.action == InventoryAction.restock ? 'Restocked' : 'Used'} '
            '${formatQuantity(log.amount)} ${widget.item.unit}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              try {
                await ref.read(inventoryProvider.notifier).undoAction(log);
                if (!mounted) return;
                ref.read(soundServiceProvider).play(LabSound.undo);
                messenger.showSnackBar(
                  const SnackBar(content: Text('Undone')),
                );
              } catch (error) {
                ref.read(soundServiceProvider).play(LabSound.error);
                messenger.showSnackBar(
                  SnackBar(content: Text(friendlyError(error))),
                );
              }
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Open the dial for ${widget.item.name}',
      child: GestureDetector(
        onTap: _open,
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: .10),
            border: Border.all(color: Colors.white.withValues(alpha: .2)),
          ),
          child: const Icon(
            Icons.rotate_right_rounded,
            size: 18,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _RestockAction extends ConsumerStatefulWidget {
  const _RestockAction({required this.item, required this.onDone});

  final ItemView item;
  final VoidCallback onDone;

  @override
  ConsumerState<_RestockAction> createState() => _RestockActionState();
}

class _RestockActionState extends ConsumerState<_RestockAction> {
  bool _busy = false;

  Future<void> _restock() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final step = widget.item.isChemical
          ? math.max(1, (widget.item.initialQuantity * .25).round()).toDouble()
          : 1.0;
      await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: widget.item.id,
            itemType: widget.item.kind,
            action: InventoryAction.restock,
            amount: step,
            note: '',
            date: DateTime.now(),
          );
      HapticFeedback.selectionClick();
      ref.read(soundServiceProvider).play(LabSound.backIn);
      if (mounted) widget.onDone();
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final step = item.isChemical
        ? math.max(1, (item.initialQuantity * .25).round()).toDouble()
        : 1.0;
    return Expanded(
      child: OutlinedButton(
        onPressed: _busy ? null : _restock,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          backgroundColor: Colors.white.withValues(alpha: .08),
        ),
        child: Text(
          _busy
              ? 'Adding…'
              : 'Restock +${formatQuantity(step)} ${item.unit}',
        ),
      ),
    );
  }
}

class _ApparatusAction extends ConsumerStatefulWidget {
  const _ApparatusAction({required this.item, required this.onDone});

  final Apparatus item;
  final VoidCallback onDone;

  @override
  ConsumerState<_ApparatusAction> createState() => _ApparatusActionState();
}

class _ApparatusActionState extends ConsumerState<_ApparatusAction> {
  bool _busy = false;

  Future<void> _apply(InventoryAction action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: widget.item.id,
            itemType: ItemKind.apparatus,
            action: action,
            amount: 1,
            note: '',
            date: DateTime.now(),
          );
      HapticFeedback.selectionClick();
      ref.read(soundServiceProvider).play(
        action == InventoryAction.restock ? LabSound.backIn : LabSound.broke,
      );
      if (mounted) widget.onDone();
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _busy ? null : () => _apply(InventoryAction.breakage),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              backgroundColor: Colors.white.withValues(alpha: .08),
            ),
            child: const Text('Breakage −1'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton(
            onPressed: _busy ? null : () => _apply(InventoryAction.restock),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              backgroundColor: Colors.white.withValues(alpha: .08),
            ),
            child: const Text('Restock +1'),
          ),
        ),
      ],
    );
  }
}

/// One line in the Activity detail. Tapping it opens the existing log sheet
/// so a mistyped amount can be corrected or the entry removed — the same
/// "fix this entry" flow the old item sheet used.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.index,
    required this.log,
    required this.name,
    required this.unit,
  });

  final int index;
  final ConsumptionLog log;
  final String? name;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final color = switch (log.action) {
      InventoryAction.restock => lab.sage,
      InventoryAction.consume => lab.berry,
      InventoryAction.breakage => lab.clay,
    };
    final verb = switch (log.action) {
      InventoryAction.restock => 'Restocked',
      InventoryAction.consume => 'Consumed',
      InventoryAction.breakage => 'Broken',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RiseIn(
        index: index,
        child: GlassCard(
          radius: 18,
          padding: EdgeInsets.zero,
          onTap: () {
            HapticFeedback.selectionClick();
            showLogSheet(
              context,
              log: log,
              itemName: name ?? 'item',
              unit: unit,
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$verb ${formatQuantity(log.amount)} · ${name ?? 'item'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'ArchitectsDaughter',
                      fontSize: 13.5,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(_ago(log.loggedAt), style: context.label),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Colors.white.withValues(alpha: .45),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _ago(DateTime when) {
    final minutes = DateTime.now().difference(when).inMinutes;
    if (minutes < 1) return 'just now';
    if (minutes < 60) return '${minutes}m ago';
    final hours = minutes ~/ 60;
    if (hours < 24) return '${hours}h ago';
    return '${hours ~/ 24}d ago';
  }
}

class _DetailEmpty extends StatelessWidget {
  const _DetailEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Text(
          message,
          style: context.aside.copyWith(fontSize: 17),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tiles
// ---------------------------------------------------------------------------

class _BentoWide extends StatelessWidget {
  const _BentoWide({
    required this.index,
    required this.tint,
    required this.label,
    required this.child,
    required this.onTap,
    this.minHeight,
    this.backdrop,
  });

  final int index;
  final Color tint;
  final String label;
  final Widget child;
  final VoidCallback onTap;
  final double? minHeight;

  /// A full-bleed layer behind the tile's content, clipped to the card's
  /// rounded edge. Used for the hero's usage wave.
  final Widget? backdrop;

  @override
  Widget build(BuildContext context) {
    return TileIn(
      index: index,
      child: Semantics(
        button: true,
        label: label,
        child: GlassCard(
          tint: tint,
          onTap: onTap,
          minHeight: minHeight ?? 0,
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                if (backdrop != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 64,
                    child: IgnorePointer(child: backdrop!),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 22),
                        child: Text(label, style: _tileLabel(context)),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: Icon(
                          Icons.north_east_rounded,
                          size: 18,
                          color: Colors.white.withValues(alpha: .7),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 22),
                        child: child,
                      ),
                    ],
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

/// The mock-up's sparkline in the Overall-stock tile: the week's log entries
/// drawn as a smooth cubic line across the bottom of the card, drawing itself
/// in from the left over two seconds.
///
/// The curve is the mock-up's `smooth()`: between each pair of points the
/// control points sit at the horizontal midpoint, so the line arrives and
/// leaves every point flat — a wave rather than a zigzag.
class _UsageWave extends StatefulWidget {
  const _UsageWave({required this.metrics});

  final HomeMetrics metrics;

  @override
  State<_UsageWave> createState() => _UsageWaveState();
}

class _UsageWaveState extends State<_UsageWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (LabMotion.reduced(context)) {
      _draw.value = 1;
      return;
    }
    // The mock-up's `drawIn 2s .6s`: a short beat after the tile lands, then
    // the line writes itself across the card.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (mounted) _draw.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _draw,
      builder: (context, _) => CustomPaint(
        painter: _UsageWavePainter(
          values: widget.metrics.weekUsage,
          peak: widget.metrics.weekPeak,
          progress: Curves.ease.transform(_draw.value),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _UsageWavePainter extends CustomPainter {
  const _UsageWavePainter({
    required this.values,
    required this.peak,
    required this.progress,
  });

  final List<double> values;
  final double peak;

  /// 0–1: how much of the line has been drawn so far.
  final double progress;

  static const _line = Color(0xFFC4B5FD);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.isEmpty) return;
    final top = 6.0;
    final bottom = size.height - 4;
    final span = bottom - top;
    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          size.width * i / (values.length - 1),
          bottom - (values[i].clamp(0.0, peak) / peak) * span,
        ),
    ];

    // smooth(): C mx a.y, mx b.y, b.x b.y
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _line.withValues(alpha: .9);

    if (progress >= 1) {
      canvas.drawPath(path, stroke);
      return;
    }
    if (progress <= 0) return;
    // Draw-in: reveal the first `progress` share of the path's own length,
    // which is the SVG's stroke-dashoffset trick without a fixed dash count.
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(
        metric.extractPath(0, metric.length * progress),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_UsageWavePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.peak != peak ||
      oldDelegate.values != values;
}

class _BentoTile extends StatelessWidget {
  const _BentoTile({
    required this.index,
    required this.tint,
    required this.label,
    required this.child,
    required this.onTap,
    this.minHeight,
    this.backdrop,
  });

  final int index;
  final Color tint;
  final String label;
  final Widget child;
  final VoidCallback onTap;
  final double? minHeight;

  /// Full-bleed layer behind the tile's content, clipped to the card's rounded
  /// edge — the usage wave under the Weekly usage tile.
  final Widget? backdrop;

  @override
  Widget build(BuildContext context) {
    return TileIn(
      index: index,
      child: Semantics(
        button: true,
        label: label,
        child: GlassCard(
          tint: tint,
          onTap: onTap,
          minHeight: minHeight ?? 0,
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Stack(
              children: [
                if (backdrop != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 56,
                    child: IgnorePointer(child: backdrop!),
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: _tileLabel(context)),
                      const SizedBox(height: 8),
                      child,
                    ],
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

TextStyle _tileLabel(BuildContext context) => TextStyle(
  fontFamily: 'ArchitectsDaughter',
  fontSize: 13,
  fontWeight: FontWeight.w500,
  color: Colors.white.withValues(alpha: .85),
);

/// Health ring tile content: a violet→cyan ring, the % stocked in the middle,
/// and the healthy/low/empty legend.
class _StockHero extends StatelessWidget {
  const _StockHero({required this.metrics});

  final HomeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Row(
      children: [
        SizedBox(
          width: 118,
          height: 118,
          child: CustomPaint(
            painter: _RingPainter(fraction: metrics.health / 100),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AuroraCount(
                    value: metrics.health.toDouble(),
                    duration: const Duration(milliseconds: 1300),
                    builder: (context, value) => Text(
                      '${value.round()}',
                      style: const TextStyle(
                        fontFamily: 'ArchitectsDaughter',
                        fontSize: 34,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '% stocked',
                    style: TextStyle(
                      fontFamily: 'ArchitectsDaughter',
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: .75),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _LegendRow(
                color: lab.sage,
                label: 'Healthy',
                value: metrics.healthy,
              ),
              const SizedBox(height: 10),
              _LegendRow(
                color: lab.clay,
                label: 'Low',
                value: metrics.low,
              ),
              const SizedBox(height: 10),
              _LegendRow(
                color: lab.berry,
                label: 'Empty',
                value: metrics.empty,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            // A row that counts zero keeps its key colour at dust strength rather
            // than shouting green at '0 healthy'. Same rule the shelf's filter
            // words now follow: tone follows the number, so the tone means
            // something when it appears.
            color: value > 0 ? color : color.withValues(alpha: .22),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'ArchitectsDaughter',
              fontSize: 14,
              color: Colors.white,
            ),
          ),
        ),
        Text(
          '$value',
          style: TextStyle(
            fontFamily: 'ArchitectsDaughter',
            fontSize: 19,
            fontWeight: FontWeight.w600,
            color: value > 0
                ? Colors.white
                : Colors.white.withValues(alpha: .4),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.fraction});

  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 6;
    const stroke = 10.0;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white.withValues(alpha: .14);
    canvas.drawCircle(center, radius, track);

    final rect = Rect.fromCircle(center: center, radius: radius);
    final progress = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: math.pi * 1.5,
        colors: [Color(0xFFA78BFA), Color(0xFF22D3EE)],
      ).createShader(rect);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction.clamp(0.0, 1.0),
      false,
      progress,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.fraction != fraction;
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.value,
    required this.caption,
    this.suffix = '',
  });

  final int value;
  final String caption;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AuroraCount(
          value: value.toDouble(),
          builder: (context, v) => Text(
            '${v.round()}$suffix',
            style: const TextStyle(
              fontFamily: 'ArchitectsDaughter',
              fontSize: 48,
              height: 1,
              fontWeight: FontWeight.w600,
              letterSpacing: -1.2,
              color: Colors.white,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          caption,
          style: TextStyle(
            fontFamily: 'ArchitectsDaughter',
            fontSize: 12,
            color: Colors.white.withValues(alpha: .75),
          ),
        ),
      ],
    );
  }
}

class _ApparatusCounter extends StatelessWidget {
  const _ApparatusCounter({required this.metrics});

  final HomeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AuroraCount(
          value: metrics.apparatusCount.toDouble(),
          builder: (context, v) => Text(
            '${v.round()}',
            style: const TextStyle(
              fontFamily: 'ArchitectsDaughter',
              fontSize: 44,
              height: 1,
              fontWeight: FontWeight.w600,
              letterSpacing: -1,
              color: Colors.white,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(
              Icons.science_outlined,
              size: 16,
              color: const Color(0xFF86EFAC).withValues(alpha: .9),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'apparatus kinds',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'ArchitectsDaughter',
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: .75),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MiniBars extends StatelessWidget {
  const _MiniBars({required this.metrics});

  final HomeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final peak = metrics.weekPeak;
    return SizedBox(
      height: 62,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < metrics.weekUsage.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: (metrics.weekUsage[i] / peak).clamp(.08, 1),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(7),
                          bottom: Radius.circular(3),
                        ),
                        gradient: i == metrics.weekUsage.length - 1
                            ? const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFFFDA4AF), Color(0xFFFB923C)],
                              )
                            : auroraGradient,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MostUsed extends StatelessWidget {
  const _MostUsed({required this.metrics});

  final HomeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final item = metrics.mostUsed;
    if (item == null) {
      return Text('—', style: context.aside);
    }
    final share = (1 - item.metrics.fill).clamp(0.0, 1.0);
    final initials = _initialsFor(item.name);
    return SizedBox(
      width: 62,
      height: 62,
      child: CustomPaint(
        painter: _RingPainter(fraction: share),
        child: Center(
          child: Text(
            initials,
            style: const TextStyle(
              fontFamily: 'ArchitectsDaughter',
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  static String _initialsFor(String name) {
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, math.min(2, parts.first.length));
    }
    return parts.first[0] + parts.last[0];
  }
}

class _Activity extends StatelessWidget {
  const _Activity({required this.metrics});

  final HomeMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final logs = metrics.activity.take(3).toList();
    if (logs.isEmpty) {
      return Text('No activity yet', style: context.aside);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < logs.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: i == 0
                    ? const Color(0xFFA78BFA).withValues(alpha: .25)
                    : Colors.white.withValues(alpha: .08),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _describe(logs[i]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'ArchitectsDaughter',
                        fontSize: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(_ago(logs[i].loggedAt), style: context.label),
                ],
              ),
            ),
          ),
      ],
    );
  }

  static String _describe(ConsumptionLog log) {
    final verb = switch (log.action) {
      InventoryAction.restock => 'Restocked',
      InventoryAction.consume => 'Consumed',
      InventoryAction.breakage => 'Broken',
    };
    return '$verb ${formatQuantity(log.amount)}';
  }

  static String _ago(DateTime when) {
    final minutes = DateTime.now().difference(when).inMinutes;
    if (minutes < 1) return 'just now';
    if (minutes < 60) return '${minutes}m ago';
    final hours = minutes ~/ 60;
    if (hours < 24) return '${hours}h ago';
    return '${hours ~/ 24}d ago';
  }
}
