import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Small text helpers for the Aurora glass look that screens share.
extension AuroraThemeX on BuildContext {
  /// The screen headline on the dark aurora page.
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
