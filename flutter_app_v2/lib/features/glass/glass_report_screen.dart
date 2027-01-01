import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/models.dart';
import '../reports/data/closed_months.dart';
import '../reports/data/report_organization.dart';
import '../reports/data/report_pdf.dart';
import '../reports/domain/monthly_report.dart';

/// One month, one shelf, and the arithmetic the paper version needs.
///
/// The numbers come from [buildMonthlyReport] — the same pure function the PDF
/// draws from — so the screen and the printed sheet can never disagree about
/// what the month held. Nothing on this screen is recomputed locally.
class GlassReportScreen extends ConsumerStatefulWidget {
  const GlassReportScreen({super.key});

  @override
  ConsumerState<GlassReportScreen> createState() => _GlassReportScreenState();
}

class _GlassReportScreenState extends ConsumerState<GlassReportScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  ItemKind _kind = ItemKind.chemical;
  bool _exporting = false;
  bool _closing = false;
  bool _armedClose = false;

  bool get _canGoForward {
    final now = DateTime.now();
    return _month.isBefore(DateTime(now.year, now.month));
  }

  void _shift(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
    });
  }

  /// Closing is the one action here that changes a promise rather than a number,
  /// so it is two taps in place: the first arm explains what will happen, and
  /// nothing is written until the second.
  Future<void> _closeMonth(InventoryState state, MonthlyReport report) async {
    if (_closing) return;
    if (!_armedClose) {
      setState(() => _armedClose = true);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _closing = true);
    final month = _month;
    // Both shelves are frozen together: a month is signed off as a month, and
    // freezing only the pane that happened to be open would let the other one
    // keep drifting.
    final reports = [
      for (final kind in ItemKind.values)
        buildMonthlyReport(
          kind: kind,
          chemicals: state.chemicals,
          apparatus: state.apparatus,
          logs: state.logs,
          month: month,
        ),
    ];
    try {
      await ref.read(closedMonthsProvider.notifier).close(reports, month);
      if (!mounted) return;
      setState(() {
        _closing = false;
        _armedClose = false;
      });
      GlassToast.showVia(messenger, '${report.periodLabel} closed');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _closing = false;
        _armedClose = false;
      });
      GlassToast.showVia(
        messenger,
        'Could not save the closed report on this device.',
      );
    }
  }

  Future<void> _reopen() async {
    final messenger = ScaffoldMessenger.of(context);
    final key = ClosedMonth.keyFor(_month);
    try {
      await ref.read(closedMonthsProvider.notifier).reopen(_month);
      if (!mounted) return;
      GlassToast.showVia(messenger, '$key reopened — it counts again');
    } catch (_) {
      if (!mounted) return;
      GlassToast.showVia(messenger, 'Could not reopen the report on this device.');
    }
  }

  Future<void> _export(MonthlyReport report) async {
    if (_exporting || report.isEmpty) return;
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final organization = await ReportOrganization.load();
      final bytes = await ReportPdf.build(
        reports: [report],
        generatedAt: DateTime.now(),
        organizationName: organization,
      );
      if (!mounted) return;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Report preview')),
            body: PdfPreview(
              build: (_) async => bytes,
              pdfFileName:
                  'lab-wizard-${DateFormat('yyyy-MM').format(report.month)}.pdf',
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      GlassToast.showVia(messenger, friendlyError(error));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final now = DateTime.now();
    final state = ref.watch(inventoryProvider);
    final closed = ref.watch(closedMonthsProvider)[ClosedMonth.keyFor(_month)];
    // A closed month renders the copy that was signed off, not a fresh count.
    // Editing an old entry must not quietly change the sheet on the wall.
    final report = closed != null
        ? frozenReport(closed, _kind, _month)
        : buildMonthlyReport(
            kind: _kind,
            chemicals: state.chemicals,
            apparatus: state.apparatus,
            logs: state.logs,
            month: _month,
          );
    final bars = report.usageBars(limit: 3);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 118),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Report',
                style: GlassType.pageTitle.copyWith(color: glass.text),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  report.periodLabel,
                  style: GlassType.caption.copyWith(color: glass.textSoft),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassSegmented(
          labels: const ['Chemicals', 'Apparatus'],
          index: _kind == ItemKind.chemical ? 0 : 1,
          onChanged: (index) => setState(
            () => _kind = index == 0 ? ItemKind.chemical : ItemKind.apparatus,
          ),
        ),
        const SizedBox(height: 10),
        GlassPanel(
          radius: GlassRadius.row,
          blur: 20,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            children: [
              _MonthButton(
                glyph: '‹',
                onTap: () => _shift(-1),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    DateFormat('MMMM yyyy').format(_month),
                    style: GlassType.rowTitle.copyWith(
                      color: glass.text,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              _MonthButton(
                glyph: '›',
                onTap: _canGoForward ? () => _shift(1) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _FreezeBar(
          month: _month,
          closedAt: closed?.closedAt,
          monthIsPast: _month.isBefore(DateTime(now.year, now.month)),
          armed: _armedClose,
          busy: _closing,
          onClose: () => _closeMonth(state, report),
          onReopen: closed == null ? null : _reopen,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MiniStat(
                value: '${report.itemsConsumed}',
                label: 'items consumed',
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _MiniStat(value: '${report.events}', label: 'events'),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: _MiniStat(
                value: '${report.lowStockCount}',
                label: 'low right now',
                tone: report.lowStockCount > 0 ? glass.orange : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (report.isEmpty)
          GlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
            child: Column(
              children: [
                Text(
                  'Nothing moved in ${DateFormat('MMMM').format(_month)}',
                  textAlign: TextAlign.center,
                  style: GlassType.rowTitle.copyWith(color: glass.text),
                ),
                const SizedBox(height: 5),
                Text(
                  'Only items with an entry this month are listed',
                  textAlign: TextAlign.center,
                  style: GlassType.caption.copyWith(color: glass.textDim),
                ),
              ],
            ),
          )
        else
          GlassPanel(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Column(
              children: [
                _TableHeader(showAdded: report.hasAdditions),
                for (final row in report.rows)
                  _TableRow(row: row, showAdded: report.hasAdditions),
                const SizedBox(height: 10),
                Text(
                  'we have + added = now we have · now we have − used = left',
                  style: GlassType.caption.copyWith(
                    color: glass.textDim,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
        if (bars.isNotEmpty) ...[
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'HEAVIEST DRAWS',
              style: GlassType.section.copyWith(color: glass.textSoft),
            ),
          ),
          const SizedBox(height: 8),
          GlassPanel(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              children: [
                for (final bar in bars) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          bar.row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GlassType.caption.copyWith(color: glass.text),
                        ),
                      ),
                      Text(
                        '${bar.percent}%',
                        style: GlassType.numeral.copyWith(
                          color: glass.textSoft,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: bar.share,
                      minHeight: 5,
                      backgroundColor: Colors.white.withValues(alpha: .14),
                      valueColor: AlwaysStoppedAnimation<Color>(glass.blue),
                    ),
                  ),
                  if (bar != bars.last) const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            onPressed: report.isEmpty || _exporting
                ? null
                : () => _export(report),
            icon: _exporting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share, size: 18),
            label: Text(_exporting ? 'Preparing…' : 'Export PDF'),
            style: FilledButton.styleFrom(
              backgroundColor: glass.blue,
              disabledBackgroundColor: Colors.white.withValues(alpha: .14),
              disabledForegroundColor: Colors.white.withValues(alpha: .42),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(GlassRadius.control),
              ),
              textStyle: GlassType.rowTitle.copyWith(fontSize: 15),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'The PDF is drawn from the same rows as this screen. Photos and notes '
          'are never included.',
          textAlign: TextAlign.center,
          style: GlassType.caption.copyWith(
            color: glass.textDim,
            fontSize: 11,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

/// The difference between a report and a filed report.
///
/// An open past month offers to close itself; a closed one says when, and offers
/// to reopen. The current month says neither, because freezing a month that is
/// still being written into would make the app lie about the next twenty days.
class _FreezeBar extends StatelessWidget {
  const _FreezeBar({
    required this.month,
    required this.closedAt,
    required this.monthIsPast,
    required this.armed,
    required this.busy,
    required this.onClose,
    required this.onReopen,
  });

  final DateTime month;
  final DateTime? closedAt;
  final bool monthIsPast;
  final bool armed;
  final bool busy;
  final VoidCallback onClose;
  final VoidCallback? onReopen;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final closed = closedAt != null;
    if (!closed && !monthIsPast) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 2),
        child: Text(
          'The month is still open — its numbers keep moving.',
          style: GlassType.caption.copyWith(
            color: glass.textDim,
            fontSize: 11,
          ),
        ),
      );
    }

    final tone = closed ? glass.green : glass.orange;
    return GlassPanel(
      radius: GlassRadius.row,
      blur: 20,
      padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
      child: Row(
        children: [
          Icon(
            closed ? Icons.lock_outline : Icons.lock_open_outlined,
            size: 15,
            color: tone,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  closed
                      ? 'Closed ${DateFormat('d MMM').format(closedAt!)} — '
                            'these numbers are frozen'
                      : armed
                      ? 'Tap again to close it'
                      : 'Close ${DateFormat('MMMM').format(month)}',
                  style: GlassType.rowTitle.copyWith(
                    color: glass.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  closed
                      ? 'Saved on this device. Share a PDF for safekeeping.'
                      : armed
                      ? 'Both shelves freeze together. You can reopen the month '
                            'if something turns out to be wrong.'
                      : 'Numbers stop changing; old entries stop rewriting the '
                            'sheet on the wall.',
                  style: GlassType.caption.copyWith(
                    color: glass.textDim,
                    fontSize: 10.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: closed ? onReopen : (busy ? null : onClose),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: tone.withValues(alpha: .18),
                borderRadius: BorderRadius.circular(GlassRadius.control),
                border: Border.all(color: tone.withValues(alpha: .45), width: .5),
              ),
              child: Text(
                closed ? 'Reopen' : (busy ? 'Saving…' : 'Close'),
                style: GlassType.caption.copyWith(
                  color: tone,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthButton extends StatelessWidget {
  const _MonthButton({required this.glyph, required this.onTap});

  final String glyph;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final enabled = onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 40,
        child: Center(
          child: Text(
            glyph,
            style: GlassType.body.copyWith(
              fontSize: 20,
              color: enabled ? glass.text : glass.textDim.withValues(alpha: .4),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.value, required this.label, this.tone});

  final String value;
  final String label;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return GlassPanel(
      radius: GlassRadius.tile,
      blur: 20,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: GlassType.statNumber.copyWith(
              color: tone ?? glass.text,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GlassType.caption.copyWith(
              color: glass.textSoft,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader({required this.showAdded});

  final bool showAdded;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final style = GlassType.caption.copyWith(
      color: glass.textDim,
      fontSize: 9.5,
      fontWeight: FontWeight.w600,
      letterSpacing: .4,
    );
    Widget cell(String text) => Expanded(
      flex: 2,
      child: Text(text, textAlign: TextAlign.right, style: style),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(flex: 5, child: Text('ITEM', style: style)),
          cell('HAVE'),
          if (showAdded) cell('ADD'),
          cell('NOW'),
          cell('USED'),
          cell('LEFT'),
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.row, required this.showAdded});

  final ReportRow row;
  final bool showAdded;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    Widget cell(double value, {Color? tone, String prefix = ''}) => Expanded(
      flex: 2,
      child: Text(
        value == 0 ? '–' : '$prefix${formatQuantity(value)}',
        textAlign: TextAlign.right,
        style: GlassType.numeral.copyWith(
          fontSize: 12,
          color: tone ?? (value == 0 ? glass.textDim : glass.text),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: glass.hairline, width: .5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassType.caption.copyWith(
                    color: glass.text,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (row.subtitle.isNotEmpty)
                  Text(
                    row.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassType.caption.copyWith(
                      color: glass.textDim,
                      fontSize: 10,
                    ),
                  ),
              ],
            ),
          ),
          cell(row.weHave),
          if (showAdded) cell(row.added, tone: glass.green, prefix: '+'),
          cell(row.nowHave),
          cell(row.used, tone: glass.orange, prefix: '−'),
          cell(row.left),
        ],
      ),
    );
  }
}
