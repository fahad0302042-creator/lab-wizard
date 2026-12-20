import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/aurora_motion.dart';
import '../core/motion.dart';
import '../core/notifications/notification_service.dart';
import '../core/sound/sound_service.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/aurora.dart';
import '../features/auth/presentation/auth_screen.dart';
import '../features/dashboard/presentation/aurora_home_screen.dart';
import '../features/inventory/domain/models.dart';
import '../features/quicklog/presentation/aurora_quick_log_screen.dart';
import '../features/reports/presentation/order_plan_screen.dart';
import '../features/reports/presentation/reports_screen.dart';
import '../features/scanner/presentation/scanner_screen.dart';
import '../features/shelf/presentation/aurora_shelf_screen.dart';
import 'home_tabs.dart';
import 'providers.dart';

class LabWizardApp extends ConsumerWidget {
  const LabWizardApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(preferencesProvider);
    return MaterialApp(
      title: 'Lab Wizard',
      debugShowCheckedModeBanner: false,
      // Aurora is night-only; both theme slots are the same dark theme so
      // the OS light/dark switch can never flash a pale page.
      theme: LabTheme.dark(),
      darkTheme: LabTheme.dark(),
      themeMode: ThemeMode.dark,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || preferences.reduceMotion,
            textScaler: media.textScaler.clamp(maxScaleFactor: 1.6),
          ),
          // One backdrop behind the whole navigator: the tabs and every
          // pushed screen (Settings, Copilot, the Dial, Reports) share the
          // same moving glow, because each Scaffold is transparent.
          child: AuroraBackdrop(child: child!),
        );
      },
      home: const _Gate(),
    );
  }
}

class _Gate extends ConsumerWidget {
  const _Gate();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    if (auth.phase == AuthPhase.setupRequired) return const _BackendMissing();
    if (auth.phase == AuthPhase.signedIn && auth.user != null) {
      return HomeShell(user: auth.user!);
    }
    return const AuthScreen();
  }
}

/// The six-tab Aurora shell: a drifting glow behind everything, the active
/// panel full-bleed, and the floating glass nav pill docked near the bottom.
///
/// The tabs are Home, Chemicals, Apparatus, Quick log, Scanner and Reports.
/// Order plan, Copilot ("Say what you used"), QR labels, sessions and settings
/// remain reachable from the stock overflow menu, the Home tiles and the Home
/// avatar.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({required this.user, super.key});

  final User user;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  HomeTab _tab = HomeTab.home;

  /// Tapping a low-stock notification opens the order plan with everything
  /// that is at or below its order level — one tap from the alert to the
  /// order, instead of landing on Home and hunting for the items.
  void _onNotificationTap(String payload) {
    if (!mounted || payload != 'order') return;
    final items = ref.read(inventoryProvider).needsOrdering;
    if (items.isEmpty) {
      setState(() => _tab = HomeTab.home);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderPlanScreen(items: items),
      ),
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

  void _open(HomeTab tab) {
    if (_tab == tab) return;
    HapticFeedback.selectionClick();
    ref.read(soundServiceProvider).play(LabSound.tick);
    setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      AuroraHomeScreen(onOpenTab: _open),
      const AuroraStockScreen(kind: ItemKind.chemical),
      const AuroraStockScreen(kind: ItemKind.apparatus),
      AuroraQuickLogScreen(onOpenTab: _open),
      ScannerScreen(active: _tab == HomeTab.scanner),
      const ReportsScreen(),
    ];
    final index = _tab.index;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Stack(
              children: [
                LabTabArrival(
                  index: index,
                  child: IndexedStack(
                    index: index,
                    sizing: StackFit.expand,
                    children: List.generate(
                      pages.length,
                      (page) => TickerMode(
                        enabled: page == index,
                        child: pages[page],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 20,
                  child: AuroraNavPill(
                    current: _tab,
                    onSelected: _open,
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

/// The floating spring-pill navigation: a glass capsule with a violet→cyan
/// indicator that slides between the tabs with the overshoot curve.
///
/// All six destinations are back as equal segments: the original five (Home,
/// Chems, Gear, Scan, Reports) plus the Aurora card-stack as **Log**. Short
/// uppercase words at 9.5 sp are the only labels that fit six across a phone
/// without truncating; the icons carry the recognition.
class AuroraNavPill extends StatelessWidget {
  const AuroraNavPill({
    required this.current,
    required this.onSelected,
    super.key,
  });

  final HomeTab current;
  final ValueChanged<HomeTab> onSelected;

  static const _labels = {
    HomeTab.home: ('HOME', Icons.home_rounded),
    HomeTab.chemicals: ('CHEMS', Icons.science_outlined),
    HomeTab.apparatus: ('GEAR', Icons.back_hand_rounded),
    HomeTab.quickLog: ('LOG', Icons.bolt_rounded),
    HomeTab.scanner: ('SCAN', Icons.qr_code_scanner_rounded),
    HomeTab.reports: ('REPORTS', Icons.insights_rounded),
  };

  /// Spoken labels for TalkBack/VoiceOver: the visible tabs are abbreviated to
  /// fit a 360 dp rail, but a screen reader should hear the full word.
  static const _spoken = {
    HomeTab.home: 'Home',
    HomeTab.chemicals: 'Chemicals',
    HomeTab.apparatus: 'Apparatus',
    HomeTab.quickLog: 'Quick log',
    HomeTab.scanner: 'Scan',
    HomeTab.reports: 'Reports',
  };

  @override
  Widget build(BuildContext context) {
    final entries = HomeTab.values;
    final index = entries.indexOf(current);
    return SafeArea(
      top: false,
      child: SizedBox(
        height: 64,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final segment = (width - 12) / entries.length;
            return DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                color: const Color(0x8C141232),
                border: Border.all(color: Colors.white.withValues(alpha: .17)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .35),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: LabMotion.of(context, Aurora.navDuration),
                    curve: Aurora.navPill,
                    left: 6 + segment * index,
                    top: 6,
                    bottom: 6,
                    width: segment,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xF27C3AED), Color(0xD906B6D4)],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF7C3AED)
                                .withValues(alpha: .55),
                            blurRadius: 24,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final tab in entries)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: tab == current,
                            label: _spoken[tab]!,
                            // Replace the children's semantics: otherwise the
                            // reader announces "Apparatus, GEAR" (icon label +
                            // abbreviated caption). The tap action lives here
                            // so the tab stays activatable by a screen reader.
                            excludeSemantics: true,
                            onTap: () => onSelected(tab),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onSelected(tab),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _labels[tab]!.$2,
                                    size: 20,
                                    color: tab == current
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: .72),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _labels[tab]!.$1,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 10,
                                        letterSpacing: .4,
                                        fontWeight: FontWeight.w600,
                                        color: tab == current
                                            ? Colors.white
                                            : Colors.white.withValues(
                                                alpha: .72,
                                              ),
                                      ),
                                    ),
                                  ),
                                ],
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
    );
  }
}

class _BackendMissing extends StatelessWidget {
  const _BackendMissing();

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Not connected',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.6,
                  color: lab.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'This build has no backend settings. Install the APK from the '
                'GitHub release, or run with config/local.json.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.5, color: lab.soft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
