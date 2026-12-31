import 'package:flutter/material.dart';

import 'app_theme.dart' show LabPalette, StockSignal;

/// Chalkboard — the palette this app is moving to.
///
/// The whole design rests on one idea: the app is a lab's own blackboard, in a
/// wooden frame, with a chalk tray. Nothing is glass, nothing glows, nothing is
/// rounded by CSS. Colour is never decoration — there are exactly five chalk
/// sticks and each one means one thing.
///
/// Contrast numbers are asserted in `test/chalk_theme_test.dart` against every
/// board skin, so a future tweak cannot quietly make `low!` unreadable.
@immutable
class ChalkPalette extends ThemeExtension<ChalkPalette> {
  const ChalkPalette({
    required this.skin,
    required this.board,
    required this.boardDeep,
    required this.chalk,
    required this.hairline,
    required this.yellow,
    required this.pink,
    required this.blue,
    required this.green,
    required this.frameLight,
    required this.frameMid,
    required this.frameDark,
    required this.markerMode,
  });

  /// Which board the user picked in Settings.
  final ChalkBoard skin;

  /// The writing surface, and the darker band behind the tray.
  final Color board;
  final Color boardDeep;

  /// Primary chalk: data. Names, quantities, anything you are meant to read.
  final Color chalk;

  /// A rule line. Deliberately low contrast (~2.2:1) because it is furniture,
  /// not information — chalkboards have smudges, not dividers.
  final Color hairline;

  /// "Watch it." Below the order level.
  final Color yellow;

  /// "It's gone." Out of stock, and destructive actions.
  final Color pink;

  /// The machine talking: scanner, sync state, voice input.
  final Color blue;

  /// Stock went up. Restock, and accepted undo.
  final Color green;

  /// The wooden frame, top to bottom.
  final Color frameLight;
  final Color frameMid;
  final Color frameDark;

  /// Marker mode is the accessibility escape hatch. It drops the grain, drops
  /// the second chalk pass, uses solid strokes and raises minimum sizes.
  /// Handwriting at chalk weight is a genuine low-vision problem; this is the
  /// honest answer to it rather than a promise that the chalk is legible enough.
  final bool markerMode;

  /// Secondary text: units, timestamps, quiet labels.
  ///
  /// 62% is not a stylistic number — at 50% this colour measures 4.34:1 on the
  /// green board, which fails WCAG AA for body text. 62% clears it at 5.8:1 on
  /// all three skins.
  Color get chalkDim => chalk.withValues(alpha: .62);

  /// Tertiary: a disabled stick, a ghosted tally. Never for text you must read.
  Color get chalkGhost => chalk.withValues(alpha: .38);

  /// The single source of truth for "what colour is this stock state".
  Color forState(StockSignal signal) => switch (signal) {
    StockSignal.fine => chalk,
    StockSignal.order => yellow,
    StockSignal.empty => pink,
  };

  /// Opacity of the dust tile over the board. Zero in marker mode.
  double get grainOpacity => markerMode ? 0 : .11;

  /// How many passes every stroke gets. The double pass is what makes chalk
  /// look like chalk; marker mode trades the texture for certainty.
  int get strokePasses => markerMode ? 1 : 2;

  /// Stroke widths for the two chalk passes: a body stroke and a lighter edge.
  double get strokePrimary => markerMode ? 2.2 : 2.4;
  double get strokeSecondary => markerMode ? 2.2 : 1.0;

