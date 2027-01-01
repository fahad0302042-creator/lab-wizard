import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/glass_theme.dart';
import '../core/widgets/glass/glass.dart';
import '../features/auth/presentation/glass_auth_screen.dart';
import '../features/glass/glass_shell.dart';
import 'providers.dart';

class LabWizardApp extends ConsumerWidget {
  const LabWizardApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(preferencesProvider);
    return MaterialApp(
      title: 'Lab Wizard',
      debugShowCheckedModeBanner: false,
      // Glass is night-only too, for a different reason: the whole point is that
      // panels are translucent over a wallpaper, and a pale wallpaper makes the
      // white hairlines disappear. Both slots are the same theme so an OS switch
      // cannot flash a pale page under a frosted panel.
      //
      // `GlassTheme.dark()` installs `LabPalette` alongside `GlassPalette`. Every
      // screen still reading `context.lab` therefore arrives in the glass colour
      // ramp without being edited — that bridge is why this is a migration and
      // not a rewrite, and it comes out screen by screen as they are converted.
      theme: GlassTheme.dark(),
      darkTheme: GlassTheme.dark(),
      themeMode: ThemeMode.dark,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || preferences.reduceMotion,
            textScaler: media.textScaler.clamp(maxScaleFactor: 1.6),
          ),
          // One wallpaper behind the whole navigator. Every pushed screen is a
          // transparent Scaffold, so a sheet or a dialog blurs the same light
          // pools that the tab behind it is sitting on. Two different backdrops
          // would make the blur mean nothing.
          child: GlassBackdrop(child: child!),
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
      return GlassShell(user: auth.user!);
    }
    return const GlassAuthScreen();
  }
}

class _BackendMissing extends StatelessWidget {
  const _BackendMissing();

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: GlassPanel(
                radius: GlassRadius.panel,
                blur: 30,
                gradient: glass.liftGradient,
                padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cloud_off_outlined,
                      size: 27,
                      color: glass.orange,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Not connected',
                      style: GlassType.sheetTitle.copyWith(
                        color: glass.text,
                        fontSize: 21,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'This build has no backend settings. Install the APK from '
                      'the GitHub release, or run with config/local.json.',
                      textAlign: TextAlign.center,
                      style: GlassType.body.copyWith(
                        color: glass.textSoft,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
