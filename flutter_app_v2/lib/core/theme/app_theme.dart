import 'package:flutter/material.dart';

/// Aurora Bento — the palette this app ships.
///
/// The design is dark on purpose: a deep midnight-navy page, drifting violet /
/// cyan / pink glow behind frosted glass cards, and one accent that only turns
/// amber or rose when a row actually needs attention.
///
/// The names [bone], [card] and [ink] are kept from the previous Porcelain
/// theme so every existing screen re-skins from this one file: `bone` is the
/// page, `card` is the opaque surface colour used behind glass (and the colour
/// contrast is measured against), `ink` is primary text, `soft` is secondary.
///
/// Every text pair clears WCAG AA (4.5:1) against [card] and [bone]; the exact
/// hexes live in `test/aurora_palette_test.dart`, so a future tweak cannot
/// quietly make a flag word unreadable.
@immutable
class LabPalette extends ThemeExtension<LabPalette> {
  const LabPalette({
    required this.bone,
    required this.card,
    required this.ink,
    required this.soft,
    required this.hair,
    required this.sage,
    required this.clay,
    required this.berry,
    required this.violet,
    required this.cyan,
    required this.pink,
    required this.amber,
  });

  /// Page background — midnight navy.
  final Color bone;

  /// Row and sheet surface (opaque). Glass adds translucency on top.
  final Color card;

  /// Primary text.
  final Color ink;

  /// Secondary text and quiet labels.
  final Color soft;

  /// Hairline dividers and glass borders.
  final Color hair;

  /// Healthy stock.
  final Color sage;

  /// Below the order level.
  final Color clay;

  /// Empty.
  final Color berry;

  /// Aurora accents used for the hero gradient and tile tints.
  final Color violet;
  final Color cyan;
  final Color pink;
  final Color amber;

  /// A state colour at background strength. Used to tint a whole row, so a
  /// problem can be spotted by sweeping a thumb down the list without reading
  /// a single word.
  Color wash(Color color, [double alpha = .07]) =>
      color.withValues(alpha: alpha);

  /// The colour a stock state is drawn in — the single source of truth so the
  /// jar, the flag word and the summary can never disagree.
  Color forState(StockSignal signal) => switch (signal) {
    StockSignal.fine => sage,
    StockSignal.order => clay,
    StockSignal.empty => berry,
  };

  /// Aurora, the pair the app runs on.
  ///
  /// The accents are lifted far enough above the near-black surfaces that the
  /// ten-pixel flag words hold 4.5:1 on both the row and the page behind it.
  static const aurora = LabPalette(
    bone: Color(0xFF06070F),
    card: Color(0xFF12102E),
    ink: Color(0xFFFFFFFF),
    soft: Color(0xFFB4B2D8),
    hair: Color(0xFF2A2850),
    sage: Color(0xFF34D399),
    clay: Color(0xFFFBBF24),
    berry: Color(0xFFFB7185),
    violet: Color(0xFF7C3AED),
    cyan: Color(0xFF06B6D4),
    pink: Color(0xFFEC4899),
    amber: Color(0xFFF59E0B),
  );

  /// Aurora is night-only. The light slot is the same palette so the theme
  /// never flashes a pale page for a frame, whatever the system reports.
  static const auroraLight = aurora;

  static const light = aurora;
  static const dark = aurora;

  @override
  LabPalette copyWith({
    Color? bone,
    Color? card,
    Color? ink,
    Color? soft,
    Color? hair,
    Color? sage,
    Color? clay,
    Color? berry,
    Color? violet,
    Color? cyan,
    Color? pink,
    Color? amber,
  }) => LabPalette(
    bone: bone ?? this.bone,
    card: card ?? this.card,
    ink: ink ?? this.ink,
    soft: soft ?? this.soft,
    hair: hair ?? this.hair,
    sage: sage ?? this.sage,
    clay: clay ?? this.clay,
    berry: berry ?? this.berry,
    violet: violet ?? this.violet,
    cyan: cyan ?? this.cyan,
    pink: pink ?? this.pink,
    amber: amber ?? this.amber,
  );

