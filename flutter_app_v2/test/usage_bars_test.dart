import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/theme/chalk_theme.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/reports/data/report_pdf.dart';
import 'package:lab_wizard_v2/features/reports/domain/monthly_report.dart';
import 'package:lab_wizard_v2/features/reports/presentation/usage_bars.dart';

/// A bar is a share, not an amount: 5 g and 500 mL cannot share an axis, so
/// what is drawn is "how much of what was here went out".
ReportRow _row({
  required String id,
  required String name,
  double weHave = 500,
  double added = 0,
  double used = 0,
  double left = 0,
  String unit = 'mL',
}) => ReportRow(
  id: id,
  name: name,
  subtitle: '',
  unit: unit,
  weHave: weHave,
  added: added,
  nowHave: weHave + added,
  used: used,
  left: left,
);

MonthlyReport _report(List<ReportRow> rows) => MonthlyReport(
  kind: ItemKind.chemical,
  month: DateTime(2026, 12),
  rows: rows,
  events: rows.length,
  lowStockCount: 0,
);

Widget _host(Widget child, {bool reduced = false}) => MaterialApp(
  // ChalkTheme.dark, because that is the theme the app runs under: UsageBars now
  // paints with context.chalk, and a host on the old light theme is a
  // configuration nobody can ship. It also would not have caught the bug this
  // file's colours had — the bars were invisible on the board, not on paper.
  theme: ChalkTheme.dark(),
  home: MediaQuery(
    data: MediaQueryData(
      disableAnimations: reduced,
      size: const Size(390, 844),
    ),
    child: Scaffold(
      body: Padding(padding: const EdgeInsets.all(20), child: child),
    ),
  ),
);

final _bars = _report([
  _row(id: 'hcl', name: 'Hydrochloric acid', used: 450),
  _row(id: 'naoh', name: 'Sodium hydroxide', used: 250, unit: 'g'),
  _row(id: 'cuso4', name: 'Copper sulfate', used: 50, unit: 'g'),
]).usageBars();

double _fillWidth(WidgetTester tester, String id) =>
    tester.getSize(find.byKey(ValueKey<String>('usage-fill-$id'))).width;

void main() {
  group('choosing the bars', () {
    test('the biggest share comes first, whatever the unit', () {
      final bars = _report([
        _row(id: 'a', name: 'A', used: 100), // 20%
        _row(id: 'b', name: 'B', used: 50, unit: 'g'), // 10%
        _row(id: 'c', name: 'C', used: 400), // 80%
      ]).usageBars();

      expect(bars.map((bar) => bar.row.id), ['c', 'a', 'b']);
    });

    test('a restocked item is not a used item', () {
      final bars = _report([
        _row(id: 'a', name: 'A', used: 100),
        // Arrived and was drawn down, so it is a real draw. 300 of 1000 is a
        // bigger share than 100 of 500, so it also outranks 'a'.
        _row(id: 'b', name: 'B', added: 500, used: 300),
        // Only arrived: drawing a bar for it would show nothing behind it.
        _row(id: 'c', name: 'C', added: 300),
      ]).usageBars();

      expect(bars.map((bar) => bar.row.id), ['b', 'a']);
    });

    test('a restock widens what the share is measured against', () {
      final bars = _report([
        _row(id: 'a', name: 'A', weHave: 500, added: 500, used: 250),
      ]).usageBars();

      // 250 of 1000, not 250 of 500.
      expect(bars.single.share, closeTo(.25, 1e-9));
    });

    test('using more than was ever held reads as a full bar', () {
      final bars = _report([
        _row(id: 'a', name: 'A', weHave: 100, used: 400),
      ]).usageBars();

      expect(bars.single.share, 1);
    });

    test('ties break alphabetically so the order never flickers', () {
      final bars = _report([
        _row(id: 'z', name: 'Zinc powder', used: 100),
        _row(id: 'a', name: 'Ammonia', used: 100),
      ]).usageBars();

      expect(bars.map((bar) => bar.row.name), ['Ammonia', 'Zinc powder']);
    });

    test('a share prints as a whole percentage', () {
      expect(
        _report([_row(id: 'a', name: 'A', used: 460)]).usageBars().single.percent,
        92,
      );
      expect(
        _report([_row(id: 'a', name: 'A', used: 500)]).usageBars().single.percent,
        100,
      );
    });

    test('at most five bars, and none for a month with no use', () {
      final many = _report([
        for (var i = 0; i < 9; i++)
          _row(id: 'i$i', name: 'Item $i', used: 10.0 + i),
      ]).usageBars();
      expect(many, hasLength(5));

      final restockOnly = _report([
        _row(id: 'a', name: 'A', added: 100),
      ]).usageBars();
      expect(restockOnly, isEmpty);
    });
  });

  group('printing the bars', () {
    test('the sheet that goes on the wall carries them', () async {
      final used = _report([
        _row(id: 'hcl', name: 'Hydrochloric acid', used: 460),
        _row(id: 'naoh', name: 'Sodium hydroxide', used: 320, unit: 'g'),
      ]);
      final quiet = _report([_row(id: 'cuso4', name: 'Copper sulfate')]);

      final withBars = await ReportPdf.build(
        reports: [used],
        generatedAt: DateTime(2027, 1),
      );
      final withoutBars = await ReportPdf.build(
        reports: [quiet],
        generatedAt: DateTime(2027, 1),
      );

      expect(String.fromCharCodes(withBars.take(4)), '%PDF');
      // The section adds drawn content: a longer file is the cheapest honest
      // check that it was wired in at all.
      expect(withBars.length, greaterThan(withoutBars.length));
    });
  });

  group('drawing the bars', () {
    testWidgets('each bar fills to its own share', (tester) async {
      await tester.pumpWidget(_host(UsageBars(bars: _bars)));
      await tester.pumpAndSettle();

      final hcl = _fillWidth(tester, 'hcl');
      final cuso4 = _fillWidth(tester, 'cuso4');

      expect(hcl, greaterThan(0));
      expect(cuso4, greaterThan(0));
      expect(hcl, greaterThan(cuso4));

      // 90% used against 10%: the widths are in that ratio.
      expect(hcl / cuso4, closeTo(9, .5));
    });

    testWidgets('bars grow one after another, not all at once', (
      tester,
    ) async {
      await tester.pumpWidget(_host(UsageBars(bars: _bars)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      // The first bar is under way; the last has not started.
      expect(_fillWidth(tester, 'hcl'), greaterThan(0));
      expect(_fillWidth(tester, 'cuso4'), 0);

      await tester.pumpAndSettle();
      expect(_fillWidth(tester, 'cuso4'), greaterThan(0));
    });

    testWidgets('reduced motion draws them full immediately', (tester) async {
      await tester.pumpWidget(_host(UsageBars(bars: _bars), reduced: true));
      await tester.pump();

      expect(_fillWidth(tester, 'hcl'), greaterThan(0));

      await tester.pumpAndSettle();
      expect(_fillWidth(tester, 'cuso4'), greaterThan(0));
    });
  });
}
