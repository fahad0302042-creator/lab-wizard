import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';

/// Turns a scanned label into an item.
///
/// Pure, and deliberately identical in meaning to the rule the old scanner used:
/// apparatus labels carry the row id (`labwizard:apparatus:<id>`), chemical
/// labels carry the qr code, optionally prefixed, and a bare string is treated
/// as a chemical qr code. Anything unmatched returns null rather than a guess —
/// pointing the camera at the wrong bottle must never open the right one.
ItemView? matchScannedCode(
  String raw, {
  required List<Chemical> chemicals,
  required List<Apparatus> apparatus,
}) {
  if (raw.isEmpty) return null;

  const apparatusPrefix = 'labwizard:apparatus:';
  const chemicalPrefix = 'labwizard:chemical:';

  if (raw.startsWith(apparatusPrefix)) {
    final wanted = raw.substring(apparatusPrefix.length);
    for (final item in apparatus) {
      if (item.id == wanted) return ItemView.fromApparatus(item);
    }
    return null;
  }

  final code = raw.startsWith(chemicalPrefix)
      ? raw.substring(chemicalPrefix.length)
      : raw;
  for (final item in chemicals) {
    if (item.qrCode == code) return ItemView.fromChemical(item);
  }
  return null;
}
