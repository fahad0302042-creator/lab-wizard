import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/features/glass/glass_scan_match.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

Chemical _chemical({String id = 'chem-1', String qrCode = 'LW-77'}) => Chemical(
  id: id,
  name: 'Hydrochloric acid',
  formula: 'HCl',
  unit: 'mL',
  quantity: 450,
  initialQuantity: 500,
  lowStockThreshold: 100,
  notes: '',
  qrCode: qrCode,
  createdAt: DateTime(2026, 1, 1),
);

Apparatus _apparatus({String id = 'app-1'}) => Apparatus(
  id: id,
  name: 'Beaker 250 mL',
  category: 'glassware',
  quantity: 11,
  initialQuantity: 24,
  lowStockThreshold: 4,
  notes: '',
  createdAt: DateTime(2026, 1, 1),
);

void main() {
  final chemicals = [_chemical()];
  final apparatus = [_apparatus()];

  group('labels that match', () {
    test('a chemical qr code, prefixed or bare', () {
      final prefixed = matchScannedCode(
        'labwizard:chemical:LW-77',
        chemicals: chemicals,
        apparatus: apparatus,
      );
      final bare = matchScannedCode(
        'LW-77',
        chemicals: chemicals,
        apparatus: apparatus,
      );
      expect(prefixed?.id, 'chem-1');
      expect(prefixed?.kind, ItemKind.chemical);
      expect(bare?.id, 'chem-1');
    });

    test('an apparatus label carries the row id', () {
      final match = matchScannedCode(
        'labwizard:apparatus:app-1',
        chemicals: chemicals,
        apparatus: apparatus,
      );
      expect(match?.id, 'app-1');
      expect(match?.kind, ItemKind.apparatus);
      expect(match?.unit, 'pcs');
    });
  });

  group('labels that must not match', () {
    test('an empty read is nothing, not the first item', () {
      expect(
        matchScannedCode('', chemicals: chemicals, apparatus: apparatus),
        isNull,
      );
    });

    test('an unknown code is nothing', () {
      expect(
        matchScannedCode(
          'labwizard:chemical:NOT-A-CODE',
          chemicals: chemicals,
          apparatus: apparatus,
        ),
        isNull,
      );
    });

    test('an apparatus id is not looked up on the chemical shelf', () {
      // The two tables have separate id spaces; crossing them would open the
      // wrong bottle when a person points at a beaker.
      final match = matchScannedCode(
        'app-1',
        chemicals: [_chemical(id: 'app-1', qrCode: 'other')],
        apparatus: apparatus,
      );
      expect(match, isNull);
    });

    test('a missing apparatus row is nothing', () {
      expect(
        matchScannedCode(
          'labwizard:apparatus:gone',
          chemicals: chemicals,
          apparatus: apparatus,
        ),
        isNull,
      );
    });

    test('an empty shelf answers nothing instead of throwing', () {
      expect(
        matchScannedCode(
          'LW-77',
          chemicals: const [],
          apparatus: const [],
        ),
        isNull,
      );
    });
  });
}
