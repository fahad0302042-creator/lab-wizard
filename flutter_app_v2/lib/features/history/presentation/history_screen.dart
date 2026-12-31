import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_frame.dart';
import 'package:lab_wizard_v2/core/widgets/chalk/chalk_marks.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

/// The log: what happened, newest first.
///
/// This replaced Quick log, whose card deck was a *way to record* — the recording
/// now happens on the item itself, which is where you are standing when you use
/// something. What stayed is the other half of that screen's job, the half nothing
/// else in the app did: a list of every consumption event in order. The events live
/// in `consumption_logs` and matter more than the interface that wrote them, so
/// taking the deck without putting the history here would have quietly taken data
/// along with it — invisible in the database and gone from the phone.
///
/// Three rules this screen keeps:
///
/// 1. **An event survives its item.** The name is resolved at render time and an
///    unknown id still gets its row, with the amount and the note it was recorded
///    with. Throwing a bottle away must not erase the fact that you used it.
/// 2. **The verb is a word.** `used`, `restocked`, `broke` — colour and shape only
///    emphasise what the word already says, so marker mode and greyscale still read.
/// 3. **Undo an old event deliberately.** Reverting last week's entry moves today's
///    quantity, which is not obvious and is easy to do by accident, so the first tap
///    arms the word and the second one commits. No dialog: the confirmation is the
///    same word changing colour where your thumb already is.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  /// The event whose undo word is armed, waiting for a second tap.
  String? _armed;

  /// The last thing that went wrong, in the app's voice. Undoing an event whose
  /// item has since disappeared throws, and "it failed" is not an answer.
  String? _error;

  static String _verb(InventoryAction action) => switch (action) {
    InventoryAction.consume => 'used',
    InventoryAction.restock => 'restocked',
    InventoryAction.breakage => 'broke',
  };

  static String _dayLabel(DateTime day, DateTime now) {
    final a = DateTime(day.year, day.month, day.day);
    final b = DateTime(now.year, now.month, now.day);
    final back = b.difference(a).inDays;
    const months = [
      'january', 'february', 'march', 'april', 'may', 'june',
      'july', 'august', 'september', 'october', 'november', 'december',
    ];
    const days = [
      'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday',
      'sunday',
    ];
    if (back == 0) return 'today';
    if (back == 1) return 'yesterday';
    // The same shape the shelf header uses: the weekday leads, because a lab week
    // is felt in weekdays, and lowercase because a board has no capitals.
    return '${days[a.weekday - 1]} ${a.day} ${months[a.month - 1]}';
  }

  static String _when(DateTime at, DateTime now) {
    final mins = now.difference(at).inMinutes;
    if (mins < 1) return 'just now';
    if (mins < 60) return '$mins min ago';
    final hours = mins ~/ 60;
    if (hours < 24) return '$hours h ago';
    final days = hours ~/ 24;
    return '$days d ago';
  }

  Future<void> _undo(ConsumptionLog log) async {
    if (_armed != log.id) {
      HapticFeedback.selectionClick();
      setState(() => _armed = log.id);
      return;
    }
    setState(() {
      _armed = null;
      _error = null;
    });
    HapticFeedback.mediumImpact();
    try {
      await ref.read(inventoryProvider.notifier).undoAction(log);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error'.replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(inventoryProvider);
    final chalk = context.chalk;
    final now = DateTime.now();

    // Names come from the live shelf, so an item renamed here shows its new name
    // and an item deleted shows nothing but its id — which is still the truth.
    final names = <String, (String, String)>{
      for (final item in state.chemicals)
        item.id: (item.name, item.unit),
      for (final item in state.apparatus) item.id: (item.name, ''),
    };

    final logs = [...state.logs]..sort(
      (a, b) => b.loggedAt.compareTo(a.loggedAt),
    );

    final rows = <Widget>[];
    String? lastDay;
    for (final log in logs) {
      final day = _dayLabel(log.loggedAt, now);
      if (day != lastDay) {
        lastDay = day;
        rows.add(
          Padding(
            padding: EdgeInsets.only(top: rows.isEmpty ? 0 : 22, bottom: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              // IntrinsicWidth, for the reason the shelf learned in the renders: a
              // mark paints across whatever box it is handed, and an Expanded hands
              // it the whole column, so every day of the week would share one rule.
              child: IntrinsicWidth(
                child: ChalkUnderline(
                  seedKey: 'log-day:$day',
                  color: chalk.chalkDim,
                  child: Text(
                    day,
                    style: ChalkType.written(
                      chalk,
                      size: ChalkType.small,
                      color: chalk.chalkDim,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      rows.add(_row(log, names[log.itemId], now));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 140),
      children: [
        ChalkTitle(
          text: 'Log',
          caption: logs.isEmpty
              ? 'nothing recorded yet'
              : '${logs.length} ${logs.length == 1 ? "entry" : "entries"} · newest first',
        ),
        const SizedBox(height: 14),
        if (state.loading && logs.isEmpty)
          Text('Reading the notebook…', style: context.aside),
        if (!state.loading && logs.isEmpty)
          // The empty state says what to do about it, in the same voice as the rest.
          ChalkNote(
            'Nothing logged yet — open an item on the shelf to record a use.',
            size: 15,
          ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          ChalkNote(_error!, color: chalk.pink, size: 15),
        ],
        ...rows,
      ],
    );
  }

  Widget _row(ConsumptionLog log, (String, String)? item, DateTime now) {
    final chalk = context.chalk;
    final name = item?.$1;
    final unit = item?.$2 ?? '';
    final armed = _armed == log.id;
    final tone = switch (log.action) {
      // A breakage is the one event that has to stop a person scrolling: stock left
      // through no decision of theirs. A restock gets the quiet green. Using a
      // chemical is the normal case and gets no colour at all — this is a list of
      // what happened, not a wall of alerts.
      InventoryAction.breakage => chalk.pink,
      InventoryAction.restock => chalk.green,
      InventoryAction.consume => chalk.chalk,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  // An event whose item is gone still gets its row. Showing
                  // 'something removed' beats hiding the entry, and beats showing a
                  // bare uuid, which reads as damage.
                  name ?? 'an item no longer on the shelf',
                  style: ChalkType.written(
                    chalk,
                    size: ChalkType.body,
                    color: name == null ? chalk.chalkDim : chalk.chalk,
                  ),
                ),
                // The verb is written, not implied by a colour. This is the same
                // rule the shelf rows follow — a state has to be a shape *and* a
                // word, because marker mode, greyscale and a screen reader all
                // fail on the version where only the hue carries it.
                Text(
                  '${_verb(log.action)} · ${_when(log.loggedAt, now)}',
                  style: ChalkType.written(
                    chalk,
                    size: ChalkType.small,
                    color: chalk.chalkDim,
                  ),
                ),
                if (log.note.trim().isNotEmpty)
                  Text(
                    log.note.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ChalkType.written(
                      chalk,
                      size: ChalkType.small,
                      color: chalk.chalkDim,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // No Semantics label here: the row is made of text the platform already
          // reads out in order — the name, then 'used · 2 h ago', then the amount.
          // Wrapping it in a hand-written label would announce the same sentence
          // twice, which is the mistake the old pill-with-a-dot design made in the
          // other direction (it announced nothing at all).
          ChalkNumber(
              // The same formatter the shelf rows use, so 40.0 reads as "40" here and
              // there too. Two ways of writing one number is how a list starts to
              // look like three apps.
              value: formatQuantity(log.amount),
              seedKey: 'log:${log.id}',
              unit: unit,
              size: 20,
              color: tone,
              // null, not a fourth enum value: using something is the ordinary case
              // and gets no drawn decoration at all.
              mark: switch (log.action) {
                InventoryAction.breakage => ChalkNumberMark.box,
                InventoryAction.restock => ChalkNumberMark.underline,
                InventoryAction.consume => null,
              },
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 58,
            child: ChalkWord(
              label: armed ? 'sure?' : 'undo',
              selected: armed,
              color: armed ? chalk.yellow : null,
              onTap: () => _undo(log),
            ),
          ),
        ],
      ),
    );
  }
}
