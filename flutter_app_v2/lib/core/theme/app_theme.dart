import 'package:flutter/material.dart';

/// Direction D — "Porcelain".
///
/// The store-room layout, re-glazed: cool clinical porcelain instead of warm
/// paper. The page is a pale mint-grey, rows are near-white, and ink is a deep
/// blue-green. One accent still carries the whole app — a teal-sage for healthy
/// stock that only becomes clay or berry when a row actually needs attention.
/// Colours are exposed through a [LabPalette] theme extension so light and dark
/// can lerp instead of being switched with booleans.
///
/// Every text pair in both faces clears WCAG AA (4.5:1) against the surface it
/// actually sits on. `test/porcelain_palette_test.dart` holds the exact hexes
/// and fails the build if a future tweak drops a flag word below that line.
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
  });

  /// Page background.
  final Color bone;

  /// Row and sheet surface.
  final Color card;

  /// Primary text.
  final Color ink;

  /// Secondary text and quiet labels.
  final Color soft;

  /// Hairline dividers.
  final Color hair;

  /// Healthy stock.
  final Color sage;

  /// Below the order level.
  final Color clay;

  /// Empty.
  final Color berry;

  /// A state colour at background strength. Used to tint a whole row, so a
  /// problem can be spotted by sweeping a thumb down the list without reading
  /// a single word.
  Color wash(Color color, [double alpha = .055]) =>
      color.withValues(alpha: alpha);

  /// The colour a stock state is drawn in — the single source of truth so the
  /// jar, the flag word and the summary can never disagree.
  Color forState(StockSignal signal) => switch (signal) {
    StockSignal.fine => sage,
    StockSignal.order => clay,
    StockSignal.empty => berry,
  };

  /// Porcelain, daylight face.
  ///
  /// The accents are deliberately deeper than they look in isolation: a flag
  /// word is ten pixels tall, so sage and clay have to hold 4.5:1 on *both* the
  /// near-white row and the mint-grey page behind it.
  static const porcelainLight = LabPalette(
    bone: Color(0xFFE8EFED),
    card: Color(0xFFFAFCFB),
    ink: Color(0xFF16211F),
    soft: Color(0xFF5A6C65),
    hair: Color(0xFFD2DDDB),
    sage: Color(0xFF2A7460),
    clay: Color(0xFF8E5B22),
    berry: Color(0xFFAE3F4E),
  );

  /// Porcelain after dark: the same cool cast dropped to near-black, with the
  /// accents lifted so they glow instead of disappearing.
  static const porcelainDark = LabPalette(
    bone: Color(0xFF0E1615),
    card: Color(0xFF162020),
    ink: Color(0xFFE5EFEC),
    soft: Color(0xFF829691),
    hair: Color(0xFF253230),
    sage: Color(0xFF5FB89D),
    clay: Color(0xFFD6A25F),
    berry: Color(0xFFDE7C88),
  );

  /// The pair the app runs on.
  static const light = porcelainLight;
  static const dark = porcelainDark;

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
  }) => LabPalette(
    bone: bone ?? this.bone,
    card: card ?? this.card,
    ink: ink ?? this.ink,
    soft: soft ?? this.soft,
    hair: hair ?? this.hair,
    sage: sage ?? this.sage,
    clay: clay ?? this.clay,
    berry: berry ?? this.berry,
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
    );
  }

  /// Value equality, so an animating palette compares by colour rather than by
  /// identity. `lerp(t: 0)` and `lerp(t: 1)` then land exactly on the faces they
  /// started from instead of allocating a look-alike.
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
        other.berry == berry;
  }

  @override
  int get hashCode =>
      Object.hash(bone, card, ink, soft, hair, sage, clay, berry);
}

/// The size ladder. Five steps, fixed. Anything on screen picks one of these
/// rather than inventing a number — that is what makes a screen read as loud,
/// quiet and in between instead of uniformly medium.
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
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Handwritten asides — dates, hints, empty states.
  TextStyle get aside => TextStyle(
    fontFamily: 'Caveat',
    fontSize: 17,
    height: 1.1,
    color: lab.soft,
  );

  /// Item names. A clean sans: handwriting gives the app its character through
  /// asides and titles, but forty chemical names in a scrawl is tiring, and a
  /// name has to survive being read at arm's length across a bench.
  TextStyle get itemName => TextStyle(
    fontSize: LabType.body,
    height: 1.15,
    letterSpacing: -.2,
    fontWeight: FontWeight.w600,
    color: lab.ink,
  );

  /// Chemical formulas and categories.
  TextStyle get formula => TextStyle(
    fontSize: 12.5,
    height: 1.2,
    letterSpacing: .1,
    color: lab.soft,
  );

  /// Small spaced capitals used for eyebrows, units and flag words. Ten is the
  /// floor: anything smaller is unreadable on a phone held at arm's length.
  TextStyle get label => TextStyle(
    fontSize: LabType.micro,
    height: 1.1,
    letterSpacing: 1.1,
    fontWeight: FontWeight.w600,
    color: lab.soft,
  );

  /// Quantities. Tabular figures so a column of numbers lines up and never
  /// reflows while animating.
  TextStyle get figure => TextStyle(
    fontSize: LabType.body,
    height: 1.05,
    letterSpacing: -.4,
    fontWeight: FontWeight.w600,
    color: lab.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

abstract final class LabTheme {
  static ThemeData light() => _build(Brightness.light, LabPalette.light);
  static ThemeData dark() => _build(Brightness.dark, LabPalette.dark);

  static ThemeData _build(Brightness brightness, LabPalette lab) {
    final scheme = ColorScheme.fromSeed(
      seedColor: lab.sage,
      brightness: brightness,
    ).copyWith(
      surface: lab.bone,
      primary: lab.ink,
      secondary: lab.sage,
      error: lab.berry,
      onSurface: lab.ink,
    );

    final base = ThemeData(brightness: brightness, useMaterial3: true);

    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: lab.bone,
      canvasColor: lab.bone,
      extensions: [lab],
      splashFactory: InkSparkle.splashFactory,
      textTheme: base.textTheme.apply(
        bodyColor: lab.ink,
        displayColor: lab.ink,
      ),
      dividerTheme: DividerThemeData(color: lab.hair, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: lab.ink, size: 21),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
        hintStyle: TextStyle(color: lab.soft.withValues(alpha: .8)),
        labelStyle: TextStyle(color: lab.soft, fontSize: 13),
        floatingLabelStyle: TextStyle(color: lab.sage, fontSize: 13),
        border: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.hair, width: 1.2),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.hair, width: 1.2),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: lab.sage, width: 1.6),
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
          backgroundColor: lab.ink,
          foregroundColor: lab.bone,
          elevation: 0,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          textStyle: const TextStyle(
            fontSize: 13.5,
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
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: lab.ink,
          minimumSize: const Size(0, 46),
          side: BorderSide(color: lab.hair, width: 1.2),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: lab.ink,
        contentTextStyle: TextStyle(color: lab.bone, fontSize: 13),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: lab.bone,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: lab.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titleTextStyle: TextStyle(
          color: lab.ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -.3,
        ),
        contentTextStyle: TextStyle(color: lab.soft, fontSize: 13.5),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
        },
      ),
    );
  }
}