  @override
  LabPalette lerp(covariant LabPalette? other, double t) {
    if (other == null) return this;
    return LabPalette(
      bone: Color.lerp(bone, other.bone, t)!,
      card: Color.lerp(card, other.card, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      soft: Color.lerp(soft, other.soft, t)!,
      hair: Color.lerp(hair, other.hair, t)!,
      sage: Color.lerp(sage, other.sage, t)!,
      clay: Color.lerp(clay, other.clay, t)!,
      berry: Color.lerp(berry, other.berry, t)!,
      violet: Color.lerp(violet, other.violet, t)!,
      cyan: Color.lerp(cyan, other.cyan, t)!,
      pink: Color.lerp(pink, other.pink, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
    );
  }

  /// Value equality, so an animating palette compares by colour rather than by
  /// identity.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LabPalette &&
        other.bone == bone &&
        other.card == card &&
        other.ink == ink &&
        other.soft == soft &&
        other.hair == hair &&
        other.sage == sage &&
        other.clay == clay &&
        other.berry == berry &&
        other.violet == violet &&
        other.cyan == cyan &&
        other.pink == pink &&
        other.amber == amber;
  }

  @override
  int get hashCode => Object.hash(
    bone,
    card,
    ink,
    soft,
    hair,
    sage,
    clay,
    berry,
    violet,
    cyan,
    pink,
    amber,
  );
}

/// The size ladder. Fixed steps, so a screen reads as loud, quiet and in
/// between instead of uniformly medium.
abstract final class LabType {
  /// Eyebrows, units, flag words.
  static const micro = 10.0;

  /// Body copy and secondary lines.
  static const small = 13.0;

  /// The primary reading size: quantities, list values.
  static const body = 17.0;

  /// Section and sheet titles.
  static const title = 24.0;

  /// One per screen: the headline that answers "what do I need to know".
  static const display = 31.0;
}

/// What a row is signalling. Three values, not four: "healthy" and "no limit
/// set" both mean *nothing is wrong*, so they share an appearance and the
/// difference lives in the caption instead.
enum StockSignal { fine, order, empty }

extension LabThemeX on BuildContext {
  LabPalette get lab => Theme.of(this).extension<LabPalette>()!;
  bool get isDark => true;

  /// Quiet asides — dates, hints, empty states. Outfit light, slightly spaced.
  TextStyle get aside => TextStyle(
    fontFamily: 'Outfit',
    fontSize: 15,
    height: 1.25,
    fontWeight: FontWeight.w300,
    letterSpacing: .1,
    color: lab.soft,
  );

  /// Item names. Outfit medium-semibold: reads clean down a long shelf.
  TextStyle get itemName => TextStyle(
    fontFamily: 'Outfit',
    fontSize: LabType.body,
    height: 1.15,
    letterSpacing: -.2,
    fontWeight: FontWeight.w600,
    color: lab.ink,
  );

  /// Chemical formulas and categories — monospaced, like a label on a bottle.
  TextStyle get formula => TextStyle(
    fontFamily: 'JetBrainsMono',
    fontSize: 12,
    height: 1.2,
    letterSpacing: .1,
    fontWeight: FontWeight.w500,
    color: lab.soft,
  );

  /// Small spaced capitals used for eyebrows, units and flag words. Ten is the
  /// floor: anything smaller is unreadable on a phone held at arm's length.
  TextStyle get label => TextStyle(
    fontFamily: 'Outfit',
    fontSize: LabType.micro,
    height: 1.1,
    letterSpacing: 1.1,
    fontWeight: FontWeight.w600,
    color: lab.soft,
  );

