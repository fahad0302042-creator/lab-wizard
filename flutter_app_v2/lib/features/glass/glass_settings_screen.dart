import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/build_info.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../settings/presentation/inventory_csv.dart';
import '../settings/presentation/sync_summary.dart';

/// Settings, on glass.
///
/// Two things were deliberately dropped on the way over: the chalk board-skin
/// picker and the "marker instead of chalk" switch. They were controls for the
/// previous surface, and the glass design has no board to pick — leaving them in
/// would be three controls that visibly do nothing, which is worse than not
/// offering them. The stored values remain in preferences, so nothing that reads
/// them breaks.
class GlassSettingsScreen extends ConsumerWidget {
  const GlassSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final preferences = ref.watch(preferencesProvider);
    final auth = ref.watch(authProvider);
    final inventory = ref.watch(inventoryProvider);
    final notifier = ref.read(preferencesProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Outside the list on purpose: scrolling to the export at the
                // bottom must not carry the only way out of the screen off the
                // top with it.
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  child: Row(
                    children: [
                      _RoundIcon(
                        icon: Icons.arrow_back,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Settings',
                        style: GlassType.pageTitle.copyWith(
                          color: glass.text,
                          fontSize: 24,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 40),
                    children: [
                _Section(
                  label: 'ACCOUNT',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            auth.user?.userMetadata?['name']?.toString() ??
                                'Lab user',
                            style: GlassType.rowTitle.copyWith(
                              color: glass.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            auth.user?.email ?? '',
                            style: GlassType.caption.copyWith(
                              color: glass.textSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _Section(
                  label: 'APPEARANCE',
                  children: [
                    _ToggleRow(
                      title: 'Reduce motion',
                      subtitle: 'Instant transitions, no sloshing',
                      value: preferences.reduceMotion,
                      onChanged: notifier.setReduceMotion,
                      divider: true,
                    ),
                    _ToggleRow(
                      title: 'Compact rows',
                      subtitle: 'Fit about twice as many items per screen',
                      value: preferences.compactRows,
                      onChanged: notifier.setCompactRows,
                      divider: true,
                    ),
                    _ToggleRow(
                      title: 'Action sounds',
                      subtitle:
                          'A soft click when something is logged, saved, undone '
                          'or refused. Silent while the phone is on silent.',
                      value: preferences.soundEffects,
                      onChanged: notifier.setSoundEffects,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _Section(
                  label: 'ALERTS',
                  children: [
                    _ToggleRow(
                      title: 'Low-stock alerts',
                      subtitle:
                          'A notification the moment a shelf drops to its order '
                          'level',
                      value: preferences.lowStockAlerts,
                      divider: true,
                      onChanged: (value) async {
                        final ok = await notifier.setLowStockAlerts(value);
                        if (!context.mounted) return;
                        if (value && !ok) {
                          GlassToast.show(
                            context,
                            'Notifications are blocked for this app. Allow '
                            'them in Android settings, then try again.',
                          );
                        }
                      },
                    ),
                    _ToggleRow(
                      title: 'Daily check',
                      subtitle: preferences.dailyCheck
                          ? 'One quiet reminder at '
                                '${_hour(preferences.dailyCheckHour)} to check '
                                'the shelf. Android may deliver it a little '
                                'later.'
                          : 'Off. When enabled, a daily reminder opens the '
                                'shelf check.',
                      value: preferences.dailyCheck,
                      onChanged: (value) async {
                        final ok = await notifier.setDailyCheck(value);
                        if (!context.mounted) return;
                        if (value && !ok) {
                          GlassToast.show(
                            context,
                            'Android blocked the reminder. Allow notifications '
                            'for this app, then try again.',
                          );
                        }
                      },
                      divider: preferences.dailyCheck,
                    ),
                    if (preferences.dailyCheck)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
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
                          final saved = await notifier.setDailyCheckHour(
                            picked.hour,
                          );
                          if (!context.mounted) return;
                          if (!saved) {
                            GlassToast.show(
                              context,
                              'Could not change the reminder time.',
                            );
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Reminder time',
                                  style: GlassType.rowTitle.copyWith(
                                    color: glass.text,
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                              Text(
                                _hour(preferences.dailyCheckHour),
                                style: GlassType.numeral.copyWith(
                                  color: glass.blue,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.chevron_right,
                                size: 16,
                                color: glass.textDim,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                _Section(
                  label: 'SYNC',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                      child: Text(
                        syncSummary(
                          inventory.pendingCount,
                          inventory.stuckCount,
                        ),
                        style: GlassType.body.copyWith(
                          color: glass.textSoft,
                          fontSize: 12.5,
                          height: 1.55,
                        ),
                      ),
                    ),
                    if (inventory.stuckCount > 0)
                      _ActionRow(
                        icon: Icons.replay,
                        label: 'Retry refused changes',
                        tone: glass.orange,
                        onTap: inventory.refreshing
                            ? null
                            : ref.read(inventoryProvider.notifier).retryStuck,
                        divider: true,
                      ),
                    _ActionRow(
                      icon: Icons.sync,
                      label: inventory.refreshing ? 'Syncing…' : 'Sync now',
                      onTap: inventory.refreshing
                          ? null
                          : ref.read(inventoryProvider.notifier).refresh,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _Section(
                  label: 'EXPORT',
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                      child: Text(
                        '${inventory.chemicals.length} reagents · '
                        '${inventory.apparatus.length} apparatus · '
                        '${inventory.logs.length} log entries',
                        style: GlassType.body.copyWith(
                          color: glass.textSoft,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    _ActionRow(
                      icon: Icons.share_outlined,
                      label: 'Share inventory CSV',
                      onTap: () => _exportCsv(context, inventory),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _ActionRow(
                  icon: Icons.logout,
                  label: 'Sign out',
                  tone: glass.red,
                  panel: true,
                  onTap: () async {
                    final navigator = Navigator.of(context);
                    await ref.read(authProvider.notifier).signOut();
                    if (navigator.canPop()) navigator.pop();
                  },
                ),
                const SizedBox(height: 24),
                Center(
                  child: Column(
                    children: [
                      Text(
                        'Lab Wizard 2 · the store room',
                        style: GlassType.caption.copyWith(
                          color: glass.textSoft,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        buildStamp,
                        style: GlassType.mono.copyWith(
                          color: glass.textDim,
                          fontSize: 9,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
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

  static String _hour(int hour) => '${hour.toString().padLeft(2, '0')}:00';

  Future<void> _exportCsv(BuildContext context, InventoryState state) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final csv = csvText(inventoryCsvRows(state));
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
      if (messenger == null) return;
      GlassToast.showVia(messenger, friendlyError(error));
    }
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.label, required this.children});

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 7),
          child: Text(
            label,
            style: GlassType.section.copyWith(color: glass.textSoft),
          ),
        ),
        GlassPanel(
          radius: GlassRadius.tile,
          blur: 22,
          padding: EdgeInsets.zero,
          child: Column(children: children),
        ),
      ],
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.divider = false,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          border: divider
              ? Border(bottom: BorderSide(color: glass.hairline, width: .5))
              : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GlassType.rowTitle.copyWith(
                      color: glass.text,
                      fontSize: 14.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GlassType.caption.copyWith(
                      color: glass.textDim,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            _Toggle(value: value),
          ],
        ),
      ),
    );
  }
}

/// Hand-built rather than `Switch`, because the platform switch's own colours
/// and deprecations would drag the glass surface back towards Material.
class _Toggle extends StatelessWidget {
  const _Toggle({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(3),
      alignment: value ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: value ? glass.green : Colors.white.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: glass.hairline, width: .5),
      ),
      child: Container(
        width: 20,
        height: 20,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    this.onTap,
    this.tone,
    this.divider = false,
    this.panel = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? tone;
  final bool divider;
  final bool panel;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final color = onTap == null
        ? glass.textDim
        : (tone ?? glass.text);
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        decoration: BoxDecoration(
          border: divider
              ? Border(bottom: BorderSide(color: glass.hairline, width: .5))
              : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                style: GlassType.rowTitle.copyWith(
                  color: color,
                  fontSize: 14,
                ),
              ),
            ),
            Icon(Icons.chevron_right, size: 16, color: glass.textDim),
          ],
        ),
      ),
    );

    if (!panel) return row;
    return GlassPanel(
      radius: GlassRadius.tile,
      blur: 22,
      padding: EdgeInsets.zero,
      child: row,
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .12),
          shape: BoxShape.circle,
          border: Border.all(color: glass.hairline, width: .5),
        ),
        child: Icon(icon, size: 17, color: glass.textSoft),
      ),
    );
  }
}
