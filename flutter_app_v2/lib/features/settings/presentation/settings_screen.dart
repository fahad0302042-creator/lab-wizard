import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/providers.dart';
import '../../../core/build_info.dart';
import '../../../core/error_text.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/chalk_theme.dart';
import '../../../core/widgets/chalk/chalk_frame.dart';
import '../../inventory/domain/models.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lab = context.lab;
    final preferences = ref.watch(preferencesProvider);
    final auth = ref.watch(authProvider);
    final inventory = ref.watch(inventoryProvider);

    return Scaffold(
      // Transparent: the app-wide aurora backdrop is painted behind every
      // route, so the glow keeps moving while Settings is open.
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text('ACCOUNT', style: context.label),
          const SizedBox(height: 6),
          Text(
            auth.user?.userMetadata?['name']?.toString() ?? 'Lab user',
            style: context.itemName.copyWith(fontSize: 18),
          ),
          Text(auth.user?.email ?? '', style: context.formula),
          const SizedBox(height: 22),
          Text('APPEARANCE', style: context.label),
          // Aurora is a night-only design: the page, glass and accents are
          // tuned for a dark room. The palette never flashes light, whatever
          // the system theme says.
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.dark_mode_outlined, size: 20),
            title: Text('Aurora dark'),
            subtitle: Text('The Aurora Bento design ships dark-only'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reduce motion'),
            subtitle: const Text('Instant transitions, no sloshing'),
            value: preferences.reduceMotion,
            onChanged: ref.read(preferencesProvider.notifier).setReduceMotion,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Low-stock alerts'),
            subtitle: const Text(
              'A notification the moment a shelf drops to its order level',
            ),
            value: preferences.lowStockAlerts,
            onChanged: (value) async {
              final ok = await ref
                  .read(preferencesProvider.notifier)
                  .setLowStockAlerts(value);
              if (!context.mounted) return;
              if (value && !ok) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Notifications are blocked for this app. Allow them in '
                      'Android settings, then try again.',
                    ),
                  ),
                );
              }
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Daily check'),
            subtitle: Text(
              preferences.dailyCheck
                  ? 'One quiet reminder at ${preferences.dailyCheckHour}:00 '
                        'to check the shelf. Android may deliver it a little later.'
                  : 'Off. When enabled, a daily reminder opens the shelf check.',
            ),
            value: preferences.dailyCheck,
            onChanged: (value) async {
              final ok = await ref
                  .read(preferencesProvider.notifier)
                  .setDailyCheck(value);
              if (!context.mounted) return;
              if (value && !ok) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Android blocked the reminder. Allow notifications for '
                      'this app, then try again.',
                    ),
                  ),
                );
              }
            },
          ),
          if (preferences.dailyCheck)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reminder time'),
              trailing: Text(
                '${preferences.dailyCheckHour.toString().padLeft(2, '0')}:00',
                style: context.figure.copyWith(fontSize: LabType.small + 1),
              ),
              onTap: () async {
                final picked = await showTimePicker(
                  context: context,
                  helpText: 'Choose an hour (minutes are ignored)',
                  initialTime: TimeOfDay(
                    hour: preferences.dailyCheckHour,
                    minute: 0,
                  ),
                );
                if (picked == null) return;
                final saved = await ref
                    .read(preferencesProvider.notifier)
                    .setDailyCheckHour(picked.hour);
                if (!context.mounted) return;
                if (!saved) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Could not change the reminder time.'),
                  ));
                }
              },
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Action sounds'),
            subtitle: const Text(
              'A soft click when something is logged, saved, undone or '
              'refused. Silent while the phone is on silent.',
            ),
            value: preferences.soundEffects,
            onChanged: (value) =>
                ref.read(preferencesProvider.notifier).setSoundEffects(value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Compact rows'),
            subtitle: const Text('Fit about twice as many items per screen'),
            value: preferences.compactRows,
            onChanged: ref.read(preferencesProvider.notifier).setCompactRows,
          ),
          const SizedBox(height: 22),
          Text('THE BOARD', style: context.label),
          const SizedBox(height: 4),
          Text(
            'Chalk is a surface, not a colour scheme. Pick the board you would '
            'rather stand in front of for ten minutes — the whole app changes '
            'the moment you tap.',
            style: TextStyle(fontSize: 13, height: 1.5, color: lab.soft),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final skin in ChalkBoard.values)
                Expanded(
                  child: Column(
                    // Must be min: this Row sits in a ListView, so the Column is
                    // handed an unbounded height and `MainAxisSize.max` — the
                    // default — throws trying to fill it. Same trap the
                    // strike-through hit before it was given a band.
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The square is the whole control. No word tells you that
                      // night is measurably darker than green — the three boards
                      // differ by more than 4:1 in luminance — so a list of names
                      // would be a guess, and a guess about contrast is one you
                      // find out about an hour into using the app.
                      //
                      // Painted with the skin it previews rather than the one
                      // currently active, and it carries a real chalk word so the
                      // stroke, not just the background, is on trial.
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => ref
                            .read(preferencesProvider.notifier)
                            .setBoardSkin(skin),
                        child: SizedBox(
                          height: 44,
                          width: double.infinity,
                          child: ColoredBox(
                            color: ChalkPalette.of(skin).board,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 10, top: 8),
                              child: Text(
                                'mg 6',
                                style: TextStyle(
                                  fontFamily: ChalkFont.hand,
                                  fontSize: 17,
                                  color: ChalkPalette.of(skin).chalkDim,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      ChalkWord(
                        label: skin.name,
                        selected: preferences.boardSkin == skin,
                        onTap: () => ref
                            .read(preferencesProvider.notifier)
                            .setBoardSkin(skin),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Marker instead of chalk'),
            subtitle: const Text(
              'One clean pass, no dust, heavier minimum text size. For a '
              'projector, a screen-share, or anyone who finds the wobble hard '
              'to read.',
            ),
            value: preferences.markerMode,
            onChanged: ref.read(preferencesProvider.notifier).setMarkerMode,
          ),
          const SizedBox(height: 22),
          Text('QUICK LOG', style: context.label),
          const SizedBox(height: 6),
          Text(
            'This is the only place the Quick log bench is set up: which '
            'pieces of apparatus sit on the bench (up to 6) and how many '
            'pieces one Broke or Back in swipe records. On the Quick log tab '
            'itself, hold a card to browse the bench as a globe.',
            style: TextStyle(fontSize: 13, height: 1.5, color: lab.soft),
          ),
          const SizedBox(height: 6),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Pieces per swipe'),
            subtitle: const Text(
              'How many pieces one Broke or Back in swipe logs.',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Fewer pieces per swipe',
                  onPressed: preferences.quickLogPieces <= 1
                      ? null
                      : () => ref
                            .read(preferencesProvider.notifier)
                            .setQuickLogPieces(preferences.quickLogPieces - 1),
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                ),
                Text(
                  '${preferences.quickLogPieces}',
                  style: context.figure.copyWith(fontSize: LabType.small + 1),
                ),
                IconButton(
                  tooltip: 'More pieces per swipe',
                  onPressed: preferences.quickLogPieces >= 9
                      ? null
                      : () => ref
                            .read(preferencesProvider.notifier)
                            .setQuickLogPieces(preferences.quickLogPieces + 1),
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          _QuickLogCards(ref: ref),
          const SizedBox(height: 22),
          Text('SYNC', style: context.label),
          const SizedBox(height: 8),
          Text(
            _syncSummary(
              inventory.pendingCount,
              inventory.stuckCount,
            ),
            style: TextStyle(fontSize: 13, height: 1.5, color: lab.soft),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: inventory.refreshing
                ? null
                : ref.read(inventoryProvider.notifier).refresh,
            icon: inventory.refreshing
                ? const SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync, size: 17),
            label: const Text('Sync now'),
          ),
          const SizedBox(height: 22),
          Text('EXPORT', style: context.label),
          const SizedBox(height: 8),
          Text(
            '${inventory.chemicals.length} reagents · '
            '${inventory.apparatus.length} apparatus · '
            '${inventory.logs.length} log entries',
            style: TextStyle(fontSize: 13, color: lab.soft),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _exportCsv(context, inventory),
            icon: const Icon(Icons.share_outlined, size: 17),
            label: const Text('Share inventory CSV'),
          ),
          const SizedBox(height: 26),
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(authProvider.notifier).signOut();
              if (context.mounted) Navigator.of(context).pop();
            },
            icon: Icon(Icons.logout, size: 17, color: lab.berry),
            label: Text('Sign out', style: TextStyle(color: lab.berry)),
          ),
          const SizedBox(height: 20),
          Center(
            child: Column(
              children: [
                Text(
                  'Lab Wizard 2 · the store room',
                  style: context.aside.copyWith(fontSize: 14),
                ),
                const SizedBox(height: 2),
                Text(
                  buildStamp,
                  style: context.label.copyWith(
                    fontSize: LabType.micro,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context, InventoryState state) async {
    try {
      final rows = <List<String>>[
        [
          'type',
          'name',
          'formula/category',
          'quantity',
          'unit',
          'order level',
          'notes',
        ],
        ...state.chemicals.map(
          (item) => [
            'chemical',
            item.name,
            item.formula,
            formatQuantity(item.quantity),
            item.unit,
            formatQuantity(item.lowStockThreshold),
            item.notes,
          ],
        ),
        ...state.apparatus.map(
          (item) => [
            'apparatus',
            item.name,
            item.category,
            formatQuantity(item.quantity),
            'pcs',
            formatQuantity(item.lowStockThreshold),
            item.notes,
          ],
        ),
        const <String>[],
        const ['date', 'item', 'action', 'amount', 'note'],
        ...state.logs.map(
          (log) => [
            DateFormat('yyyy-MM-dd').format(log.loggedAt.toLocal()),
            _nameOf(state, log.itemId),
            log.action.name,
            formatQuantity(log.amount),
            log.note,
          ],
        ),
      ];
      final csv = rows.map((row) => row.map(_cell).join(',')).join('\n');
      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/lab-wizard-inventory.csv');
      await file.writeAsString(csv, flush: true);
      await SharePlus.instance.share(
        ShareParams(
          title: 'Lab Wizard inventory',
          files: [XFile(file.path, mimeType: 'text/csv')],
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  /// A CSV is read by people, so history rows name the item rather than
  /// quoting a database id.
  String _nameOf(InventoryState state, String itemId) {
    for (final item in state.chemicals) {
      if (item.id == itemId) return item.name;
    }
    for (final item in state.apparatus) {
      if (item.id == itemId) return item.name;
    }
    return 'Removed item';
  }

  /// Formula would be evaluated by a spreadsheet, so a leading operator is
  /// escaped rather than trusted.
  String _cell(String value) {
    final safe = RegExp(r'^[=+\-@]').hasMatch(value) ? "'$value" : value;
    return '"${safe.replaceAll('"', '""')}"';
  }
}

/// Settings half of the Quick log bench: the same list the hold-a-card sheet
/// edits on the Quick log screen. Apparatus only — chemicals use the shelf
/// and the Dial, never a Quick log card.
class _QuickLogCards extends StatelessWidget {
  const _QuickLogCards({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final inventory = ref.watch(inventoryProvider);
    final preferences = ref.watch(preferencesProvider);
    final all = inventory.apparatus;
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Add apparatus to the shelf and it will appear here as cards you '
          'can put on the bench.',
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: context.lab.soft,
          ),
        ),
      );
    }

    final chosen = preferences.quickLogIds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          chosen.isEmpty
              ? 'No cards picked yet — Quick log shows the first 6 by itself.'
              : '${chosen.length} of 6 cards on the bench.',
          style: context.label,
        ),
        const SizedBox(height: 6),
        for (final item in all)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.trailing,
            title: Text(item.name, style: context.itemName),
            subtitle: Text(
              '${formatQuantity(item.quantity)} pcs'
              '${item.category.isEmpty ? '' : ' · ${item.category}'}',
              style: context.formula,
            ),
            value: chosen.contains(item.id),
            onChanged: (checked) {
              final next = [...chosen];
              if (checked == true) {
                if (next.length >= 6) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'The bench holds 6 cards — take one off first',
                      ),
                    ),
                  );
                  return;
                }
                next.add(item.id);
              } else {
                next.remove(item.id);
              }
              ref.read(preferencesProvider.notifier).setQuickLogIds(next);
            },
          ),
      ],
    );
  }
}

/// One line about the outbox, worded so that a refused change is never
/// described as an upload in progress.
///
/// Extracted because a nested ternary inside a widget list is unreadable, and
/// because these three cases need to stay mutually exclusive: an operation past
/// its retry budget is in `stuck`, not in `pending`, so a screen that only
/// checked `pending` would say "everything is uploaded" while holding work that
/// exists nowhere else.
String _syncSummary(int pending, int stuck) {
  if (stuck > 0) {
    final plural = stuck == 1 ? 'change has' : 'changes have';
    return '$stuck $plural been refused by the server and not saved. '
        'Check the quantity on this shelf, then log it again \u2014 the '
        'original is kept queued so nothing is lost.';
  }
  if (pending > 0) {
    final plural = pending == 1 ? 'change is' : 'changes are';
    return '$pending $plural still waiting to upload. A private copy of your '
        'shelf is kept on this phone so it still opens without a connection.';
  }
  return 'Everything is uploaded. A private copy of your shelf is kept on '
      'this phone so it still opens without a connection.';
}