  /// Quantities. Tabular figures so a column of numbers lines up and never
  /// reflows while animating.
  TextStyle get figure => TextStyle(
    fontFamily: 'Outfit',
    fontSize: LabType.body,
    height: 1.05,
    letterSpacing: -.4,
    fontWeight: FontWeight.w600,
    color: lab.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

abstract final class LabTheme {
  /// Aurora is night-only: both slots build the same dark theme with the same
  /// palette, so the app never flashes a pale page for a frame whatever the
  /// system reports. `MaterialApp` still wants a `theme` and a `darkTheme`, and
  /// tests reference both names, so keep the pair — just don't read `light()`
  /// as a light theme.
  static ThemeData light() => _build(LabPalette.light);
  static ThemeData dark() => _build(LabPalette.dark);

  static ThemeData _build(LabPalette lab) {
    final scheme = ColorScheme.fromSeed(
      seedColor: lab.violet,
      brightness: Brightness.dark,
    ).copyWith(
      // The stock M3 surfaces are a greenish charcoal from the seed; pin the
      // container tones to the Aurora card colours so the date/time pickers,
      // dropdown menus and dialogs read as the same night-blue app, not a
      // Material demo dropped into it.
      surface: lab.bone,
      surfaceContainerLowest: const Color(0xFF0B0A22),
      surfaceContainerLow: const Color(0xFF15133A),
      surfaceContainer: const Color(0xFF1B1946),
      surfaceContainerHigh: const Color(0xFF211F52),
      surfaceContainerHighest: const Color(0xFF26245C),
      primary: lab.violet,
      secondary: lab.cyan,
      tertiary: lab.pink,
      error: lab.berry,
      onSurface: lab.ink,
      onSurfaceVariant: lab.soft,
      outline: lab.hair,
      outlineVariant: lab.hair,
    );

    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: 'Outfit',
    );

    return base.copyWith(
      colorScheme: scheme,
      // The page itself is transparent: one aurora backdrop sits behind the
      // whole navigator (see `LabWizardApp.builder`), so every screen — tabs
      // and pushed routes alike — shows the same drifting glow. A painted
      // bone background on any Scaffold would hide it. Sheets, cards and
      // dialogs that want a solid surface set their own colour.
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: lab.bone,
      extensions: [lab],
      splashFactory: InkSparkle.splashFactory,
      textTheme: base.textTheme.apply(
        fontFamily: 'Outfit',
        bodyColor: lab.ink,
        displayColor: lab.ink,
      ),
      dividerTheme: DividerThemeData(color: lab.hair, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: lab.ink, size: 21),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: lab.ink,
        titleTextStyle: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -.3,
          color: lab.ink,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        hintStyle: TextStyle(color: lab.soft.withValues(alpha: .75)),
        labelStyle: TextStyle(color: lab.soft, fontSize: 13),
        floatingLabelStyle: TextStyle(color: lab.cyan, fontSize: 13),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.hair, width: 1.2),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.hair, width: 1.2),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.cyan, width: 1.6),
        ),
        errorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.berry, width: 1.2),
        ),
        focusedErrorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.berry, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: lab.violet,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          textStyle: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: .2,
          ),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: lab.ink,
          minimumSize: const Size(0, 44),
          textStyle: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: lab.ink,
          minimumSize: const Size(0, 46),
          side: BorderSide(color: lab.hair, width: 1.2),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1E1B4B),
        contentTextStyle: const TextStyle(
          fontFamily: 'Outfit',
          color: Colors.white,
          fontSize: 13.5,
        ),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: lab.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
      ),
      dialogTheme: DialogThemeData(
        // The Aurora panel colour, with a hairline rim so a dialog reads as
        // the same glass as a sheet rather than a stock Material card.
        backgroundColor: lab.card,
        surfaceTintColor: Colors.transparent,
        barrierColor: const Color(0x8C06070F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: .14)),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'Outfit',
          color: lab.ink,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          letterSpacing: -.3,
        ),
        contentTextStyle: TextStyle(color: lab.soft, fontSize: 14),
      ),
      // The overflow menus (Reports' logo menu and any future one) get the
      // same dark indigo surface and Outfit text as the sheets.
      popupMenuTheme: PopupMenuThemeData(
        color: const Color(0xFF1B1946),
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withValues(alpha: .12)),
        ),
        textStyle: const TextStyle(
          fontFamily: 'Outfit',
          fontSize: 14,
          color: Colors.white,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
    );
  }
}
