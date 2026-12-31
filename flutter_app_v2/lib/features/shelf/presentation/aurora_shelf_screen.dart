import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/aurora_motion.dart';
import '../../../core/error_text.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/chalk_theme.dart';
import '../../../core/widgets/chalk/chalk_frame.dart';
import '../../../core/theme/aurora_theme.dart';
import '../../../core/widgets/aurora.dart';
import '../../../core/widgets/aurora_sheet.dart';
import '../../copilot/presentation/copilot_screen.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../quicklog/domain/last_use.dart';
import '../../reports/presentation/order_plan_screen.dart';
import '../../session/presentation/session_screen.dart';
import 'aurora_add_item_sheet.dart';
import 'aurora_dial_sheet.dart';
import 'aurora_shelf_row.dart';
import 'qr_labels_screen.dart';

/// Aurora Bento — Stock.
///
/// One shelf screen used by both the **Chems** and **Gear** tabs: filter chips,
/// expandable rows with a fill bar, −/+ stepping and the Dial sheet. Passing a
/// [kind] narrows it to chemicals or apparatus; omitting it shows both. Every
/// mutation goes through [InventoryProvider.applyAction], so the offline outbox,
/// undo, correction and low-stock alerts behave exactly as before.
class AuroraStockScreen extends ConsumerStatefulWidget {
  const AuroraStockScreen({this.kind, super.key});

  /// Which shelf this tab shows. Null shows everything.
  final ItemKind? kind;

  @override
  ConsumerState<AuroraStockScreen> createState() => _AuroraStockScreenState();
}

enum _StockFilter { all, healthy, low, empty }

class _AuroraStockScreenState extends ConsumerState<AuroraStockScreen> {
  final _search = TextEditingController();
  _StockFilter _filter = _StockFilter.all;
  bool _searching = false;
  String? _expandedId;
  ConsumptionLog? _undo;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _isChemical => widget.kind == ItemKind.chemical;
  bool get _isApparatus => widget.kind == ItemKind.apparatus;

  /// Every item this tab covers, before any filter or search.
  List<ItemView> _shelf(InventoryState state) => <ItemView>[
    if (widget.kind == null || _isChemical)
      ...state.chemicals.map(ItemView.fromChemical),
    if (widget.kind == null || _isApparatus)
      ...state.apparatus.map(ItemView.fromApparatus),
  ];

  /// How many items sit under each chip, so the filter bar reports the same
  /// totals the header count shows: All = every item on this shelf.
  Map<_StockFilter, int> _counts(List<ItemView> shelf) {
    var healthy = 0;
    var low = 0;
    var empty = 0;
    for (final item in shelf) {
      switch (item.metrics.signal) {
        case StockSignal.fine:
          healthy++;
        case StockSignal.order:
          low++;
        case StockSignal.empty:
          empty++;
      }
    }
    return {
      _StockFilter.all: shelf.length,
      _StockFilter.healthy: healthy,
      _StockFilter.low: low,
      _StockFilter.empty: empty,
    };
  }

  bool _matches(_StockFilter filter, ItemView item) =>
      switch (filter) {
        _StockFilter.all => true,
        _StockFilter.healthy => item.metrics.signal == StockSignal.fine,
        _StockFilter.low => item.metrics.signal == StockSignal.order,
        _StockFilter.empty => item.quantity <= 0,
      };

  List<ItemView> _items(InventoryState state) {
    final query = _search.text.trim().toLowerCase();
    final filtered = _shelf(state).where((item) {
      if (!_matches(_filter, item)) return false;
      if (query.isEmpty) return true;
      return '${item.name} ${item.subtitle} ${item.notes}'
          .toLowerCase()
          .contains(query);
    }).toList();
    // Problems first, then alphabetical: an empty jar is the one you came to
    // the shelf for, and the order is stable so a row never jumps on re-sort.
    int rank(ItemView item) => switch (item.metrics.signal) {
      StockSignal.empty => 0,
      StockSignal.order => 1,
      StockSignal.fine => 2,
    };
    filtered.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return filtered;
  }

