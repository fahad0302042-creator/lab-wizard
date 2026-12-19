import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:printing/printing.dart';

import '../../../app/providers.dart';
import '../../../core/error_text.dart';
import '../../../core/motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../inventory/domain/models.dart';
import '../data/closed_months.dart';
import '../data/report_pdf.dart';
import '../data/report_organization.dart';
import '../domain/monthly_report.dart';
import 'usage_bars.dart';

/// The monthly sheet, on screen and on paper.
///
/// What is drawn here is what the PDF contains — the same rows, the same
/// columns, the same order — so nobody has to wonder whether the printout
/// matches what they were looking at.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

enum _PdfScope { both, chemicals, apparatus }

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  ItemKind _kind = ItemKind.chemical;
  bool _exporting = false;
  _PdfScope _pdfScope = _PdfScope.both;
  bool _logoBusy = true;
  Uint8List? _logo;
  String _organizationName = '';
  static const _logoKey = 'report_logo_png';

  @override
  void initState() {
    super.initState();
    _loadReportIdentity();
  }

  Future<void> _loadReportIdentity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_logoKey);
      final name = await ReportOrganization.load();
      if (!mounted) return;
      setState(() {
        _organizationName = name;
        _logo = saved == null ? null : base64Decode(saved);
      });
    } catch (_) {
      if (mounted) _logoMessage('Could not load the saved report details.');
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  void _logoMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editOrganization() async {
    final controller = TextEditingController(text: _organizationName);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Organization name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 100,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Name on reports',
            hintText: 'Your school, lab or organization',
            helperText: 'Leave blank for a generic report heading.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    setState(() => _logoBusy = true);
    try {
      final name = await ReportOrganization.save(result);
      if (mounted) setState(() => _organizationName = name);
    } catch (_) {
      if (mounted) _logoMessage('Could not save the organization name.');
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _chooseLogo() async {
    setState(() => _logoBusy = true);
    try {
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 90,
      );
      if (image == null) return;
      if (await image.length() > 10 * 1024 * 1024) {
        throw StateError('Image is too large');
      }
      final bytes = await image.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 512,
        allowUpscaling: false,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
          if (png == null) throw StateError('Could not read image');
          final logo = png.buffer.asUint8List();
          final prefs = await SharedPreferences.getInstance();
          if (!await prefs.setString(_logoKey, base64Encode(logo))) {
            throw StateError('Could not save logo');
          }
          if (mounted) setState(() => _logo = logo);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) {
        _logoMessage('Could not use that image. Please choose a valid image.');
      }
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  Future<void> _removeLogo() async {
    setState(() => _logoBusy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.remove(_logoKey)) throw StateError('Could not remove');
      if (mounted) setState(() => _logo = null);
    } catch (_) {
      if (mounted) _logoMessage('Could not remove the report logo.');
    } finally {
      if (mounted) setState(() => _logoBusy = false);
    }
  }

  /// Cards unless the reader asks for columns: six numbers do not fit a phone.
  bool _asCards = true;

  /// True once the reader is looking at this month: there is nothing to show
  /// for a month that has not happened yet, so the forward arrow stops here.
  bool get _atCurrentMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  void _shiftMonth(int delta) {
    if (delta > 0 && _atCurrentMonth) return;
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final state = ref.watch(inventoryProvider);
    final closed = ref.watch(closedMonthsProvider)[ClosedMonth.keyFor(_month)];
    // A closed month shows what was signed off, not a fresh calculation.
    final report = closed != null
        ? frozenReport(closed, _kind, _month)
        : buildMonthlyReport(
            kind: _kind,
            chemicals: state.chemicals,
            apparatus: state.apparatus,
            logs: state.logs,
            month: _month,
          );
    final usage = report.usageBars();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Reports',
                style: TextStyle(
                  fontSize: 28,
                  height: 1.05,
                  letterSpacing: -1.2,
                  fontWeight: FontWeight.w600,
                  color: lab.ink,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Previous month',
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(Icons.chevron_left, size: 22),
            ),
            Text(
              DateFormat('MMM yyyy').format(_month),
              style: context.figure.copyWith(fontSize: 14),
            ),
            IconButton(
              tooltip: _atCurrentMonth
                  ? 'This is the current month'
                  : 'Next month',
              onPressed: _atCurrentMonth ? null : () => _shiftMonth(1),
              icon: Icon(
                Icons.chevron_right,
                size: 22,
                color: _atCurrentMonth ? lab.hair : null,
              ),
            ),
          ],
        ),
        if (closed != null)
          _ClosedNote(
            closedAt: closed.closedAt,
            onReopen: () => _reopen(closed),
          ),
        const SizedBox(height: 12),
        _ShelfTabs(
          kind: _kind,
          onChanged: (kind) => setState(() => _kind = kind),
        ),
        const SizedBox(height: 14),
        _KpiStrip(report: report),
        if (usage.isNotEmpty) ...[
          const SizedBox(height: 20),
          UsageBars(bars: usage),
        ],
        const SizedBox(height: 16),
        if (report.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 34),
            child: Column(
              children: [
                Text(
                  'Nothing logged',
                  style: context.itemName.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 4),
                Text(
                  'No ${report.shelfName.toLowerCase()} were used or restocked '
                  'in ${report.periodLabel}.',
                  textAlign: TextAlign.center,
                  style: context.aside.copyWith(fontSize: 16),
                ),
              ],
            ),
          )
        else
          _ReportTable(
            report: report,
            asCards: _asCards,
            onToggle: () => setState(() => _asCards = !_asCards),
          ),
        const SizedBox(height: 18),
        if (!report.isEmpty)
          Text(report.footnote, style: context.aside.copyWith(fontSize: 15)),
        const SizedBox(height: 18),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.business_outlined),
          title: const Text('Organization name'),
          subtitle: Text(_organizationName.isEmpty
              ? 'Not set · saved on this device'
              : '$_organizationName · saved on this device'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _logoBusy || _exporting ? null : _editOrganization,
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: _logo == null
              ? const Icon(Icons.image_outlined)
              : Image.memory(_logo!, width: 48, height: 48, fit: BoxFit.contain),
          title: const Text('Report logo'),
          subtitle: Text(_logo == null
              ? 'Optional · saved on this device'
              : 'Added to PDF reports · saved on this device'),
          onTap: _logoBusy || _exporting ? null : _chooseLogo,
          trailing: _logo == null
              ? TextButton(
                  onPressed: _logoBusy || _exporting ? null : _chooseLogo,
                  child: const Text('Add'),
                )
              : PopupMenuButton<String>(
                  tooltip: 'Report logo options',
                  enabled: !_logoBusy && !_exporting,
                  onSelected: (value) {
                    if (value == 'change') {
                      _chooseLogo();
                    } else if (value == 'remove') {
                      _removeLogo();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'change', child: Text('Change logo')),
                    PopupMenuItem(value: 'remove', child: Text('Remove logo')),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        Text('INCLUDE IN PDF', style: context.label),
        Wrap(
          spacing: 8,
          children: [
            for (final scope in _PdfScope.values)
              ChoiceChip(
                label: Text(switch (scope) {
                  _PdfScope.both => 'Both shelves',
                  _PdfScope.chemicals => 'Chemicals',
                  _PdfScope.apparatus => 'Apparatus',
                }),
                selected: _pdfScope == scope,
                onSelected: _exporting
                    ? null
                    : (_) => setState(() => _pdfScope = scope),
              ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _exporting || _logoBusy ? null : () => _export(state),
          icon: _exporting
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.ios_share, size: 18),
          label: Text(_exporting ? 'Preparing…' : 'Preview report PDF'),
        ),
        const SizedBox(height: 8),
        Text(
          'Preview, print or share your selected shelves.',
          textAlign: TextAlign.center,
          style: context.aside.copyWith(fontSize: 14),
        ),
        const SizedBox(height: 16),
        if (closed == null && !report.isEmpty)
          OutlinedButton.icon(
            onPressed: () => _close(report, state),
            icon: const Icon(Icons.lock_outline, size: 17),
            label: const Text('Close this month'),
          ),
        if (closed == null && !report.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Closing keeps a copy of these numbers, so editing an old entry '
              'later cannot change this copy. It is saved only on this device; '
              'share a PDF to keep a copy elsewhere.',
              textAlign: TextAlign.center,
              style: context.aside.copyWith(fontSize: 14),
            ),
          ),
      ],
    );
  }

  Future<void> _close(MonthlyReport report, InventoryState state) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Close ${report.periodLabel}?'),
        content: const Text(
          'The numbers stop changing. You can reopen the month if something '
          'turns out to be wrong. This copy is saved only on this device, '
          'not shared with other devices. Share a PDF for safekeeping.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Close it'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final reports = [
      for (final kind in ItemKind.values)
        buildMonthlyReport(
          kind: kind,
          chemicals: state.chemicals,
          apparatus: state.apparatus,
          logs: state.logs,
          month: _month,
        ),
    ];
    try {
      await ref.read(closedMonthsProvider.notifier).close(reports, _month);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not save the closed report on this device.'),
      ));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${report.periodLabel} closed')),
    );
  }

  Future<void> _reopen(ClosedMonth closed) async {
    try {
      await ref.read(closedMonthsProvider.notifier).reopen(_month);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not reopen the report on this device.'),
      ));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${closed.monthKey} reopened')),
    );
  }

  Future<void> _export(InventoryState state) async {
    setState(() => _exporting = true);
    final month = _month;
    final scope = _pdfScope;
    try {
      final closed = await ref.read(closedMonthsProvider.notifier).closedFor(month);
      final reports = [
        for (final kind in ItemKind.values)
          if (scope == _PdfScope.both ||
              (scope == _PdfScope.chemicals && kind == ItemKind.chemical) ||
              (scope == _PdfScope.apparatus && kind == ItemKind.apparatus))
          if (closed != null)
            frozenReport(closed, kind, month)
          else
            buildMonthlyReport(
              kind: kind,
              chemicals: state.chemicals,
              apparatus: state.apparatus,
              logs: state.logs,
              month: month,
            ),
      ]..removeWhere((report) => report.isEmpty);

      if (reports.isEmpty) {
        final label = DateFormat('MMMM yyyy').format(month);
        throw StateError('Nothing to report for $label.');
      }

      final bytes = await ReportPdf.build(
        reports: reports,
        generatedAt: DateTime.now(),
        logoBytes: _logo,
        organizationName: _organizationName,
      );
      if (!mounted) return;
      final filename = 'lab-wizard-${DateFormat('yyyy-MM').format(month)}.pdf';
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Report preview')),
          body: PdfPreview(
            build: (_) async => bytes,
            pdfFileName: filename,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
          ),
        ),
      ));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(friendlyError(error))));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

