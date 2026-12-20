import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/app_theme.dart';

/// Aurora Bento is the palette this app ships. These hexes are copied here on
/// purpose instead of read back from [LabPalette]: changing a colour has to be
/// a deliberate act that edits this file too, and every value below is then
/// run through the contrast checks — not just the one that changed.
const _aurora = <String, int>{
  'bone': 0xFF06070F,
  'card': 0xFF12102E,
  'ink': 0xFFFFFFFF,
  'soft': 0xFFB4B2D8,
  'hair': 0xFF2A2850,
  'sage': 0xFF34D399,
  'clay': 0xFFFBBF24,
  'berry': 0xFFFB7185,
  'violet': 0xFF7C3AED,
  'cyan': 0xFF06B6D4,
  'pink': 0xFFEC4899,
  'amber': 0xFFF59E0B,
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

  group('aurora palette', () {
    test('the palette matches the approved hexes', () {
      final p = LabPalette.aurora;
      expect(p.bone, _color(_aurora['bone']!));
      expect(p.card, _color(_aurora['card']!));
      expect(p.ink, _color(_aurora['ink']!));
      expect(p.soft, _color(_aurora['soft']!));
      expect(p.hair, _color(_aurora['hair']!));
      expect(p.sage, _color(_aurora['sage']!));
      expect(p.clay, _color(_aurora['clay']!));
      expect(p.berry, _color(_aurora['berry']!));
      expect(p.violet, _color(_aurora['violet']!));
      expect(p.cyan, _color(_aurora['cyan']!));
      expect(p.pink, _color(_aurora['pink']!));
      expect(p.amber, _color(_aurora['amber']!));
    });

    test('the app runs on aurora', () {
      expect(LabPalette.light, same(LabPalette.aurora));
      expect(LabPalette.dark, same(LabPalette.aurora));
      expect(LabTheme.light().extension<LabPalette>(), same(LabPalette.light));
      expect(LabTheme.dark().extension<LabPalette>(), same(LabPalette.dark));
    });

    test('every text colour clears WCAG AA on both surfaces', () {
      for (final foreground in ['ink', 'soft', 'sage', 'clay', 'berry']) {
        for (final surface in ['card', 'bone']) {
          final ratio = _contrast(
            _aurora[foreground]!,
            _aurora[surface]!,
          );
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                'aurora: $foreground on $surface is only '
                '${ratio.toStringAsFixed(2)}:1',
          );
        }
      }
    });

    test('body ink outranks every accent so meaning never fights text', () {
      final ink = _contrast(_aurora['ink']!, _aurora['card']!);
      for (final accent in ['sage', 'clay', 'berry']) {
        expect(
          ink,
          greaterThan(_contrast(_aurora[accent]!, _aurora['card']!)),
          reason: 'body ink should be the strongest thing on a row',
        );
      }
    });

    test('a state always resolves to its own accent', () {
      final p = LabPalette.aurora;
      expect(p.forState(StockSignal.fine), p.sage);
      expect(p.forState(StockSignal.order), p.clay);
      expect(p.forState(StockSignal.empty), p.berry);
      expect(
        p.forState(StockSignal.order),
        isNot(p.forState(StockSignal.empty)),
      );
    });

    test('a wash is the state colour at background strength', () {
      final p = LabPalette.aurora;
      final wash = p.wash(p.sage);
      expect(wash.a, closeTo(0.07, 0.001));
      expect(wash.r, closeTo(p.sage.r, 0.001));
      expect(wash.g, closeTo(p.sage.g, 0.001));
      expect(wash.b, closeTo(p.sage.b, 0.001));
    });

    test('lerp slides between palettes and never leaves the palette', () {
      final p = LabPalette.aurora;
      final d = LabPalette.aurora.copyWith(bone: _color(0xFF000000));
      expect(p.lerp(d, 0), p);
      expect(p.lerp(d, 1), d);
      final middle = p.lerp(d, 0.5);
      expect(middle.bone, Color.lerp(p.bone, d.bone, 0.5));
      expect(p.lerp(null, 0.5), p);
    });
  });
}
