import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart' show LabPalette, StockSignal;
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';

/// Chalkboard palette contract.
///
/// The hexes are written out here rather than read back from [ChalkPalette] on
/// purpose: changing a colour has to be a deliberate act that edits this file
/// too, and every value then goes through the contrast checks below — on all
/// three board skins, not just the default one.
const Map<String, Map<String, int>> _boards = <String, Map<String, int>>{
  'green': <String, int>{
    'board': 0xFF1D2C23,
    'chalk': 0xFFF1EFE4,
    'yellow': 0xFFF4D478,
    'pink': 0xFFF3A6AD,
    'blue': 0xFFA9D6F2,
    'green': 0xFFBFE3A8,
  },
  'slate': <String, int>{
    'board': 0xFF1B2A38,
    'chalk': 0xFFF1EFE4,
    'yellow': 0xFFF4D478,
    'pink': 0xFFF3A6AD,
    'blue': 0xFFB9DEFF,
    'green': 0xFFBFE3A8,
  },
  'night': <String, int>{
    'board': 0xFF101512,
    'chalk': 0xFFF1EFE4,
    'yellow': 0xFFF7DD8C,
    'pink': 0xFFF7B8BE,
    'blue': 0xFFBCDEFA,
    'green': 0xFFC9EBB4,
  },
};

