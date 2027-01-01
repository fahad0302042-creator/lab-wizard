import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// The glass register.
///
/// Two inks were the old idea; this one is a single dark surface with a quiet
/// wallpaper underneath and translucent panels floating on it. The palette is
/// deliberately small — one neutral ramp, one blue for "this is a control", and
/// the three stock signals. Anything else would compete with the blur.
class GlassPalette extends ThemeExtension<GlassPalette> {
  const GlassPalette({
    required this.base,
    required this.text,
    required this.textSoft,
    required this.textDim,
    required this.hairline,
    required this.edge,
    required this.blue,
    required this.green,
    required this.orange,
    required this.red,
  });

  /// The colour behind everything, under the wallpaper.
  final Color base;

  /// Primary text on glass.
  final Color text;

  /// Secondary text — captions, units, timestamps.
  final Color textSoft;

  /// The quietest tier. Never used for anything a person must read.
  final Color textDim;

  /// White hairline used for panel borders and row separators.
  final Color hairline;

  /// The brighter edge on the top of a panel, where light would catch it.
  final Color edge;

  final Color blue;
  final Color green;
  final Color orange;
  final Color red;

  /// The fill of a glass panel: bright at the top-left, falling away.
  ///
  /// Not a flat white tint — a flat tint reads as fog. The fall-off is what
  /// makes the surface feel like it has thickness.
  LinearGradient get panelGradient => const LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x2BFFFFFF), Color(0x0EFFFFFF)],
  );

  /// A drawer or sheet floats over other glass, so it needs more body than a
  /// panel that sits directly on the wallpaper.
  LinearGradient get liftGradient => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xF7303644), Color(0xFA151923)],
  );

  static const GlassPalette standard = GlassPalette(
    base: Color(0xFF0A0C14),
    text: Color(0xFFFFFFFF),
    textSoft: Color(0x9EFFFFFF),
    textDim: Color(0x75FFFFFF),
    hairline: Color(0x29FFFFFF),
    edge: Color(0x42FFFFFF),
    blue: Color(0xFF0A84FF),
    green: Color(0xFF30D158),
    orange: Color(0xFFFF9F0A),
    red: Color(0xFFFF453A),
  );

  @override
  GlassPalette copyWith({
    Color? base,
    Color? text,
    Color? textSoft,
    Color? textDim,
    Color? hairline,
    Color? edge,
    Color? blue,
    Color? green,
    Color? orange,
    Color? red,
  }) => GlassPalette(
    base: base ?? this.base,
    text: text ?? this.text,
    textSoft: textSoft ?? this.textSoft,
    textDim: textDim ?? this.textDim,
    hairline: hairline ?? this.hairline,
    edge: edge ?? this.edge,
    blue: blue ?? this.blue,
    green: green ?? this.green,
    orange: orange ?? this.orange,
    red: red ?? this.red,
  );

  @override
  GlassPalette lerp(ThemeExtension<GlassPalette>? other, double t) {
    if (other is! GlassPalette) return this;
    return GlassPalette(
      base: Color.lerp(base, other.base, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSoft: Color.lerp(textSoft, other.textSoft, t)!,
      textDim: Color.lerp(textDim, other.textDim, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      edge: Color.lerp(edge, other.edge, t)!,
      blue: Color.lerp(blue, other.blue, t)!,
      green: Color.lerp(green, other.green, t)!,
      orange: Color.lerp(orange, other.orange, t)!,
      red: Color.lerp(red, other.red, t)!,
    );
  }
}

extension GlassContext on BuildContext {
  /// The glass palette, with a fallback so a widget test that forgets to install
  /// the theme renders something sane instead of throwing.
  GlassPalette get glass =>
      Theme.of(this).extension<GlassPalette>() ?? GlassPalette.standard;
}

/// The radius scale. Rounded enough to read as iOS, consistent enough that a
/// sheet, a tile and a row agree with each other.
abstract final class GlassRadius {
  static const double panel = 26;
  static const double tile = 22;
  static const double row = 18;
  static const double sheet = 38;
  static const double control = 16;
  static const double pill = 999;
}

abstract final class GlassType {
  static const TextStyle pageTitle = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 33,
    height: 1.1,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
  );

  static const TextStyle sheetTitle = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 25,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
  );

  static const TextStyle section = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.7,
  );

  static const TextStyle rowTitle = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 16,
    height: 1.2,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.3,
  );

  static const TextStyle body = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 13,
    height: 1.35,
    fontWeight: FontWeight.w400,
  );

  static const TextStyle caption = TextStyle(
    fontFamily: 'Outfit',
    fontSize: 12,
    height: 1.35,
    fontWeight: FontWeight.w400,
  );

  /// Every number a person acts on. Tabular, so a changing value does not
  /// jitter the row it sits in.
  static const TextStyle numeral = TextStyle(
    fontFamily: 'JetBrainsMono',
    fontSize: 16,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle statNumber = TextStyle(
    fontFamily: 'JetBrainsMono',
    fontSize: 26,
    fontWeight: FontWeight.w700,
    letterSpacing: -1,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle mono = TextStyle(
    fontFamily: 'JetBrainsMono',
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
  );

  static const TextStyle amount = TextStyle(
    fontFamily: 'JetBrainsMono',
    fontSize: 42,
    height: 1,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.6,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

abstract final class GlassTheme {
  /// The legacy palette, remapped onto glass.
  ///
  /// Most of the app still reads `context.lab`. Installing a palette whose
  /// "bone" is the glass base and whose "ink" is white means those screens stop
  /// looking like a chalkboard the moment the theme changes, without touching a
  /// single one of them. They will be converted to real glass panels one at a
  /// time; until then they are at least the right colour.
  static const LabPalette _legacy = LabPalette(
    bone: Color(0xFF0A0C14),
    card: Color(0xFF141823),
    ink: Color(0xFFFFFFFF),
    soft: Color(0xB3FFFFFF),
    hair: Color(0x33FFFFFF),
    sage: Color(0xFF30D158),
    clay: Color(0xFFFF9F0A),
    berry: Color(0xFFFF453A),
    violet: Color(0xFF9B8CFF),
    cyan: Color(0xFF64D2FF),
    pink: Color(0xFFFF7EB6),
    amber: Color(0xFFFFD60A),
  );

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Outfit',
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF0A84FF),
        onPrimary: Color(0xFFFFFFFF),
        secondary: Color(0xFF30D158),
        onSecondary: Color(0xFF04120A),
        error: Color(0xFFFF453A),
        onError: Color(0xFFFFFFFF),
        surface: Color(0xFF10131C),
        onSurface: Color(0xFFFFFFFF),
        onSurfaceVariant: Color(0x9EFFFFFF),
        outline: Color(0x42FFFFFF),
        outlineVariant: Color(0x29FFFFFF),
      ),
    );
    return base.copyWith(
      // Glass is always drawn over the wallpaper, so a screen never paints its
      // own background — otherwise the blur has nothing to pick up.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: GlassPalette.standard.base,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.white.withValues(alpha: .06),
      dividerTheme: const DividerThemeData(
        color: Color(0x29FFFFFF),
        thickness: .5,
        space: .5,
      ),
      iconTheme: const IconThemeData(color: Color(0xB3FFFFFF), size: 20),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        behavior: SnackBarBehavior.floating,
      ),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Color(0xFF0A84FF),
        selectionColor: Color(0x550A84FF),
        selectionHandleColor: Color(0xFF0A84FF),
      ),
      extensions: const <ThemeExtension<dynamic>>[
        GlassPalette.standard,
        _legacy,
      ],
    );
  }
}
