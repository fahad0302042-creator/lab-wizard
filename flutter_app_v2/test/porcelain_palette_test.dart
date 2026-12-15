import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';

/// Porcelain is the palette picked from the HTML prototype
/// (`design_preview/fluid-motion.html`). These hexes are copied here on purpose
/// instead of read back from [LabPalette]: changing a colour has to be a
/// deliberate act that edits this file too, and every value below is then run
/// through the contrast checks — not just the one that changed.
const _light = <String, int>{
  'bone': 0xFFE8EFED,
  'card': 0xFFFAFCFB,
  'ink': 0xFF16211F,
  'soft': 0xFF5A6C65,
  'hair': 0xFFD2DDDB,
  'sage': 0xFF2A7460,
  'clay': 0xFF8E5B22,
  'berry': 0xFFAE3F4E,
};

const _dark = <String, int>{
  'bone': 0xFF0E1615,
  'card': 0xFF162020,
  'ink': 0xFFE5EFEC,
  'soft': 0xFF829691,
  'hair': 0xFF253230,
  'sage': 0xFF5FB89D,
  'clay': 0xFFD6A25F,
  'berry': 0xFFDE7C88,
};

/// WCAG 2.1 relative luminance for an opaque 0xAARRGGBB value.
double _luminance(int argb) {
  double channel(int value) {
    final v = value / 255;
    if (v <= 0.04045) return v / 12.92;
    return math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * channel((argb >> 16) & 0xFF) +
      0.7152 * channel((argb >> 8) & 0xFF) +
      0.0722 * channel(argb & 0xFF);
}

/// WCAG contrast ratio between two opaque colours, 1.0 (identical) to 21.0.
double _contrast(int foreground, int background) {
  final a = _luminance(foreground);
  final b = _luminance(background);
  final lighter = math.max(a, b);
  final darker = math.min(a, b);
  return (lighter + 0.05) / (darker + 0.05);
}

Color _color(int argb) => Color(argb);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('porcelain palette', () {
    test('the daylight face matches the approved hexes', () {
      final p = LabPalette.porcelainLight;
      expect(p.bone, _color(_light['bone']!));
      expect(p.card, _color(_light['card']!));
      expect(p.ink, _color(_light['ink']!));
      expect(p.soft, _color(_light['soft']!));
      expect(p.hair, _color(_light['hair']!));
      expect(p.sage, _color(_light['sage']!));
      expect(p.clay, _color(_light['clay']!));
      expect(p.berry, _color(_light['berry']!));
    });

    test('the dark face matches the approved hexes', () {
      final p = LabPalette.porcelainDark;
      expect(p.bone, _color(_dark['bone']!));
      expect(p.card, _color(_dark['card']!));
      expect(p.ink, _color(_dark['ink']!));
      expect(p.soft, _color(_dark['soft']!));
      expect(p.hair, _color(_dark['hair']!));
      expect(p.sage, _color(_dark['sage']!));
      expect(p.clay, _color(_dark['clay']!));
      expect(p.berry, _color(_dark['berry']!));
    });

    test('the app runs on porcelain', () {
      expect(LabPalette.light, same(LabPalette.porcelainLight));
      expect(LabPalette.dark, same(LabPalette.porcelainDark));
      expect(LabPalette.light.bone, isNot(LabPalette.dark.bone));
      expect(LabTheme.light().extension<LabPalette>(), same(LabPalette.light));
      expect(LabTheme.dark().extension<LabPalette>(), same(LabPalette.dark));
    });

    for (final face in {'daylight': _light, 'dark': _dark}.entries) {
      test('${face.key}: every text colour clears WCAG AA on both surfaces', () {
        // A ten-pixel flag word sits on a row and, on the dashboard, directly
        // on the page, so each foreground has to survive both backdrops.
        for (final foreground in ['ink', 'soft', 'sage', 'clay', 'berry']) {
          for (final surface in ['card', 'bone']) {
            final ratio = _contrast(
              face.value[foreground]!,
              face.value[surface]!,
            );
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  '${face.key}: $foreground on $surface is only '
                  '${ratio.toStringAsFixed(2)}:1',
            );
          }
        }
      });
    }

    test('ink outranks every accent so meaning never fights body text', () {
      final ink = _contrast(_light['ink']!, _light['card']!);
      for (final accent in ['sage', 'clay', 'berry']) {
        expect(
          ink,
          greaterThan(_contrast(_light[accent]!, _light['card']!)),
          reason: 'body ink should be the strongest thing on a row',
        );
      }
    });

    test('a state always resolves to its own accent', () {
      final p = LabPalette.porcelainLight;
      expect(p.forState(StockSignal.fine), p.sage);
      expect(p.forState(StockSignal.order), p.clay);
      expect(p.forState(StockSignal.empty), p.berry);
      expect(
        p.forState(StockSignal.order),
        isNot(p.forState(StockSignal.empty)),
      );
    });

    test('a wash is the state colour at background strength', () {
      // 7%: strong enough to spot a problem by sweeping a thumb down the list,
      // weak enough that the row still reads as paper rather than a highlight.
      final p = LabPalette.porcelainLight;
      final wash = p.wash(p.sage);
      expect(wash.a, closeTo(0.07, 0.001));
      expect(wash.r, closeTo(p.sage.r, 0.001));
      expect(wash.g, closeTo(p.sage.g, 0.001));
      expect(wash.b, closeTo(p.sage.b, 0.001));
    });

    test('lerp slides between the two faces and never leaves the palette', () {
      final p = LabPalette.porcelainLight;
      final d = LabPalette.porcelainDark;
      expect(p.lerp(d, 0), p);
      expect(p.lerp(d, 1), d);
      final middle = p.lerp(d, 0.5);
      expect(middle.bone, Color.lerp(p.bone, d.bone, 0.5));
      expect(middle.ink, Color.lerp(p.ink, d.ink, 0.5));
      expect(p.lerp(null, 0.5), p);
    });
  });
}