/// WCAG 2.1 relative luminance.
///
/// Reads channels out of `toARGB32()` instead of `c.red` / `c.green` / `c.blue`:
/// those int getters are deprecated on this SDK and CI analyzes with
/// `--fatal-infos`, so a deprecated member here fails the build outright.
double _luminance(Color color) {
  final argb = color.toARGB32();
  double channel(int value) {
    final v = value / 255;
    if (v <= 0.04045) return v / 12.92;
    return math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel((argb >> 16) & 0xFF) +
      0.7152 * channel((argb >> 8) & 0xFF) +
      0.0722 * channel(argb & 0xFF);
}

double _contrast(Color foreground, Color background) {
  final a = _luminance(foreground);
  final b = _luminance(background);
  final lighter = math.max(a, b);
  final darker = math.min(a, b);
  return (lighter + 0.05) / (darker + 0.05);
}

/// What a translucent chalk colour actually looks like once it is on the board.
///
/// This uses the framework's own [Color.alphaBlend] rather than mixing the
/// channels by hand. The first version of this helper read `Color.r/.g/.b`, and
/// on this SDK those are *premultiplied* — so alpha got applied twice and every
/// translucent colour measured around 1.4:1 instead of its real ~5.8:1. The
/// numbers below are only trustworthy because the blending is done in one place
/// the framework owns.
Color _composite(Color foreground, Color background) =>
    Color.alphaBlend(foreground, background);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the palette matches the approved hexes', () {
    for (final entry in _boards.entries) {
      test('${entry.key} board', () {
        final palette = ChalkPalette.of(ChalkBoard.values.firstWhere(
          (ChalkBoard skin) => skin.name == entry.key,
        ));
        expect(palette.board, Color(entry.value['board']!));
        expect(palette.chalk, Color(entry.value['chalk']!));
        expect(palette.yellow, Color(entry.value['yellow']!));
        expect(palette.pink, Color(entry.value['pink']!));
        expect(palette.blue, Color(entry.value['blue']!));
        expect(palette.green, Color(entry.value['green']!));
      });
    }
  });

  group('every chalk colour is readable on every board', () {
    for (final skin in ChalkBoard.values) {
      final palette = ChalkPalette.of(skin);
      final expected = _boards[skin.name]!;

      test('${skin.name}: primary chalk clears AAA', () {
        expect(_contrast(palette.chalk, palette.board), greaterThanOrEqualTo(7));
      });

      test('${skin.name}: all four signal colours clear AA at 12px', () {
        for (final name in <String>['yellow', 'pink', 'blue', 'green']) {
          final ratio = _contrast(Color(expected[name]!), palette.board);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason: '$name on ${skin.name} measured $ratio',
          );
        }
      });

      test('${skin.name}: secondary text clears AA once composited', () {
        final dim = _composite(palette.chalkDim, palette.board);
        final ratio = _contrast(dim, palette.board);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: 'measured $ratio');
      });

      test('${skin.name}: hairline stays furniture, not text', () {
        final hair = _composite(palette.hairline, palette.board);
        expect(_contrast(hair, palette.board), lessThan(3));
      });
    }

  test('a shared chalkDim is set by the weakest board, not the flattering one', () {
    // One alpha serves all three skins, so it has to be chosen against whichever
    // board gives chalk the least help. Half-strength chalk measures 4.31:1 on
    // green and on slate — under AA for body text — but 4.75:1 on the near-black
    // night board, which passes. That is the trap this test exists to close:
    // night flatters every colour, so "we checked contrast" is not the same as
    // "we checked the board the user actually has". If someone simplifies 62%
    // back to 50%, green and slate fail here rather than in a sunlit lab.
    double worst(double Function(ChalkPalette) measure) => ChalkBoard.values
        .map((ChalkBoard skin) => measure(ChalkPalette.of(skin)))
        .reduce((double a, double b) => a < b ? a : b);

    final atFifty = worst(
      (ChalkPalette palette) => _contrast(
        _composite(palette.chalk.withValues(alpha: .5), palette.board),
        palette.board,
      ),
    );
    expect(atFifty, lessThan(4.5), reason: 'the weakest board at 50% measured $atFifty');

    final atChalkDim = worst(
      (ChalkPalette palette) =>
          _contrast(_composite(palette.chalkDim, palette.board), palette.board),
    );
    expect(
      atChalkDim,
      greaterThanOrEqualTo(5.5),
      reason: 'chalkDim on its worst board measured only $atChalkDim',
    );
  });
});

  group('stock states', () {
    test('a fine item is drawn in plain chalk, not a colour', () {
      // Silence is the default state on a board: nothing gets highlighted just
      // because it is healthy.
      final palette = ChalkPalette.of(ChalkBoard.green);
      expect(palette.forState(StockSignal.fine), palette.chalk);
      expect(palette.forState(StockSignal.order), palette.yellow);
      expect(palette.forState(StockSignal.empty), palette.pink);
    });
  });

  group('marker mode', () {
    test('drops the grain and the second chalk pass', () {
      final normal = ChalkPalette.of(ChalkBoard.green);
      final marker = ChalkPalette.of(ChalkBoard.green, markerMode: true);
      expect(normal.grainOpacity, greaterThan(0));
      expect(marker.grainOpacity, 0);
      expect(normal.strokePasses, 2);
      expect(marker.strokePasses, 1);
      expect(marker.strokePrimary, marker.strokeSecondary);
    });

    test('lifts the smallest text size', () {
      final marker = ChalkPalette.of(ChalkBoard.green, markerMode: true);
      expect(ChalkType.resolved(marker, 12), ChalkType.minimumFloor);
      final normal = ChalkPalette.of(ChalkBoard.green);
      expect(ChalkType.resolved(normal, 12), 12);
    });
  });

  group('the Aurora bridge', () {
    test('maps all twelve legacy slots so old screens survive the switch', () {
      final chalk = ChalkPalette.of(ChalkBoard.green);
      final lab = chalk.toLabPalette();
      expect(lab, isA<LabPalette>());
      expect(lab.bone, chalk.board);
      expect(lab.card, chalk.boardDeep);
      expect(lab.ink, chalk.chalk);
      expect(lab.clay, chalk.yellow);
      expect(lab.berry, chalk.pink);
      // Nothing may come back as the transparent default, which is what a
      // missed slot looks like.
      for (final colour in <Color>[
        lab.bone,
        lab.card,
        lab.ink,
        lab.soft,
        lab.hair,
        lab.sage,
        lab.clay,
        lab.berry,
        lab.violet,
        lab.cyan,
        lab.pink,
        lab.amber,
      ]) {
        expect(colour.a, greaterThan(0));
      }
    });
  });

  group('theme data', () {
    test('supplies both palettes and never a light surface', () {
      final theme = ChalkTheme.dark();
      expect(theme.extension<ChalkPalette>(), isNotNull);
      expect(theme.extension<LabPalette>(), isNotNull);
      expect(theme.brightness, Brightness.dark);
      expect(theme.scaffoldBackgroundColor, Colors.transparent);
      // Chalkboards have no light mode. Both slots are the dark theme so the
      // OS switch cannot flash a pale page for a frame.
      expect(ChalkTheme.dark(skin: ChalkBoard.night).canvasColor, isNot(Colors.white));
    });

    test('the body text theme is written in the chalk faces', () {
      final theme = ChalkTheme.dark();
      expect(theme.textTheme.bodyLarge!.fontFamily, ChalkFont.written);
      expect(theme.textTheme.headlineMedium!.fontFamily, ChalkFont.hand);
      expect(
        theme.textTheme.bodyLarge!.fontFamilyFallback,
        contains(ChalkFont.notation),
      );
    });

    test('marker mode raises the micro size to the floor', () {
      final marker = ChalkTheme.dark(markerMode: true);
      expect(marker.textTheme.bodySmall!.fontSize, greaterThanOrEqualTo(13));
    });

    test('no rounded surfaces anywhere: frames are drawn, not styled', () {
      final theme = ChalkTheme.dark();
      expect(theme.cardTheme.shape, isNotNull);
      expect(
        (theme.cardTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.zero,
      );
      expect(
        (theme.dialogTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.zero,
      );
      expect(
        (theme.bottomSheetTheme.shape! as RoundedRectangleBorder).borderRadius,
        BorderRadius.zero,
      );
    });
  });

  group('assets', () {
    test('the chalk fonts and the dust tile are bundled', () {
      // A missing font fails silently at runtime by falling back to the system
      // face, which would leave the whole design looking like plain Roboto.
      for (final path in <String>[
        'assets/fonts/Caveat.ttf',
        'assets/fonts/ArchitectsDaughter.ttf',
        'assets/fonts/JetBrainsMono-Variable.ttf',
        'assets/images/chalk_grain.png',
      ]) {
        expect(File(path).existsSync(), isTrue, reason: '$path is missing');
      }
    });

    test('every bundled font ships its OFL licence', () {
      for (final path in <String>[
        'assets/fonts/OFL-Caveat.txt',
        'assets/fonts/OFL-ArchitectsDaughter.txt',
      ]) {
        expect(File(path).existsSync(), isTrue, reason: '$path is missing');
        expect(File(path).readAsStringSync().toUpperCase(), contains('OPEN FONT LICENSE'));
      }
    });

    test('pubspec declares the chalk families', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('family: Caveat'));
      expect(pubspec, contains('family: ArchitectsDaughter'));
      expect(pubspec, contains('assets/fonts/Caveat.ttf'));
    });

    test('the dust tile is a real PNG and not a stub', () {
      final bytes = File('assets/images/chalk_grain.png').readAsBytesSync();
      expect(bytes.sublist(1, 4), <int>[0x50, 0x4E, 0x47]);
      expect(bytes.lengthInBytes, greaterThan(1000));
    });
  });
}
