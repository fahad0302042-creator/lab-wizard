import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/aurora_theme.dart';
import '../theme/app_theme.dart';

/// The one bottom-sheet look for the whole app: a dark indigo glass panel
/// (`#211F52 → #15133A`) with a 34 px rounded top, a hairline top highlight and
/// a drag handle — the same surface the Dial and Add sheets use.
///
/// Anything that opens a picker, a menu or a form from a sheet should go
/// through [showAuroraSheet] and put an [AuroraSheet] at the top of its
/// builder, so every pop-up in the app reads as the same Aurora surface the
/// Settings tab uses rather than a flat default Material sheet.
Future<T?> showAuroraSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool enableDrag = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    enableDrag: enableDrag,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C06070F),
    builder: builder,
  );
}

/// The shared Aurora sheet surface: the dark indigo glass panel with a rounded
/// top and a hairline highlight. Sheets that draw their own layout (the Dial,
/// the older action/log/edit forms) wrap their body in a [Container] with this
/// decoration instead of [AuroraSheet], so every pop-up in the app matches.
const auroraSheetDecoration = BoxDecoration(
  borderRadius: BorderRadius.vertical(top: Radius.circular(34)),
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF211F52), Color(0xFF15133A)],
  ),
  border: Border(top: BorderSide(color: Color(0x2EFFFFFF))),
  boxShadow: [
    BoxShadow(color: Color(0x66000000), blurRadius: 30, offset: Offset(0, -8)),
  ],
);

/// The glass panel behind a sheet's contents. [title] and [eyebrow] are
/// optional so a sheet that draws its own header (the Dial) can pass neither
/// and keep its layout.
class AuroraSheet extends StatelessWidget {
  const AuroraSheet({
    required this.child,
    this.title,
    this.eyebrow,
    this.padding = const EdgeInsets.fromLTRB(20, 10, 20, 22),
    this.showHandle = true,
    super.key,
  });

  final Widget child;
  final String? title;

  /// A small uppercase label above the title, the same style Settings sections
  /// use.
  final String? eyebrow;
  final EdgeInsetsGeometry padding;
  final bool showHandle;

  /// The panel itself, without the safe-area wrapper: a sheet body that wants
  /// to grow with the keyboard can wrap this in its own padding.
  Widget _panel(BuildContext context) {
    final heading = title;
    final overline = eyebrow;
    return Container(
      decoration: auroraSheetDecoration,
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHandle)
            Center(
              child: Container(
                width: 44,
                height: 5,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .3),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
          if (overline != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(overline, style: context.label),
            ),
          if (heading != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                heading,
                style: context.auroraTitle.copyWith(fontSize: 24),
              ),
            ),
          Flexible(child: child),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(top: false, child: _panel(context));
  }
}

/// One row in an Aurora menu sheet — a rounded glass tile with an icon in an
/// accent-tinted square, a title, an optional subtitle and a trailing chevron.
/// Disabled rows dim rather than vanish, so the menu never reshuffles.
class AuroraMenuTile extends StatelessWidget {
  const AuroraMenuTile({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.accent,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final tint = accent ?? lab.violet;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: title,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onTap!();
                  },
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: enabled ? 1 : .45,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: .10),
                      Colors.white.withValues(alpha: .045),
                    ],
                  ),
                  border: Border.all(color: Colors.white.withValues(alpha: .15)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            tint.withValues(alpha: .55),
                            tint.withValues(alpha: .22),
                          ],
                        ),
                        border: Border.all(
                          color: tint.withValues(alpha: .45),
                        ),
                      ),
                      child: Icon(icon, size: 19, color: lab.ink),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: context.itemName.copyWith(fontSize: 15.5),
                          ),
                          if (subtitle != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                subtitle!,
                                style: context.aside.copyWith(fontSize: 12.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (enabled)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: Colors.white.withValues(alpha: .55),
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
