import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/models.dart';
import 'glass_item_row.dart';
import 'glass_item_sheet.dart';
import 'glass_usage.dart';

/// The first screen: what the shelf looks like right now, and what wants you.
///
/// Three numbers at the top (entries today, items below their order level, items
/// on the shelf), then the bottles that need attention, then the last few things
/// that happened. No hero headline and no chart — this screen is read in the two
/// seconds between putting gloves on and opening a cupboard.
class GlassTodayScreen extends ConsumerWidget {
  const GlassTodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final state = ref.watch(inventoryProvider);
    final now = DateTime.now();
    final todayEntries = state.logs
        .where((log) => DateUtils.isSameDay(log.loggedAt, now))
        .length;
    final attention = state.needsOrdering;
    final total = state.chemicals.length + state.apparatus.length;
    final usage = usageByItem(state.logs);
    final recent = state.logs.take(4).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 118),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Today',
                style: GlassType.pageTitle.copyWith(color: glass.text),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  DateFormat('EEE d MMM').format(now),
                  style: GlassType.caption.copyWith(color: glass.textSoft),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _Stat(
                value: '$todayEntries',
                label: 'entries today',
                tone: glass.text,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _Stat(
                value: '${attention.length}',
                label: 'need ordering',
                tone: attention.isEmpty ? glass.text : glass.orange,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _Stat(
                value: '$total',
                label: 'on the shelf',
                tone: glass.text,
              ),
            ),
          ],
        ),
        if (state.stuckCount > 0) ...[
          const SizedBox(height: 12),
          _Banner(
            text: '${state.stuckCount} change'
                '${state.stuckCount == 1 ? '' : 's'} refused by the server',
            action: 'Retry',
            onTap: () => ref.read(inventoryProvider.notifier).retryStuck(),
            tone: glass.red,
          ),
        ] else if (state.unsynced) ...[
          const SizedBox(height: 12),
          _Banner(
            text: '${state.pendingCount} change'
                '${state.pendingCount == 1 ? '' : 's'} waiting to sync',
            action: 'Sync',
            onTap: () => ref.read(inventoryProvider.notifier).refresh(),
            tone: glass.orange,
          ),
        ],
        const SizedBox(height: 18),
        _SectionHeader(
          label: 'Needs attention',
          trailing: '${attention.length}',
        ),
        const SizedBox(height: 8),
        if (attention.isEmpty)
          GlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Column(
              children: [
                Text(
                  'Everything is fine',
                  style: GlassType.rowTitle.copyWith(color: glass.text),
                ),
                const SizedBox(height: 4),
                Text(
                  'No item is below its order level',
                  style: GlassType.caption.copyWith(color: glass.textDim),
                ),
              ],
            ),
          )
        else
          GlassPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < attention.length && i < 4; i++)
                  GlassItemRow(
                    item: attention[i],
                    used: usage[attention[i].id] ?? 0,
                    showDivider: i < attention.length - 1 && i < 3,
                    onOpen: () =>
                        showGlassItemSheet(context, item: attention[i]),
                    onAction: (action) => showGlassItemSheet(
                      context,
                      item: attention[i],
                      initial: action,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        _SectionHeader(
          label: 'Recent activity',
          trailing: '$todayEntries today',
        ),
        const SizedBox(height: 8),
        GlassPanel(
          padding: EdgeInsets.zero,
          child: recent.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text(
                      'Nothing logged yet',
                      style: GlassType.caption.copyWith(color: glass.textDim),
                    ),
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < recent.length; i++)
                      _ActivityRow(
                        log: recent[i],
                        name: _nameFor(state, recent[i].itemId),
                        unit: _unitFor(state, recent[i].itemId),
                        divider: i < recent.length - 1,
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  static String _nameFor(InventoryState state, String id) {
    for (final item in state.chemicals) {
      if (item.id == id) return item.name;
    }
    for (final item in state.apparatus) {
      if (item.id == id) return item.name;
    }
    // The event outlives the item; say so rather than dropping the row.
    return 'Removed item';
  }

  static String _unitFor(InventoryState state, String id) {
    for (final item in state.chemicals) {
      if (item.id == id) return item.unit;
    }
    return 'pcs';
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.tone});

  final String value;
  final String label;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GlassPanel(
      radius: GlassRadius.tile,
      blur: 22,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: GlassType.statNumber.copyWith(color: tone)),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 2,
            style: GlassType.caption.copyWith(
              color: glass.textSoft,
              fontSize: 11,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, required this.trailing});

  final String label;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: GlassType.section.copyWith(color: glass.textSoft),
          ),
          const Spacer(),
          Text(
            trailing,
            style: GlassType.caption.copyWith(
              color: glass.textDim,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.action,
    required this.onTap,
    required this.tone,
  });

  final String text;
  final String action;
  final VoidCallback onTap;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GlassPanel(
      radius: GlassRadius.row,
      blur: 20,
      padding: const EdgeInsets.fromLTRB(13, 10, 8, 10),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: GlassType.body.copyWith(color: glass.text, fontSize: 12.5),
            ),
          ),
          TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: glass.blue,
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              action,
              style: GlassType.caption.copyWith(
                color: glass.blue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.log,
    required this.name,
    required this.unit,
    required this.divider,
  });

  final ConsumptionLog log;
  final String name;
  final String unit;
  final bool divider;

  static String _verb(InventoryAction action) => switch (action) {
    InventoryAction.consume => 'used',
    InventoryAction.restock => 'restocked',
    InventoryAction.breakage => 'broke',
  };

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final restock = log.action == InventoryAction.restock;
    final tone = restock
        ? glass.green
        : log.action == InventoryAction.breakage
        ? glass.red
        : glass.orange;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        border: divider
            ? Border(bottom: BorderSide(color: glass.hairline, width: .5))
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: .18),
              shape: BoxShape.circle,
              border: Border.all(color: tone.withValues(alpha: .3), width: .5),
            ),
            child: Text(
              restock ? '+' : '−',
              style: GlassType.mono.copyWith(color: tone, fontSize: 12),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassType.rowTitle.copyWith(
                    color: glass.text,
                    fontSize: 14.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_verb(log.action)} · ${DateFormat('HH:mm').format(log.loggedAt)}'
                  '${log.note.isEmpty ? '' : ' · ${log.note}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassType.caption.copyWith(
                    color: glass.textSoft,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${restock ? '+' : '−'}${formatQuantity(log.amount)} $unit',
            style: GlassType.numeral.copyWith(
              color: restock ? glass.green : glass.text,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
