import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../reports/presentation/order_plan_screen.dart';
import '../session/presentation/session_screen.dart';
import '../shelf/presentation/qr_labels_screen.dart';
import 'glass_settings_screen.dart';

/// The door.
///
/// The five tabs are the shelf; everything you do about the shelf rather than to
/// it lives here — logging a whole session, ordering, printing labels, settings,
/// and leaving. Without it the app had five tabs and no way out of them.
Future<void> showGlassMenu(BuildContext context) {
  HapticFeedback.selectionClick();
  return showGlassSheet<void>(
    context: context,
    child: const GlassMenuSheet(),
  );
}

class GlassMenuSheet extends ConsumerWidget {
  const GlassMenuSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final inventory = ref.watch(inventoryProvider);
    final auth = ref.watch(authProvider);
    final ordering = inventory.needsOrdering.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
      child: GlassPanel(
        radius: 32,
        blur: 34,
        gradient: glass.liftGradient,
        padding: const EdgeInsets.fromLTRB(18, 9, 18, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .34),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              auth.user?.userMetadata?['name']?.toString() ?? 'Lab user',
              style: GlassType.rowTitle.copyWith(
                color: glass.text,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              auth.user?.email ?? '',
              style: GlassType.caption.copyWith(
                color: glass.textDim,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 12),
            _MenuRow(
              icon: Icons.timer_outlined,
              label: 'Log a session',
              detail: 'many items, one save',
              onTap: () => _open(context, (_) => const SessionScreen()),
            ),
            _MenuRow(
              icon: Icons.shopping_cart_outlined,
              label: 'Order plan',
              detail: ordering == 0
                  ? 'nothing to order'
                  : '$ordering to order',
              dim: ordering == 0,
              onTap: () => _open(
                context,
                (_) => OrderPlanScreen(items: inventory.needsOrdering),
              ),
            ),
            _MenuRow(
              icon: Icons.print_outlined,
              label: 'Print QR labels',
              detail: 'A4 sheet',
              onTap: () => _open(context, (_) => const QrLabelScreen()),
            ),
            _MenuRow(
              icon: Icons.settings_outlined,
              label: 'Settings',
              detail: 'alerts, sync, export',
              onTap: () => _open(context, (_) => const GlassSettingsScreen()),
            ),
            const SizedBox(height: 8),
            Container(
              height: .5,
              color: glass.hairline,
              margin: const EdgeInsets.symmetric(horizontal: 2),
            ),
            const SizedBox(height: 8),
            _MenuRow(
              icon: Icons.logout,
              label: 'Sign out',
              tone: glass.red,
              onTap: () async {
                final navigator = Navigator.of(context);
                navigator.pop();
                await ref.read(authProvider.notifier).signOut();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Pops the sheet, then pushes on the navigator captured *before* the pop.
  /// Using `context` after it has gone is the classic way this crashes.
  void _open(BuildContext context, WidgetBuilder builder) {
    final navigator = Navigator.of(context);
    HapticFeedback.selectionClick();
    navigator.pop();
    navigator.push(MaterialPageRoute<void>(builder: builder));
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.detail,
    this.tone,
    this.dim = false,
  });

  final IconData icon;
  final String label;
  final String? detail;
  final VoidCallback onTap;
  final Color? tone;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final color = tone ?? (dim ? glass.textSoft : glass.text);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: glass.hairline, width: .5),
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                style: GlassType.rowTitle.copyWith(color: color, fontSize: 14.5),
              ),
            ),
            if (detail != null)
              Text(
                detail!,
                style: GlassType.caption.copyWith(
                  color: glass.textDim,
                  fontSize: 11,
                ),
              ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 16, color: glass.textDim),
          ],
        ),
      ),
    );
  }
}