  Future<void> _step(ItemView item, int direction) async {
    final step = item.isChemical
        ? (item.initialQuantity > 0
              ? (item.initialQuantity * .1)
                    .roundToDouble()
                    .clamp(1.0, 9999.0)
                    .toDouble()
              : 1.0)
        : 1.0;
    final amount = direction < 0
        ? (item.quantity < step ? item.quantity : step)
        : step;
    if (amount <= 0) return;
    HapticFeedback.selectionClick();
    try {
      final log = await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: item.id,
            itemType: item.kind,
            action: direction < 0
                ? (item.isChemical
                      ? InventoryAction.consume
                      : InventoryAction.breakage)
                : InventoryAction.restock,
            amount: amount,
            note: '',
            date: DateTime.now(),
          );
      ref.read(soundServiceProvider).play(
        direction < 0 ? LabSound.broke : LabSound.backIn,
      );
      if (mounted) setState(() => _undo = log);
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  Future<void> _dial(ItemView item, {bool startRestock = false}) async {
    final log = await showAuroraDialSheet(
      context,
      item,
      startRestock: startRestock,
    );
    if (log != null && mounted) setState(() => _undo = log);
  }

  Future<void> _undoLast() async {
    final log = _undo;
    if (log == null) return;
    setState(() => _undo = null);
    HapticFeedback.mediumImpact();
    try {
      await ref.read(inventoryProvider.notifier).undoAction(log);
      ref.read(soundServiceProvider).play(LabSound.undo);
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  /// "161 chemicals · 0 low · 8 empty" for the header. Counts come from the
  /// same pass as the filter chips, so the two never disagree.
  String _headerCountLine(int total, Map<_StockFilter, int> counts) {
    final noun = switch (widget.kind) {
      ItemKind.chemical => total == 1 ? 'chemical' : 'chemicals',
      ItemKind.apparatus => total == 1 ? 'apparatus piece' : 'apparatus pieces',
      null => total == 1 ? 'item' : 'items',
    };
    final parts = <String>['$total $noun'];
    if (counts[_StockFilter.low]! > 0) {
      parts.add('${counts[_StockFilter.low]} low');
    }
    if (counts[_StockFilter.empty]! > 0) {
      parts.add('${counts[_StockFilter.empty]} empty');
    }
    return parts.join(' · ');
  }

  /// The empty state says what the filter actually means, so an empty
  /// "Low" list never reads like a broken shelf.
  String _emptyMessage() {
    final searching = _search.text.trim().isNotEmpty;
    final filtered = _filter != _StockFilter.all;
    if (searching) {
      return filtered
          ? 'Nothing in "${_filterLabel(_filter)}" matches that search'
          : 'Nothing matches that search';
    }
    switch (_filter) {
      case _StockFilter.all:
        return _isApparatus
            ? 'No apparatus on the shelf yet'
            : _isChemical
            ? 'No chemicals on the shelf yet'
            : 'The shelf is empty';
      case _StockFilter.healthy:
        return 'Nothing is healthy yet — no item is above its order level';
      case _StockFilter.low:
        return 'Nothing is running low. Set an order level on an item to be '
            'warned before it runs out';
      case _StockFilter.empty:
        return 'Nothing is empty right now';
    }
  }

  Future<void> _openMenu() async {
    final state = ref.read(inventoryProvider);
    await showAuroraSheet<void>(
      context: context,
      builder: (sheetContext) => AuroraSheet(
        eyebrow: switch (widget.kind) {
          ItemKind.chemical => 'CHEMICALS',
          ItemKind.apparatus => 'APPARATUS',
          null => 'STOCK',
        },
        title: 'Stock actions',
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuroraMenuTile(
                icon: Icons.add_rounded,
                title: 'Add a reagent',
                subtitle: 'A new chemical on the shelf',
                accent: const Color(0xFF22D3EE),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showAuroraAddItemSheet(context, ItemKind.chemical);
                },
              ),
              AuroraMenuTile(
                icon: Icons.science_outlined,
                title: 'Add apparatus',
                subtitle: 'Glassware, heating, balances',
                accent: const Color(0xFF4ADE80),
                onTap: () {
                  Navigator.pop(sheetContext);
                  showAuroraAddItemSheet(context, ItemKind.apparatus);
                },
              ),
              AuroraMenuTile(
                icon: Icons.playlist_add_rounded,
                title: 'Log a whole session',
                subtitle: 'Several items, one screen',
                accent: const Color(0xFFA78BFA),
                onTap: () {
                  Navigator.pop(sheetContext);
                  openSession(context);
                },
              ),
              AuroraMenuTile(
                icon: Icons.mic_none_rounded,
                title: 'Say what you used',
                subtitle: 'Speak or type a sentence — it logs it',
                accent: const Color(0xFFFB7185),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(CopilotScreen.route());
                },
              ),
              AuroraMenuTile(
                icon: Icons.shopping_cart_outlined,
                title: 'Order plan',
                subtitle: state.needsOrdering.isEmpty
                    ? 'Nothing needs ordering'
                    : '${state.needsOrdering.length} to order',
                accent: const Color(0xFFFBBF24),
                onTap: state.needsOrdering.isEmpty
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                OrderPlanScreen(items: state.needsOrdering),
                          ),
                        );
                      },
              ),
              AuroraMenuTile(
                icon: Icons.qr_code_2_rounded,
                title: 'Print QR labels',
                subtitle: 'A4 sheets for the bottles',
                accent: const Color(0xFFF0ABFC),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const QrLabelScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final palette = context.chalk;
    final state = ref.watch(inventoryProvider);
    final items = _items(state);
    final all = _shelf(state);
    final counts = _counts(all);
    final title = switch (widget.kind) {
      ItemKind.chemical => 'Chemicals',
      ItemKind.apparatus => 'Apparatus',
      null => 'All stock',
    };
    return Stack(
      children: [
        RefreshIndicator(
          color: lab.cyan,
          backgroundColor: lab.card,
          onRefresh: ref.read(inventoryProvider.notifier).refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                sliver: SliverToBoxAdapter(
                  child: RiseIn(
                    index: 0,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Inventory', style: context.auroraEyebrow),
                              const SizedBox(height: 2),
                              Text(title, style: context.auroraTitle),
                              const SizedBox(height: 4),
                              // The same total the All chip shows, spelled out
                              // so the header and the chips agree and the
                              // number is not hidden inside the menu button.
                              Text(
                                _headerCountLine(all.length, counts),
                                key: const ValueKey<String>('stock-count'),
                                style: context.label.copyWith(fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Stock actions',
                          child: GestureDetector(
                            key: const ValueKey<String>('stock-menu'),
                            onTap: _openMenu,
                            child: Container(
                              width: 46,
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: .10),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: .18),
                                ),
                              ),
                              child: Icon(
                                Icons.tune_rounded,
                                size: 20,
                                color: lab.ink,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Column(
                    children: [
                      if (_searching)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TextField(
                            controller: _search,
                            autofocus: true,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search, size: 19),
                              hintText: 'Search name, formula or notes',
                              suffixIcon: IconButton(
                                tooltip: 'Close search',
                                icon: const Icon(Icons.close_rounded, size: 19),
                                onPressed: () => setState(() {
                                  _searching = false;
                                  _search.clear();
                                }),
                              ),
                            ),
                          ),
                        ),
                      _FilterBar(
                        filter: _filter,
                        counts: counts,
                        onFilter: (value) => setState(() => _filter = value),
                        onSearch: () => setState(() => _searching = true),
                      ),
                      // `unsynced`, not `pendingCount > 0`: a change that has run
                      // out of retries is no longer pending, so gating on
                      // pending alone would render no notice at all in exactly the
                      // case that needs one.
                      if (state.error != null || state.unsynced)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: _SyncNotice(
                            // Stuck outranks pending: "4 waiting to upload" is a
                            // reassurance, and it would be the wrong one if some
                            // of those four have already been refused four times
                            // each. Say the harder thing first.
                            pending: state.unsynced,
                            message: state.stuckCount > 0
                                ? '${state.stuckCount} change'
                                      '${state.stuckCount == 1 ? '' : 's'} '
                                      'refused \u2014 not saved'
                                : state.pendingCount > 0
                                ? '${state.pendingCount} waiting to upload'
                                : state.error!,
                          ),
                        ),
                      if (state.loading && items.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 60),
                          child: Center(
                            child: SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (!(state.loading && items.isEmpty) && items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _emptyMessage(),
                            style: context.aside.copyWith(fontSize: 17),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => showAuroraAddItemSheet(
                              context,
                              widget.kind ?? ItemKind.chemical,
                            ),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: Text(
                              _isApparatus ? 'Add apparatus' : 'Add a reagent',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 150),
                  sliver: SliverList.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return AuroraShelfRow(
                        key: ValueKey('aurora-${item.id}'),
                        index: index,
                        item: item,
                        expanded: _expandedId == item.id,
                        onToggle: () => setState(() {
                          _expandedId = _expandedId == item.id ? null : item.id;
                        }),
                        onStep: (direction) => _step(item, direction),
                        onDial: () => _dial(item),
                        // Swipe right = use, swipe left = restock. The swipe
                        // opens the Dial in that mode; nothing is written
                        // until Apply, so a swipe can never log a surprise.
                        onSwipe: (direction) =>
                            _dial(item, startRestock: direction < 0),
                        lastUse: LastUse.forItem(state.logs, item.id),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
        // There is no snackbar here any more. The spec is explicit: undo on a
        // board is an object, not an interruption — the eraser lying in the tray,
        // in the same place on every visit, inert when there is nothing to undo.
        //
        // The toast was worse on both counts. It expired on a timer, so an undo
        // missed while reading the list was simply gone, and it floated over the
        // shelf it was talking about. The tray is static, and the sticks beside it
        // carry the shelf's own counts, so the same row of chalk also answers
        // 'how bad is it' without a second read of the list.
        Positioned(
          left: 0,
          right: 0,
          bottom: 92,
          child: ChalkTray(
            sticks: <ChalkStick>[
              ChalkStick(
                color: palette.pink,
                length: 14.0 + 7 * (counts[_StockFilter.empty] ?? 0).clamp(0, 4),
                lit: (counts[_StockFilter.empty] ?? 0) > 0,
                label: '${counts[_StockFilter.empty] ?? 0} empty',
              ),
              ChalkStick(
                color: palette.yellow,
                length: 14.0 + 7 * (counts[_StockFilter.low] ?? 0).clamp(0, 4),
                lit: (counts[_StockFilter.low] ?? 0) > 0,
                label: '${counts[_StockFilter.low] ?? 0} low',
              ),
              // The blue stick is the sync state, and it lights pink on the same
              // refusal the settings screen names: a change the server rejected
              // four times has to be visible where the shelf is used, not only
              // three taps away in a settings page.
              ChalkStick(
                color: state.stuckCount > 0 ? palette.pink : palette.blue,
                length: 14.0,
                lit: state.stuckCount > 0,
                label: state.stuckCount > 0
                    ? '${state.stuckCount} refused'
                    : 'synced',
              ),
            ],
            onUndo: _undo == null ? null : _undoLast,
            undoEnabled: _undo != null,
          ),
        ),
      ],
    );
  }
}

String _filterLabel(_StockFilter value) => switch (value) {
  _StockFilter.all => 'All',
  _StockFilter.healthy => 'Healthy',
  _StockFilter.low => 'Low',
  _StockFilter.empty => 'Empty',
};

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.filter,
    required this.counts,
    required this.onFilter,
    required this.onSearch,
  });

  final _StockFilter filter;

  /// How many items each chip would show. The same source the header count
  /// uses, so the header and the chips can never disagree.
  final Map<_StockFilter, int> counts;
  final ValueChanged<_StockFilter> onFilter;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final entries = <(_StockFilter, String)>[
      (_StockFilter.all, 'All'),
      (_StockFilter.healthy, 'Healthy'),
      (_StockFilter.low, 'Low'),
      (_StockFilter.empty, 'Empty'),
    ];
    final index = entries.indexWhere((entry) => entry.$1 == filter);
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final segment = (width - 8) / entries.length;
              return Container(
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  color: Colors.white.withValues(alpha: .08),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .17),
                  ),
                ),
                child: Stack(
                  children: [
                    AnimatedPositioned(
                      duration: LabMotion.of(
                        context,
                        const Duration(milliseconds: 650),
                      ),
                      curve: Aurora.navPill,
                      left: 4 + segment * index,
                      top: 4,
                      bottom: 4,
                      width: segment,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          gradient: auroraGradient,
                          
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        for (final (value, label) in entries)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: value == filter,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  onFilter(value);
                                },
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          label,
                                          style: TextStyle(
                                            fontFamily: 'ArchitectsDaughter',
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: value == filter
                                                ? Colors.white
                                                : Colors.white
                                                      .withValues(alpha: .75),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${counts[value] ?? 0}',
                                          style: TextStyle(
                                            fontFamily: 'JetBrainsMono',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: value == filter
                                                ? Colors.white
                                                    .withValues(alpha: .85)
                                                : Colors.white
                                                      .withValues(alpha: .55),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 44,
          height: 44,
          child: OutlinedButton(
            onPressed: onSearch,
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.zero,
              backgroundColor: Colors.white.withValues(alpha: .08),
              side: BorderSide(color: Colors.white.withValues(alpha: .17)),
            ),
            child: const Icon(Icons.search_rounded, size: 20),
          ),
        ),
      ],
    );
  }
}

class _SyncNotice extends StatelessWidget {
  const _SyncNotice({required this.pending, required this.message});

  final bool pending;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: (pending ? context.lab.clay : context.lab.berry)
            .withValues(alpha: .18),
      ),
      child: Row(
        children: [
          Icon(
            pending ? Icons.cloud_upload_outlined : Icons.cloud_off_outlined,
            size: 16,
            color: pending ? context.lab.clay : context.lab.berry,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontFamily: 'ArchitectsDaughter',
                fontSize: 12.5,
                color: context.lab.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
