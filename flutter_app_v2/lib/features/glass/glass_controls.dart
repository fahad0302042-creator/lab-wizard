import 'package:flutter/material.dart';

import '../../core/theme/glass_theme.dart';

/// A labelled field on the glass surface.
///
/// A `TextFormField` inside a bordered translucent box rather than a Material
/// input: the theme's underline and floating label are the single most
/// material-looking thing in the app, and these sheets sit directly over the
/// rows they describe.
class GlassField extends StatelessWidget {
  const GlassField({
    required this.controller,
    required this.label,
    this.hint,
    this.suffix,
    this.keyboardType,
    this.maxLines = 1,
    this.enabled = true,
    this.autofocus = false,
    this.textCapitalization = TextCapitalization.none,
    this.validator,
    this.onChanged,
    this.obscure = false,
    this.trailing,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? suffix;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool enabled;
  final bool autofocus;
  final TextCapitalization textCapitalization;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final bool obscure;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 6),
          child: Text(
            label.toUpperCase(),
            style: GlassType.section.copyWith(
              color: glass.textSoft,
              fontSize: 9.5,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(GlassRadius.control),
            border: Border.all(color: glass.hairline, width: .5),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: controller,
                  enabled: enabled,
                  autofocus: autofocus,
                  obscureText: obscure,
                  keyboardType: keyboardType,
                  maxLines: maxLines,
                  textCapitalization: textCapitalization,
                  validator: validator,
                  onChanged: onChanged,
                  cursorColor: glass.blue,
                  style: GlassType.rowTitle.copyWith(
                    color: enabled ? glass.text : glass.textDim,
                    fontSize: 15,
                    height: 1.3,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    hintText: hint,
                    hintStyle: GlassType.body.copyWith(
                      color: glass.textDim,
                      fontSize: 13.5,
                    ),
                    errorStyle: TextStyle(color: glass.red, fontSize: 11),
                  ),
                ),
              ),
              if (trailing != null) trailing!,
              if (suffix != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    suffix!,
                    style: GlassType.mono.copyWith(
                      color: glass.textDim,
                      fontSize: 11.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The one button per sheet that commits.
///
/// Hand-built for the same reason as the field, and because a disabled state
/// here means "already saving" — it has to look inert while the write is in
/// flight, not just be unpressable.
class GlassActionButton extends StatelessWidget {
  const GlassActionButton({
    required this.label,
    required this.onTap,
    this.tone,
    this.busy = false,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback? onTap;
  final Color? tone;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final color = tone ?? glass.blue;
    final enabled = onTap != null && !busy;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: enabled ? .92 : .35),
          borderRadius: BorderRadius.circular(GlassRadius.control),
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: color.withValues(alpha: .35),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: busy
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: Colors.white),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    label,
                    style: GlassType.rowTitle.copyWith(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
