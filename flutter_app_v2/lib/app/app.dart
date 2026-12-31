import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/motion.dart';
import '../core/notifications/notification_service.dart';
import '../core/sound/sound_service.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/chalk_theme.dart';
import '../core/widgets/chalk/chalk_frame.dart';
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
      // Chalkboard is night-only: a board has no light mode, and both slots are
      // the same theme so the OS switch can never flash a pale page. The skin and
      // marker mode come from preferences, and changing either rebuilds the whole
      // tree from the root — a board is not something you tint after the fact.
      //
      // `ChalkTheme.dark()` installs `LabPalette` alongside `ChalkPalette`, so the
      // ~106 screens still reading `context.lab` keep working while they are
      // converted one at a time. That bridge is the only reason this switch is a
      // commit rather than a rewrite.
      theme: ChalkTheme.dark(
        skin: preferences.boardSkin,
        markerMode: preferences.markerMode,
      ),
      darkTheme: ChalkTheme.dark(
        skin: preferences.boardSkin,
        markerMode: preferences.markerMode,
      ),
      themeMode: ThemeMode.dark,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || preferences.reduceMotion,
            textScaler: media.textScaler.clamp(maxScaleFactor: 1.6),
          ),
          // One board behind the whole navigator. Every pushed screen (Settings,
          // Copilot, the Dial, Reports) is a transparent Scaffold, so they share
          // the same surface, the same dust and the same scuffs — which is what
          // makes the app read as one room rather than six views.
          child: ChalkBackdrop(child: child!),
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

  /// The words written along the bottom of the board, in [HomeTab] order.
  ///
  /// Lowercase, because Caveat is a joined script face and its capitals are
  /// formal variants of the same letters — a board does not have ALL CAPS, and
  /// the previous rail needed them because it was abbreviating to fit.
  ///
  /// `today` rather than `home`: the first tab is the shelf's own state, not a
  /// landing page, and the word that makes people tap it is the one that says
  /// what is on it.
  static const _navWords = <String>[
    'today',
    'chemicals',
    'apparatus',
    'log',
    'scan',
    'reports',
  ];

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
                  left: 10,
                  right: 10,
                  bottom: 8,
                  child: ChalkNav(
                    labels: _navWords,
                    index: index,
                    onChanged: (value) => _open(HomeTab.values[value]),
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
