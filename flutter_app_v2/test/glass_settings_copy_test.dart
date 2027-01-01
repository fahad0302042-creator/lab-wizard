import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/app/providers.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/settings/presentation/inventory_csv.dart';
import 'package:lab_wizard_v2/features/settings/presentation/sync_summary.dart';

InventoryState _state() => InventoryState(
  chemicals: [
    Chemical(
      id: 'hcl',
      name: 'Hydrochloric acid',
      formula: 'HCl',
      unit: 'mL',
      quantity: 450,
      initialQuantity: 500,
      lowStockThreshold: 100,
      notes: 'fume hood, "strong"',
      qrCode: 'LW-1',
      createdAt: DateTime(2026),
    ),
  ],
  apparatus: [
    Apparatus(
      id: 'beaker',
      name: 'Beaker, 250 mL',
      category: 'glassware',
      quantity: 5,
      initialQuantity: 6,
      lowStockThreshold: 2,
      notes: '=HYPERLINK("x")',
      createdAt: DateTime(2026),
    ),
  ],
  logs: [
    ConsumptionLog(
      id: 'l1',
      itemId: 'hcl',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: 25,
      note: 'titration',
      loggedAt: DateTime(2026, 3, 4, 11),
      createdAt: DateTime(2026, 3, 4, 11),
    ),
    ConsumptionLog(
      id: 'l2',
      itemId: 'gone',
      itemType: ItemKind.apparatus,
      action: InventoryAction.breakage,
      amount: 1,
      note: '',
      loggedAt: DateTime(2026, 3, 5, 9),
      createdAt: DateTime(2026, 3, 5, 9),
    ),
  ],
);

void main() {
  group('outbox wording', () {
    test('an empty outbox says uploaded, and mentions the local copy', () {
      final text = syncSummary(0, 0);
      expect(text, contains('Everything is uploaded'));
      expect(text, contains('private copy'));
    });

    test('waiting work is described as waiting, with the right plural', () {
      expect(syncSummary(1, 0), startsWith('1 change is still waiting'));
      expect(syncSummary(3, 0), startsWith('3 changes are still waiting'));
    });

    test('refused work never reads as uploading, and wins over pending', () {
      // A stuck op is not in pending, so the refused sentence must take over
      // rather than being appended to an "uploading" one.
      final text = syncSummary(2, 3);
      expect(text, startsWith('3 changes have been refused'));
      expect(text, isNot(contains('waiting to upload')));
      expect(text, contains('original is kept queued'));
    });

    test('one refused change is singular', () {
      expect(syncSummary(0, 1), startsWith('1 change has been refused'));
    });
  });

  group('csv escaping', () {
    test('plain values are quoted', () {
      expect(csvCell('mL'), '"mL"');
    });

    test('a quote inside a value is doubled, not dropped', () {
      expect(csvCell('a "b" c'), '"a ""b"" c"');
    });

    test('a leading formula operator cannot run in a spreadsheet', () {
      for (final raw in ['=1+1', '+1', '-1', '@x']) {
        expect(csvCell(raw), startsWith('"\''));
      }
    });

    test('an operator after the first character is left alone', () {
      expect(csvCell('pH=7'), '"pH=7"');
    });
  });

  group('csv shape', () {
    test('a row per item, then a blank line, then history', () {
      final rows = inventoryCsvRows(_state());
      expect(rows.first.first, 'type');
      expect(rows[1][0], 'chemical');
      expect(rows[1][1], 'Hydrochloric acid');
      expect(rows[2][0], 'apparatus');
      // The blank row keeps the two tables apart in a spreadsheet that does not
      // understand sections.
      expect(rows[3], isEmpty);
      expect(rows[4].first, 'date');
      expect(rows.length, 7);
    });

    test('history names its item, including one that has been deleted', () {
      final rows = inventoryCsvRows(_state());
      expect(rows[5][1], 'Hydrochloric acid');
      expect(rows[6][1], 'Removed item');
    });

    test('the whole file is one string with a line per row', () {
      final text = csvText(inventoryCsvRows(_state()));
      expect(text.split('\n').length, 7);
      // A comma inside a name stays inside one cell.
      expect(text, contains('"Beaker, 250 mL"'));
      // A note that looks like a formula is neutered, quotes and all.
      expect(text, contains('"\'=HYPERLINK(""x"")"'));
    });
  });
}
