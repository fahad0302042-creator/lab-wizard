import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/models.dart';
import 'glass_controls.dart';

/// The QR label sheet, on glass.
///
/// A screen with a count and one button, never a menu item that silently starts
/// a print job: paper is the one thing this app produces that you cannot undo.
/// The sheet layout is unchanged — forty a page, five across and eight down.
class GlassQrLabelsScreen extends ConsumerStatefulWidget {
  const GlassQrLabelsScreen({super.key});

  @override
  ConsumerState<GlassQrLabelsScreen> createState() =>
      _GlassQrLabelsScreenState();
}

class _GlassQrLabelsScreenState extends ConsumerState<GlassQrLabelsScreen> {
  bool _printing = false;

  static const _perPage = 40;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final all = ref.watch(inventoryProvider).chemicals;
    final printable = all
        .where((item) => item.qrCode.trim().isNotEmpty)
        .toList();
    final missing = all.length - printable.length;
    final pages = (printable.length / _perPage).ceil();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .12),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: glass.hairline,
                              width: .5,
                            ),
                          ),
                          child: Icon(
                            Icons.arrow_back,
                            size: 17,
                            color: glass.textSoft,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'QR labels',
                        style: GlassType.pageTitle.copyWith(
                          color: glass.text,
                          fontSize: 24,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 26),
                    children: [
                      GlassPanel(
                        radius: GlassRadius.tile,
                        blur: 22,
                        padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              printable.isEmpty
                                  ? 'No labels to print'
                                  : '${printable.length} labels · $pages '
                                        '${pages == 1 ? 'page' : 'pages'}',
                              style: GlassType.sheetTitle.copyWith(
                                color: glass.text,
                                fontSize: 19,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Each label carries the reagent name, its '
                              'formula, and the code the scanner reads. Print '
                              'on plain A4 and cut along the lines.',
                              style: GlassType.body.copyWith(
                                color: glass.textSoft,
                                fontSize: 12.5,
                                height: 1.55,
                              ),
                            ),
                            if (missing > 0) ...[
                              const SizedBox(height: 8),
                              Text(
                                '$missing chemical${missing == 1 ? '' : 's'} '
                                'without a saved QR code cannot be printed. '
                                'Print the rest, then add the code by scanning '
                                'the bottle you already labelled.',
                                style: GlassType.caption.copyWith(
                                  color: glass.orange,
                                  fontSize: 11.5,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (printable.isNotEmpty)
                        GlassPanel(
                          radius: GlassRadius.tile,
                          blur: 20,
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < printable.length; i++)
                                Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    11,
                                    14,
                                    11,
                                  ),
                                  decoration: BoxDecoration(
                                    border: i < printable.length - 1
                                        ? Border(
                                            bottom: BorderSide(
                                              color: glass.hairline,
                                              width: .5,
                                            ),
                                          )
                                        : null,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.qr_code_2,
                                        size: 16,
                                        color: glass.textSoft,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          printable[i].name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GlassType.rowTitle.copyWith(
                                            color: glass.text,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        printable[i].formula,
                                        style: GlassType.mono.copyWith(
                                          color: glass.textDim,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                  child: GlassActionButton(
                    label: _printing ? 'Preparing…' : 'Print or save as PDF',
                    icon: Icons.print_outlined,
                    busy: _printing,
                    onTap: printable.isEmpty || _printing ? null : _print,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _print() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _printing = true);
    try {
      final chemicals = ref
          .read(inventoryProvider)
          .chemicals
          .where((item) => item.qrCode.trim().isNotEmpty)
          .toList();
      if (chemicals.isEmpty) return;
      final document = pw.Document(title: 'Lab Wizard QR labels');
      for (var offset = 0; offset < chemicals.length; offset += _perPage) {
        final pageItems = chemicals.skip(offset).take(_perPage).toList();
        document.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(10 * PdfPageFormat.mm),
            build: (_) => pw.Column(
              children: List.generate(
                8,
                (row) => pw.Expanded(
                  child: pw.Row(
                    children: List.generate(5, (column) {
                      final index = row * 5 + column;
                      return pw.Expanded(
                        child: index >= pageItems.length
                            ? pw.SizedBox()
                            : _label(pageItems[index]),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      await Printing.layoutPdf(
        name: 'Lab-Wizard-QR-Labels.pdf',
        onLayout: (_) => document.save(),
      );
    } catch (error) {
      if (mounted && messenger != null) {
        GlassToast.showVia(messenger, friendlyError(error));
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  pw.Widget _label(Chemical chemical) => pw.Container(
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey400, width: .45),
    ),
    padding: const pw.EdgeInsets.all(4),
    child: pw.Column(
      mainAxisAlignment: pw.MainAxisAlignment.center,
      children: [
        pw.BarcodeWidget(
          barcode: pw.Barcode.qrCode(),
          data: 'labwizard:chemical:${chemical.qrCode}',
          width: 17 * PdfPageFormat.mm,
          height: 17 * PdfPageFormat.mm,
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          chemical.name,
          maxLines: 2,
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold),
        ),
        if (chemical.formula.isNotEmpty)
          pw.Text(
            chemical.formula,
            maxLines: 1,
            style: const pw.TextStyle(fontSize: 6, color: PdfColors.grey700),
          ),
      ],
    ),
  );
}