class _ShelfTabs extends StatelessWidget {
  const _ShelfTabs({required this.kind, required this.onChanged});

  final ItemKind kind;
  final ValueChanged<ItemKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Row(
      children: [
        for (final value in ItemKind.values)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Semantics(
                button: true,
                selected: kind == value,
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => onChanged(value),
                  child: Container(
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: kind == value ? lab.ink : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: kind == value ? lab.ink : lab.hair,
                      ),
                    ),
                    child: Text(
                      value == ItemKind.chemical ? 'CHEMICALS' : 'APPARATUS',
                      style: context.label.copyWith(
                        fontSize: 10,
                        letterSpacing: 1.1,
                        color: kind == value ? lab.bone : lab.soft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.report});

  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Kpi(value: '${report.itemsConsumed}', label: 'items consumed'),
        const SizedBox(width: 8),
        _Kpi(value: '${report.events}', label: 'events'),
        const SizedBox(width: 8),
        _Kpi(
          value: '${report.lowStockCount}',
          label: 'low stock',
          warn: report.lowStockCount > 0,
        ),
      ],
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.value, required this.label, this.warn = false});

  final String value;
  final String label;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
        decoration: BoxDecoration(
          border: Border.all(color: lab.hair),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 24,
                height: 1,
                fontWeight: FontWeight.w600,
                letterSpacing: -1,
                color: warn ? lab.clay : lab.ink,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label.toUpperCase(),
              style: context.label.copyWith(
                fontSize: LabType.micro,
                letterSpacing: .9,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The month, as cards or as a table.
///
/// Cards are the default: six numeric columns will not fit a phone, and
/// squeezing them to nine pixels is how a report becomes unreadable. The table
/// scrolls sideways for anyone who wants the columns lined up, and the PDF
/// keeps the full column layout because paper has room.
class _ReportTable extends StatelessWidget {
  const _ReportTable({
    required this.report,
    required this.asCards,
    required this.onToggle,
  });

  final MonthlyReport report;
  final bool asCards;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              asCards ? 'BY ITEM' : 'TABLE',
              style: context.label.copyWith(fontSize: LabType.micro),
            ),
            const Spacer(),
            TextButton(
              onPressed: onToggle,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 34),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                asCards ? 'See as table' : 'See as cards',
                style: context.aside.copyWith(
                  fontSize: LabType.small,
                  color: lab.soft,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (asCards)
          for (var i = 0; i < report.rows.length; i++)
            ShelfRowIn(
              key: ValueKey<String>('card-${report.rows[i].id}'),
              index: i,
              child: _ReportCard(
                row: report.rows[i],
                showAdded: report.hasAdditions,
              ),
            )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: math.max(
                MediaQuery.sizeOf(context).width - 32,
                520,
              ),
              child: Column(
                children: [
                  _TableHead(showAdded: report.hasAdditions),
                  for (var i = 0; i < report.rows.length; i++)
                    ShelfRowIn(
                      key: ValueKey<String>('table-${report.rows[i].id}'),
                      index: i,
                      child: _ReportRowView(
                        row: report.rows[i],
                        showAdded: report.hasAdditions,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One item, written as the sum it is rather than as a row of columns.
class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.row, required this.showAdded});

  final ReportRow row;
  final bool showAdded;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final unit = row.unit;
    String quantity(double value) => '${formatQuantity(value)} $unit';
    final line = showAdded
        ? '${quantity(row.weHave)} + ${quantity(row.added)} '
              '= ${quantity(row.nowHave)}'
        : 'We have ${quantity(row.weHave)}';
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: lab.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(row.name, style: context.itemName),
              ),
              Text(
                quantity(row.left),
                style: context.figure.copyWith(
                  fontSize: LabType.small + 1,
                  color: row.left <= 0 ? lab.berry : lab.ink,
                ),
              ),
            ],
          ),
          if (row.subtitle.isNotEmpty)
            Text(row.subtitle, style: context.formula),
          const SizedBox(height: 6),
          Text(
            '$line − ${quantity(row.used)} used',
            style: context.aside.copyWith(
              fontSize: LabType.small + 1,
              color: lab.soft,
            ),
          ),
        ],
      ),
    );
  }
}

