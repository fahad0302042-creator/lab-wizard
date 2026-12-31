import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Loads the app's real typefaces into the test engine.
///
/// `flutter test` ships no fonts. A glyph for which the engine has no face is
/// drawn as a filled box in the text colour — which looks fine to an assertion
/// that only asks whether a widget exists, and is actively misleading to anything
/// that looks at pixels: a 48pt "1" becomes a solid white square covering its own
/// box, so a legibility test sees "no contrast here" and reports a word it cannot
/// see. This function is the difference between a render that can be judged and a
/// wall of rectangles.
///
/// Every test that looks at pixels needs this, and they need the *same* list: a
/// face loaded in one file and not another means the two disagree about what the
/// screen looks like, and the disagreement shows up as a render nobody can explain.
Future<void> loadAppFonts() async {
  final outfit = FontLoader('Outfit')
    ..addFont(rootBundle.load('assets/fonts/Outfit-Variable.ttf'));
  final mono = FontLoader('JetBrainsMono')
    ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Variable.ttf'));
  // The two handwritten faces. Without these the board renders as a row of boxes,
  // which is the one outcome that would make the whole golden set useless for
  // judging this design — the handwriting is the design.
  final hand = FontLoader('Caveat')
    ..addFont(rootBundle.load('assets/fonts/Caveat.ttf'));
  final written = FontLoader('ArchitectsDaughter')
    ..addFont(rootBundle.load('assets/fonts/ArchitectsDaughter.ttf'));
  await Future.wait([
    outfit.load(),
    mono.load(),
    hand.load(),
    written.load(),
  ]);
}
