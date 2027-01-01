import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';
import 'glass_add_item_sheet.dart';
import 'glass_item_row.dart';
import 'glass_item_sheet.dart';
import 'glass_usage.dart';

enum _Filter { all, low, empty }

/// One tab, two sides: chemicals on the left, apparatus on the right.
///
/// They are separate lists because they are separate tables with separate rules
/// — one is measured, the other counted — and mixing them into a single
/// alphabetical list made "how much HCl is left" a hunt. Kept in one tab because
/// a person looking for *something* on the shelf does not yet know which table
/// it lives in.
class GlassStockScreen extends ConsumerStatefulWidget {
  const GlassStockScreen({super.key});

  @override
  ConsumerState<GlassStockScreen> createState() => _GlassStockScreenState();
}

class _GlassStockScreenState extends ConsumerState<GlassStockScreen> {
  int _pane = 0;
  _Filter _filter = _Filter.all;
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(ItemView item) {
    final query = _query.trim().toLowerCase();
    if (query.isNotEmpty) {
      final haystack =
          '${item.name} ${item.subtitle} ${item.notes}'.toLowerCase();
      if (!haystack.contains(query)) return false;
    }
    return switch (_filter) {
      _Filter.all => true,
      _Filter.low => _signal(item) == StockState.low,
      _Filter.empty => _signal(item) == StockState.empty,
    };
  }

  static StockState _signal(ItemView item) {
    if (item.quantity <= 0) return StockState.empty;
    if (item.threshold > 0 && item.quantity <= item.threshold) {
      return StockState.low;
    }
    return StockState.healthy;
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final state = ref.watch(inventoryProvider);
    final chemicals = state.chemicals.map(ItemView.fromChemical).toList();
    final apparatus = state.apparatus.map(ItemView.fromApparatus).toList();
    final usage = usageByItem(state.logs);
    final current = (_pane == 0 ? chemicals : apparatus)
        .where(_matches)
        .toList();
    final side = _pane == 0 ? 'chemicals' : 'apparatus';

    return RefreshIndicator(
      onRefresh: () => ref.read(inventoryProvider.notifier).refresh(),
      color: glass.blue,
      backgroundColor: const Color(0xFF151923),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 118),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Stock',
                  style: GlassType.pageTitle.copyWith(color: glass.text),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${current.length} $side',
                    style: GlassType.caption.copyWith(color: glass.textSoft),
                  ),
                ),
                const SizedBox(width: 10),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => showGlassAddItemSheet(
                    context,
                    _pane == 0 ? ItemKind.chemical : ItemKind.apparatus,
                  ),
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: glass.blue.withValues(alpha: .22),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: glass.blue.withValues(alpha: .5),
                        width: .5,
                      ),
                    ),
                    child: Icon(Icons.add, size: 18, color: glass.blue),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          GlassSegmented(
            labels: [
              '‹ Chemicals ${chemicals.length}',
              'Apparatus ${apparatus.length} ›',
            ],
            index: _pane,
            onChanged: (index) => setState(() => _pane = index),
          ),
          const SizedBox(height: 12),
          GlassPanel(
            radius: GlassRadius.row,
            blur: 20,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(
              children: [
                Icon(Icons.search, size: 17, color: glass.textSoft),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _search,
                    onChanged: (value) => setState(() => _query = value),
                    cursorColor: glass.blue,
                    style: GlassType.rowTitle.copyWith(
                      color: glass.text,
                      fontSize: 15,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      hintText: 'Search $side',
                      hintStyle: GlassType.body.copyWith(
                        color: glass.textDim,
                      ),
                    ),
                  ),
                ),
                if (_query.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _search.clear();
                      setState(() => _query = '');
                    },
                    child: Icon(
                      Icons.cancel,
                      size: 16,
                      color: glass.textDim,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final filter in _Filter.values) ...[
                GlassPill(
                  label: switch (filter) {
                    _Filter.all => 'All',
                    _Filter.low => 'Low',
                    _Filter.empty => 'Empty',
                  },
                  selected: _filter == filter,
                  onTap: () => setState(() => _filter = filter),
                ),
                if (filter != _Filter.values.last) const SizedBox(width: 7),
              ],
            ],
          ),
          const SizedBox(height: 12),
          if (state.loading && current.isEmpty)
            const _SkeletonList()
          else if (current.isEmpty)
            _EmptyPane(
              message: _query.isEmpty
                  ? 'No $side match this filter'
                  : 'Nothing in $side matches “$_query”',
            )
          else
            GlassPanel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 0; i < current.length; i++)
                    GlassItemRow(
                      item: current[i],
                      used: usage[current[i].id] ?? 0,
                      showDivider: i < current.length - 1,
                      onOpen: () => showGlassItemSheet(
                        context,
                        item: current[i],
                      ),
                      onAction: (action) => showGlassItemSheet(
                        context,
                        item: current[i],
                        initial: action,
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              'swipe a row for 21-day use · open the item for the chart',
              textAlign: TextAlign.center,
              style: GlassType.caption.copyWith(
                color: glass.textDim,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPane extends StatelessWidget {
  const _EmptyPane({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
      child: Column(
        children: [
          Text(
            'Nothing here',
            style: GlassType.rowTitle.copyWith(color: glass.text),
          ),
          const SizedBox(height: 5),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GlassType.caption.copyWith(color: glass.textDim),
          ),
        ],
      ),
    );
  }
}

class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    return const GlassPanel(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 30),
      child: Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}
