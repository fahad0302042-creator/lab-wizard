import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/glass_theme.dart';

/// The wallpaper the glass sits on.
///
/// Four desaturated light pools over near-black. Deliberately static: a moving
/// background forces every blurred panel above it to repaint each frame, and on
/// a cheap phone that is the difference between smooth and not. The blur has
/// plenty to pick up without the motion.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0B0F19), Color(0xFF06080E)],
            ),
          ),
        ),
        const _Blob(
          center: Alignment(-0.82, -0.88),
          radius: 1.05,
          color: Color(0x7534508C),
        ),
        const _Blob(
          center: Alignment(0.92, -0.72),
          radius: 0.95,
          color: Color(0x574A3C74),
        ),
        const _Blob(
          center: Alignment(0.86, 0.94),
          radius: 1.1,
          color: Color(0x5C18484A),
        ),
        const _Blob(
          center: Alignment(-0.9, 0.86),
          radius: 0.95,
          color: Color(0x42582C3A),
        ),
        child,
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.center, required this.radius, required this.color});

  final Alignment center;
  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: center,
          radius: radius,
          colors: [color, color.withValues(alpha: 0)],
          stops: const [0, 1],
        ),
      ),
    );
  }
}

/// A frosted panel: blur, a gradient fill, a hairline edge, and a soft drop
/// shadow so it separates from the wallpaper without a hard border.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = GlassRadius.panel,
    this.blur = 24,
    this.gradient,
    this.borderColor,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double blur;
  final Gradient? gradient;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final rounded = BorderRadius.circular(radius);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        gradient: gradient ?? glass.panelGradient,
        borderRadius: rounded,
        border: Border.all(color: borderColor ?? glass.hairline, width: .5),
      ),
      child: Padding(padding: padding, child: child),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: rounded,
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: rounded,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: body,
        ),
      ),
    );
  }
}

/// A capsule button or label. Selected pills go white with dark text, which is
/// how iOS marks "this one is on" without inventing a second accent colour.
class GlassPill extends StatelessWidget {
  const GlassPill({
    required this.label,
    this.selected = false,
    this.onTap,
    this.leading,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        Text(
          label,
          style: GlassType.caption.copyWith(
            color: selected ? const Color(0xFF0B0D14) : glass.text.withValues(alpha: .8),
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );
    final pill = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      child: content,
    );
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: selected
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(GlassRadius.pill),
              ),
              child: pill,
            )
          : GlassPanel(radius: GlassRadius.pill, blur: 18, child: pill),
    );
  }
}

/// A two-or-more way switch with a sliding white thumb, used for the stock
/// panes and for anything else that is "look at this side or that side".
class GlassSegmented extends StatelessWidget {
  const GlassSegmented({
    required this.labels,
    required this.index,
    required this.onChanged,
    super.key,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GlassPanel(
      radius: GlassRadius.row,
      blur: 20,
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: i == index
                        ? Colors.white.withValues(alpha: .26)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassType.caption.copyWith(
                      color: i == index ? glass.text : glass.textSoft,
                      fontWeight:
                          i == index ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Presents [child] as a bottom sheet with a dimmed, slightly blurred scrim.
///
/// The sheet paints its own glass, so the route background has to be
/// transparent — otherwise the wallpaper behind it disappears and the blur has
/// nothing to work with.
Future<T?> showGlassSheet<T>(
  BuildContext context, {
  required Widget child,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C05070C),
    builder: (_) => child,
  );
}

/// The undo bar. Same information as a snack bar, but it is a glass panel and it
/// sits above the floating tab bar rather than under it.
abstract final class GlassToast {
  static void show(
    BuildContext context,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    showVia(
      messenger,
      message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  /// For the case where the calling widget is about to be removed from the tree
  /// (a sheet that pops on confirm) — hand in the messenger before the pop.
  static void showVia(
    ScaffoldMessengerState messenger,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final glass = GlassPalette.standard;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        padding: EdgeInsets.zero,
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 104),
        backgroundColor: Colors.transparent,
        elevation: 0,
        content: GlassPanel(
          radius: GlassRadius.row,
          blur: 26,
          gradient: glass.liftGradient,
          padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GlassType.body.copyWith(color: glass.text),
                ),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(
                  onPressed: () {
                    messenger.hideCurrentSnackBar();
                    onAction();
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: glass.blue,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    actionLabel,
                    style: GlassType.caption.copyWith(
                      color: glass.blue,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
