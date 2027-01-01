import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/providers.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/sound/sound_service.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../reports/presentation/order_plan_screen.dart';
import 'glass_journal_screen.dart';
import 'glass_menu_sheet.dart';
import 'glass_report_screen.dart';
import 'glass_scan_screen.dart';
import 'glass_stock_screen.dart';
import 'glass_today_screen.dart';

/// The shell: a wallpaper, a quiet top bar, five tabs and a floating glass bar.
///
/// All five tabs are glass now. The routes reached from them (settings, the
/// order plan, QR labels, sessions) still render the old screens, which read
/// `context.lab` and therefore arrive in the glass colour ramp until they are
/// converted.
class GlassShell extends ConsumerStatefulWidget {
  const GlassShell({required this.user, super.key});

  final User user;

  @override
  ConsumerState<GlassShell> createState() => _GlassShellState();
}

class _GlassShellState extends ConsumerState<GlassShell>
    with WidgetsBindingObserver {
  int _index = 0;

  /// Tapping a low-stock notification used to open the order plan from the old
  /// shell. The glass shell never subscribed, so since the port the alert opened
  /// the app and nothing else — one tap from the alert to the order was the
  /// whole point of it.
  void _onNotificationTap(String payload) {
    if (!mounted || payload != 'order') return;
    final items = ref.read(inventoryProvider).needsOrdering;
    if (items.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => OrderPlanScreen(items: items)),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final notifications = ref.read(notificationServiceProvider);
    notifications.onTap(_onNotificationTap);
    Future.microtask(() async {
      await ref.read(inventoryProvider.notifier).bootstrap(widget.user.id);
      await notifications.init();
      await ref.read(soundServiceProvider).init();
      if (mounted) {
        await ref.read(preferencesProvider.notifier).refreshDailyReminder();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(preferencesProvider.notifier).refreshDailyReminder();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ref.read(notificationServiceProvider).removeTapListener(_onNotificationTap);
    super.dispose();
  }

  void _open(int index) {
    if (_index == index) return;
    HapticFeedback.selectionClick();
    ref.read(soundServiceProvider).play(LabSound.tick);
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const GlassTodayScreen(),
      const GlassStockScreen(),
      GlassScanScreen(active: _index == 2),
      const GlassJournalScreen(),
      const GlassReportScreen(),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Stack(
              children: [
                Column(
                  children: [
                    const _TopBar(),
                    Expanded(
                      child: IndexedStack(
                        index: _index,
                        sizing: StackFit.expand,
                        children: pages,
                      ),
                    ),
                  ],
                ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 10,
                  child: _TabBar(index: _index, onChanged: _open),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final state = ref.watch(inventoryProvider);
    final (String label, Color tone) = state.stuckCount > 0
        ? ('${state.stuckCount} refused', glass.red)
        : state.pendingCount > 0
        ? ('${state.pendingCount} queued', glass.orange)
        : ('synced', glass.green);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: GlassPanel(
        radius: GlassRadius.row,
        blur: 22,
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        child: Row(
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: glass.blue,
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            const SizedBox(width: 9),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Lab Wizard',
                  style: GlassType.rowTitle.copyWith(
                    color: glass.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'bench 3 · chemical store',
                  style: GlassType.mono.copyWith(
                    color: glass.textDim,
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const Spacer(),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (state.stuckCount > 0) {
                  ref.read(inventoryProvider.notifier).retryStuck();
                } else {
                  ref.read(inventoryProvider.notifier).refresh();
                }
                HapticFeedback.selectionClick();
              },
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: tone,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: tone.withValues(alpha: .6),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: GlassType.mono.copyWith(
                      color: glass.textSoft,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showGlassMenu(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Icon(
                  Icons.more_horiz,
                  size: 19,
                  color: glass.textSoft,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const List<(IconData, String)> _tabs = [
    (Icons.today_outlined, 'Today'),
    (Icons.inventory_2_outlined, 'Stock'),
    (Icons.qr_code_scanner, 'Scan'),
    (Icons.receipt_long_outlined, 'Journal'),
    (Icons.insights_outlined, 'Report'),
  ];

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GlassPanel(
      radius: 30,
      blur: 30,
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x6B1E2230), Color(0x6B161A26)],
      ),
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _tabs[i].$1,
                      size: 21,
                      color: i == index ? glass.blue : glass.textSoft,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _tabs[i].$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassType.caption.copyWith(
                        fontSize: 10,
                        color: i == index ? glass.text : glass.textDim,
                        fontWeight:
                            i == index ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
