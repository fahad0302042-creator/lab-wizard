import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Small helpers for the Aurora glass look that screens share: the page
/// background gradient and the glass bottom sheet surface.
extension AuroraThemeX on BuildContext {
  /// The plain page gradient behind a scrollable panel. Cheaper than a coded
  /// blur — it is a linear gradient with a hint of the aurora cast at the top.
  BoxDecoration get auroraPage => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        const Color(0xFF0B0A22),
        lab.bone,
      ],
    ),
  );

  /// Text on the dark aurora page. Secondary text must stay at 0.75 alpha or
  /// above to hold WCAG AA — the mock-up's 0.55 reads as invisible in daylight.
  TextStyle get auroraTitle => TextStyle(
    fontFamily: 'Outfit',
    fontSize: 30,
    height: 1.1,
    fontWeight: FontWeight.w600,
    letterSpacing: -.6,
    color: lab.ink,
  );

  TextStyle get auroraEyebrow => TextStyle(
    fontFamily: 'Outfit',
    fontSize: 12.5,
    height: 1.25,
    fontWeight: FontWeight.w400,
    color: lab.soft,
  );
}