class _TableHead extends StatelessWidget {
  const _TableHead({required this.showAdded});

  final bool showAdded;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: lab.ink, width: 1.2)),
      ),
      child: Row(
        children: [
          const Expanded(flex: 4, child: _Head('NAME', alignLeft: true)),
          if (showAdded) ...[
            const Expanded(flex: 14, child: _Head('WE HAVE')),
            const Expanded(flex: 14, child: _Head('ADDED')),
            const Expanded(flex: 14, child: _Head('NOW')),
          ] else
            const Expanded(flex: 14, child: _Head('WE HAVE')),
          const Expanded(flex: 14, child: _Head('USED')),
          const Expanded(flex: 14, child: _Head('LEFT')),
        ],
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text, {this.alignLeft = false});

  final String text;
  final bool alignLeft;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: alignLeft ? TextAlign.left : TextAlign.right,
      style: context.label.copyWith(
        fontSize: LabType.micro,
        letterSpacing: .7,
      ),
    );
  }
}

class _ReportRowView extends StatelessWidget {
  const _ReportRowView({required this.row, required this.showAdded});

  final ReportRow row;
  final bool showAdded;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: lab.hair)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  style: context.itemName.copyWith(fontSize: LabType.small + 1),
                ),
                if (row.subtitle.isNotEmpty)
                  Text(row.subtitle, style: context.formula),
              ],
            ),
          ),
          if (showAdded) ...[
            _Cell('${formatQuantity(row.weHave)} ${row.unit}', flex: 14),
            _Cell('${formatQuantity(row.added)} ${row.unit}', flex: 14),
            _Cell('${formatQuantity(row.nowHave)} ${row.unit}', flex: 14),
          ] else
            _Cell('${formatQuantity(row.weHave)} ${row.unit}', flex: 14),
          _Cell(
            '−${formatQuantity(row.used)} ${row.unit}',
            flex: 14,
            color: lab.clay,
          ),
          _Cell(
            '${formatQuantity(row.left)} ${row.unit}',
            flex: 14,
            bold: true,
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(
    this.text, {
    required this.flex,
    this.color,
    this.bold = false,
  });

  final String text;
  final int flex;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: TextAlign.right,
        style: context.figure.copyWith(
          fontSize: LabType.small,
          color: color ?? lab.ink,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
    );
  }
}

/// Shown instead of the close button when a month has been signed off.
class _ClosedNote extends StatelessWidget {
  const _ClosedNote({required this.closedAt, required this.onReopen});

  final DateTime closedAt;
  final VoidCallback onReopen;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(11, 8, 6, 8),
      decoration: BoxDecoration(
        color: lab.wash(lab.sage),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: lab.wash(lab.sage, .35)),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, size: 15, color: lab.sage),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Closed ${DateFormat('d MMM').format(closedAt)} — these are the '
              'numbers saved on this device only. Share a PDF for safekeeping.',
              style: context.aside.copyWith(
                fontSize: LabType.small,
                color: lab.sage,
              ),
            ),
          ),
          TextButton(
            onPressed: onReopen,
            style: TextButton.styleFrom(minimumSize: const Size(48, 32)),
            child: Text(
              'Reopen',
              style: context.label.copyWith(
                fontSize: LabType.micro,
                color: lab.sage,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