  /// Wood is the only non-chalk material allowed on screen. Same palette of
  /// three for every skin — the frame is furniture, not a theme choice.
  LinearGradient get frameGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[frameLight, frameMid, frameDark],
    stops: const <double>[0, .55, 1],
  );

  static const Color woodLight = Color(0xFF6F4C2E);
  static const Color woodMid = Color(0xFF553A24);
  static const Color woodDark = Color(0xFF3B2818);

  /// The three boards. Every one of them is dark by design: there is no light
  /// theme, because a white blackboard is not a thing.
  static ChalkPalette of(
    ChalkBoard skin, {
    bool markerMode = false,
  }) => switch (skin) {
    ChalkBoard.green => ChalkPalette(
      skin: ChalkBoard.green,
      board: const Color(0xFF1D2C23),
      boardDeep: const Color(0xFF16231B),
      chalk: const Color(0xFFF1EFE4),
      hairline: const Color(0x42F1EFE4),
      yellow: const Color(0xFFF4D478),
      pink: const Color(0xFFF3A6AD),
      blue: const Color(0xFFA9D6F2),
      green: const Color(0xFFBFE3A8),
      frameLight: woodLight,
      frameMid: woodMid,
      frameDark: woodDark,
      markerMode: markerMode,
    ),
    ChalkBoard.slate => ChalkPalette(
      skin: ChalkBoard.slate,
      board: const Color(0xFF1B2A38),
      boardDeep: const Color(0xFF152230),
      chalk: const Color(0xFFF1EFE4),
      hairline: const Color(0x42F1EFE4),
      yellow: const Color(0xFFF4D478),
      pink: const Color(0xFFF3A6AD),
      blue: const Color(0xFFB9DEFF),
      green: const Color(0xFFBFE3A8),
      frameLight: woodLight,
      frameMid: woodMid,
      frameDark: woodDark,
      markerMode: markerMode,
    ),
    ChalkBoard.night => ChalkPalette(
      skin: ChalkBoard.night,
      board: const Color(0xFF101512),
      boardDeep: const Color(0xFF0A0D0B),
      chalk: const Color(0xFFF1EFE4),
      hairline: const Color(0x42F1EFE4),
      yellow: const Color(0xFFF7DD8C),
      pink: const Color(0xFFF7B8BE),
      blue: const Color(0xFFBCDEFA),
      green: const Color(0xFFC9EBB4),
      frameLight: const Color(0xFF4A4A52),
      frameMid: const Color(0xFF38383F),
      frameDark: const Color(0xFF26262C),
      markerMode: markerMode,
    ),
  };

  /// Paper — the one deliberately white surface in the app.
  ///
  /// Item sheets, the QR label preview and every exported document use it.
  /// Changing material is how the app signals "this is a form, not the board",
  /// and a blackboard cannot hold a printed report anyway.
  static const paper = Color(0xFFF5EFDD);
  static const paperInk = Color(0xFF2B2620);
  static const paperRule = Color(0x28403420);

  /// Bridge for screens that have not been re-skinned yet.
  ///
  /// One hundred and six call sites read `context.lab`, and `LabPalette` is a
  /// `ThemeExtension`. Rather than rewrite them all in one commit and ship a
  /// broken app in between, the chalk palette is also mapped into the old slots:
  /// an unconverted Aurora screen renders in chalk colours on day one, and each
  /// screen then gets properly rewritten on its own schedule.
  LabPalette toLabPalette() => LabPalette(
    bone: board,
    card: boardDeep,
    ink: chalk,
    soft: chalkDim,
    hair: hairline,
    sage: green,
    clay: yellow,
    berry: pink,
    violet: blue,
    cyan: blue,
    pink: pink,
    amber: yellow,
  );

  @override
  ChalkPalette copyWith({
    ChalkBoard? skin,
    Color? board,
    Color? boardDeep,
    Color? chalk,
    Color? hairline,
    Color? yellow,
    Color? pink,
    Color? blue,
    Color? green,
    Color? frameLight,
    Color? frameMid,
    Color? frameDark,
    bool? markerMode,
  }) => ChalkPalette(
    skin: skin ?? this.skin,
    board: board ?? this.board,
    boardDeep: boardDeep ?? this.boardDeep,
    chalk: chalk ?? this.chalk,
    hairline: hairline ?? this.hairline,
    yellow: yellow ?? this.yellow,
    pink: pink ?? this.pink,
    blue: blue ?? this.blue,
    green: green ?? this.green,
    frameLight: frameLight ?? this.frameLight,
    frameMid: frameMid ?? this.frameMid,
    frameDark: frameDark ?? this.frameDark,
    markerMode: markerMode ?? this.markerMode,
  );

  @override
  ChalkPalette lerp(covariant ChalkPalette? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return ChalkPalette(
      // Skins switch rather than blend: a half-green half-slate board is
      // neither, and an animated skin change should cross-fade the backdrop.
      skin: t < .5 ? skin : other.skin,
      board: mix(board, other.board),
      boardDeep: mix(boardDeep, other.boardDeep),
      chalk: mix(chalk, other.chalk),
      hairline: mix(hairline, other.hairline),
      yellow: mix(yellow, other.yellow),
      pink: mix(pink, other.pink),
      blue: mix(blue, other.blue),
      green: mix(green, other.green),
      frameLight: mix(frameLight, other.frameLight),
      frameMid: mix(frameMid, other.frameMid),
      frameDark: mix(frameDark, other.frameDark),
      markerMode: t < .5 ? markerMode : other.markerMode,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChalkPalette &&
      other.skin == skin &&
      other.board == board &&
      other.boardDeep == boardDeep &&
      other.chalk == chalk &&
      other.hairline == hairline &&
      other.yellow == yellow &&
      other.pink == pink &&
      other.blue == blue &&
      other.green == green &&
      other.markerMode == markerMode;

  @override
  int get hashCode => Object.hash(
    skin,
    board,
    boardDeep,
    chalk,
    hairline,
    yellow,
    pink,
    blue,
    green,
    markerMode,
  );
}

/// Board skins, in the order Settings offers them.
enum ChalkBoard {
  green('Green board'),
  slate('Slate'),
  night('Night');

  const ChalkBoard(this.label);

  final String label;
}

/// The three faces.
///
/// [hand] carries the personality — headings, annotations, and any number that
/// is the point of the row. [written] is the workhorse: chalk-shaped, still
/// legible six deep in a list. [notation] exists because Architects Daughter
/// has no subscripts and no Greek — `C₂H₅OH` and `µg` only render through it,
/// so it is the fallback on every chalk style below. That was checked against
/// the shipped font binaries, not assumed.
abstract final class ChalkFont {
  static const String hand = 'Caveat';
  static const String written = 'ArchitectsDaughter';
  static const String notation = 'JetBrainsMono';

  /// Chemistry-first fallback order for body text.
  static const List<String> writtenFallback = <String>[written, notation, hand];

  /// Number-first order for quantities.
  static const List<String> handFallback = <String>[hand, written, notation];
}

/// Type scale.
///
/// The floors are load-bearing: handwritten faces lose their shape below these
/// sizes, and a 10px `low!` in chalk reads as a smudge rather than a warning.
abstract final class ChalkType {
  static const double micro = 12;
  static const double small = 14;
  static const double body = 16;
  static const double lead = 19;
  static const double title = 24;
  static const double display = 34;
  static const double figure = 56;

  /// Marker mode lifts the floor, because handwriting is the thing that gets
  /// hard to read rather than the thing that gets small.
  static double resolved(ChalkPalette palette, double size) =>
      palette.markerMode && size < minimumFloor ? minimumFloor : size;

  static const double minimumFloor = 13;

  static TextStyle written(
    ChalkPalette palette, {
    double size = body,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double height = 1.35,
    double spacing = 0,
  }) => TextStyle(
    fontFamily: ChalkFont.written,
    fontFamilyFallback: ChalkFont.writtenFallback,
    fontSize: resolved(palette, size),
    fontWeight: palette.markerMode && weight == FontWeight.w400
        ? FontWeight.w500
        : weight,
    color: color ?? palette.chalk,
    height: height,
    letterSpacing: spacing,
  );

  static TextStyle hand(
    ChalkPalette palette, {
    double size = title,
    Color? color,
    double height = 1.15,
  }) => TextStyle(
    fontFamily: ChalkFont.hand,
    fontFamilyFallback: ChalkFont.handFallback,
    fontSize: resolved(palette, size),
    // Caveat ships a 400-700 weight axis; 700 is the only weight that keeps
    // its shape at chalk widths. Bold is never faked with a second stroke in
    // text, only in drawn marks.
    fontWeight: FontWeight.w700,
    color: color ?? palette.chalk,
    height: height,
  );

  static TextStyle notation(
    ChalkPalette palette, {
    double size = small,
    Color? color,
  }) => TextStyle(
    fontFamily: ChalkFont.notation,
    fontSize: resolved(palette, size),
    color: color ?? palette.chalkDim,
    height: 1.3,
  );
}

/// The app's `ThemeData`.
///
/// Scaffolds stay transparent: the board is painted once behind the whole
/// navigator by `ChalkBackdrop`, so pushed routes share one surface instead of
/// stacking another opaque rectangle on top of it.
abstract final class ChalkTheme {
  static ThemeData dark({
    ChalkBoard skin = ChalkBoard.green,
    bool markerMode = false,
  }) {
    final palette = ChalkPalette.of(skin, markerMode: markerMode);
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.dark(
        primary: palette.chalk,
        onPrimary: palette.board,
        secondary: palette.blue,
        onSecondary: palette.board,
        error: palette.pink,
        onError: palette.board,
        surface: palette.board,
        onSurface: palette.chalk,
        onSurfaceVariant: palette.chalkDim,
        outline: palette.hairline,
        outlineVariant: palette.hairline,
      ),
      textTheme: buildTextTheme(palette),
    );
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: palette.board,
      // No ripples, no glows: chalk does not reflect. Pressing a row brightens
      // the dust a hair instead.
      splashFactory: NoSplash.splashFactory,
      highlightColor: palette.chalk.withValues(alpha: .06),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 1.5,
        space: 1,
      ),
      iconTheme: IconThemeData(color: palette.chalkDim, size: 20),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: ChalkType.hand(palette, size: ChalkType.lead),
        iconTheme: IconThemeData(color: palette.chalk),
      ),
      // Material surfaces are square here on purpose. Frames come from
      // ChalkBox, so a rounded rectangle would fight the hand-drawn one.
      cardTheme: CardThemeData(
        color: palette.boardDeep,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ChalkPalette.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        titleTextStyle: ChalkType.written(
          palette,
          size: ChalkType.lead,
          weight: FontWeight.w700,
          color: ChalkPalette.paperInk,
        ),
        contentTextStyle: ChalkType.written(
          palette,
          color: ChalkPalette.paperInk,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: ChalkPalette.paper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      inputDecorationTheme: InputDecorationTheme(
        // A field is an underline drawn in chalk, never a rounded box.
        filled: false,
        isDense: true,
        hintStyle: ChalkType.written(palette, color: palette.chalkGhost),
        labelStyle: ChalkType.written(palette, size: ChalkType.small),
        contentPadding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.hairline, width: 1.5),
        ),
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.blue, width: 2),
        ),
        errorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.pink, width: 2),
        ),
        focusedErrorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: palette.pink, width: 2),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.chalk,
          textStyle: ChalkType.written(palette),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.chalk,
          foregroundColor: palette.board,
          textStyle: ChalkType.written(
            palette,
            weight: FontWeight.w700,
          ),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.chalk,
          side: BorderSide(color: palette.chalkDim, width: 1.5),
          textStyle: ChalkType.written(palette),
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        // Undo lives in the chalk tray, not here. This only exists for
        // unreachable states, so it stays quiet and never animated.
        backgroundColor: palette.boardDeep,
        contentTextStyle: ChalkType.written(palette, size: ChalkType.small),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: palette.chalk,
        linearTrackColor: palette.hairline,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.boardDeep,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        textStyle: ChalkType.written(palette),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: palette.boardDeep),
        textStyle: ChalkType.written(palette, size: ChalkType.small),
        waitDuration: const Duration(milliseconds: 500),
      ),
      extensions: <ThemeExtension<dynamic>>[
        palette,
        // Legacy screens keep rendering while they are converted one at a time.
        palette.toLabPalette(),
      ],
    );
  }

  /// Named `buildTextTheme` rather than `textTheme` so it can never shadow the
  /// `textTheme:` argument it gets passed into.
  static TextTheme buildTextTheme(ChalkPalette palette) => TextTheme(
    displayLarge: ChalkType.hand(palette, size: ChalkType.figure),
    displayMedium: ChalkType.hand(palette, size: ChalkType.display),
    displaySmall: ChalkType.hand(palette, size: ChalkType.title),
    headlineLarge: ChalkType.hand(palette, size: ChalkType.display),
    headlineMedium: ChalkType.hand(palette, size: ChalkType.title),
    headlineSmall: ChalkType.written(
      palette,
      size: ChalkType.lead,
      weight: FontWeight.w700,
    ),
    titleLarge: ChalkType.written(
      palette,
      size: ChalkType.lead,
      weight: FontWeight.w700,
      height: 1.25,
    ),
    titleMedium: ChalkType.written(palette, weight: FontWeight.w700),
    titleSmall: ChalkType.written(palette, size: ChalkType.small),
    bodyLarge: ChalkType.written(palette),
    bodyMedium: ChalkType.written(palette, size: ChalkType.small),
    bodySmall: ChalkType.written(palette, size: ChalkType.micro, color: palette.chalkDim),
    labelLarge: ChalkType.written(
      palette,
      size: ChalkType.small,
      weight: FontWeight.w700,
    ),
    labelMedium: ChalkType.written(
      palette,
      size: ChalkType.micro,
      color: palette.chalkDim,
    ),
    labelSmall: ChalkType.written(
      palette,
      size: ChalkType.micro,
      color: palette.chalkDim,
    ),
  );
}

/// Access to the chalk palette, matching how screens already reach
/// `LabPalette` through `context.lab`.
extension ChalkThemeX on BuildContext {
  ChalkPalette get chalk => Theme.of(this).extension<ChalkPalette>()!;
}
