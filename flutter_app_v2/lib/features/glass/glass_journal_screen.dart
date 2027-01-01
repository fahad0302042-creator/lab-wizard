import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/models.dart';
import 'glass_day_groups.dart';

/// What happened, newest first.
///
/// The journal is the app's memory, so this screen keeps three rules from the
/// old one: an event outlives its item (the row still renders, with the name it
/// was recorded under or a straight "removed item"), the verb is a word rather
/// than only a colour, and undo is two deliberate taps because reverting last
/// week's entry moves today's quantity.
class GlassJournalScreen extends ConsumerStatefulWidget {
  const GlassJournalScreen({super.key});

  @override
  ConsumerState<GlassJournalScreen> createState() =>
      _GlassJournalScreenState();
}

class _GlassJournalScreenState extends ConsumerState<GlassJournalScreen> {
  /// The entry whose undo word is armed, waiting for the second tap.
  String? _armed;
  bool _busy = false;

  Future<void> _undo(ConsumptionLog log) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _armed = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(inventoryProvider.notifier).undoAction(log);
      if (!mounted) return;
      GlassToast.showVia(
        messenger,
        'Undone · ${formatQuantity(log.amount)} was put back',
      );
    } catch (error) {
      if (!mounted) return;
      GlassToast.showVia(messenger, friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final state = ref.watch(inventoryProvider);
    final groups = groupLogsByDay(state.logs);
    final names = <String, String>{};
    final units = <String, String>{};
    for (final item in state.chemicals) {
      names[item.id] = item.name;
      units[item.id] = item.unit;
    }
    for (final item in state.apparatus) {
      names[item.id] = item.name;
      units[item.id] = 'pcs';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 118),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Journal',
                style: GlassType.pageTitle.copyWith(color: glass.text),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${state.logs.length} entries',
                  style: GlassType.caption.copyWith(color: glass.textSoft),
                ),
              ),
            ],
          ),
        ),
        if (groups.isEmpty) ...[
          const SizedBox(height: 20),
          GlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 30),
            child: Column(
              children: [
                Text(
                  'Nothing logged yet',
                  style: GlassType.rowTitle.copyWith(color: glass.text),
                ),
                const SizedBox(height: 5),
                Text(
                  'Every use, restock and breakage lands here',
                  textAlign: TextAlign.center,
                  style: GlassType.caption.copyWith(color: glass.textDim),
                ),
              ],
            ),
          ),
        ],
        for (final group in groups) ...[
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                Text(
                  group.label.toUpperCase(),
                  style: GlassType.section.copyWith(color: glass.textSoft),
                ),
                const Spacer(),
                Text(
                  '${group.logs.length}',
                  style: GlassType.caption.copyWith(color: glass.textDim),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          GlassPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < group.logs.length; i++)
                  _JournalRow(
                    log: group.logs[i],
                    name: names[group.logs[i].itemId] ?? 'Removed item',
                    unit: units[group.logs[i].itemId] ?? '',
                    armed: _armed == group.logs[i].id,
                    divider: i < group.logs.length - 1,
                    onArm: () {
                      HapticFeedback.selectionClick();
                      setState(() => _armed = group.logs[i].id);
                    },
                    onUndo: () => _undo(group.logs[i]),
                  ),
              ],
            ),
          ),
        ],
        if (groups.isNotEmpty) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Undo reverses the quantity and removes the entry. The item keeps '
              'its history either way — nothing here is edited in place.',
              textAlign: TextAlign.center,
              style: GlassType.caption.copyWith(
                color: glass.textDim,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _JournalRow extends StatelessWidget {
  const _JournalRow({
    required this.log,
    required this.name,
    required this.unit,
    required this.armed,
    required this.divider,
    required this.onArm,
    required this.onUndo,
  });

  final ConsumptionLog log;
  final String name;
  final String unit;
  final bool armed;
  final bool divider;
  final VoidCallback onArm;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final restock = log.action == InventoryAction.restock;
    final broken = log.action == InventoryAction.breakage;
    final tone = restock
        ? glass.green
        : broken
        ? glass.red
        : glass.orange;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        border: divider
            ? Border(bottom: BorderSide(color: glass.hairline, width: .5))
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 42,
            child: Text(
              DateFormat('HH:mm').format(log.loggedAt.toLocal()),
              style: GlassType.mono.copyWith(
                color: glass.textDim,
                fontSize: 11,
              ),
            ),
          ),
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tone.withValues(alpha: .2),
              shape: BoxShape.circle,
              border: Border.all(color: tone.withValues(alpha: .3), width: .5),
            ),
            child: Text(
              restock
                  ? '+'
                  : broken
                  ? '!'
                  : '−',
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
                  '${_verb(log.action)}${log.note.isEmpty ? '' : ' · ${log.note}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassType.caption.copyWith(
                    color: glass.textSoft,
                    fontSize: 11.5,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: armed ? onUndo : onArm,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5, bottom: 1),
                    child: Text(
                      armed ? 'tap again to undo' : 'undo',
                      style: GlassType.caption.copyWith(
                        color: armed ? glass.orange : glass.textDim,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${restock ? '+' : '−'}${formatQuantity(log.amount)} '
            '${unit.isEmpty ? '' : unit}',
            style: GlassType.numeral.copyWith(
              color: restock ? glass.green : glass.text,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  static String _verb(InventoryAction action) => switch (action) {
    InventoryAction.consume => 'used',
    InventoryAction.restock => 'restocked',
    InventoryAction.breakage => 'broke',
  };
}
