import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';
import '../reports/data/order_list.dart';
import 'glass_controls.dart';

/// The order draft, on glass.
///
/// A draft, not an inventory movement and not a saved purchase order: nothing
/// here touches stock, and leaving throws it away. The validation is unchanged
/// from the previous screen, including the sweep over every controller before
/// sharing — rows can be scrolled off-screen, and `validate()` only reaches the
/// fields that are mounted.
class GlassOrderPlanScreen extends StatefulWidget {
  const GlassOrderPlanScreen({required this.items, super.key});

  final List<ItemView> items;

  @override
  State<GlassOrderPlanScreen> createState() => _GlassOrderPlanScreenState();
}

class _GlassOrderPlanScreenState extends State<GlassOrderPlanScreen> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _amounts;
  late final Map<String, TextEditingController> _notes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _amounts = {for (final i in widget.items) i.id: TextEditingController()};
    _notes = {for (final i in widget.items) i.id: TextEditingController()};
  }

  @override
  void dispose() {
    for (final controller in [..._amounts.values, ..._notes.values]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _share({required bool pdf}) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    _form.currentState?.validate();
    for (final item in widget.items) {
      final text = _amounts[item.id]!.text.trim();
      if (text.isEmpty) continue;
      final amount = double.tryParse(text);
      if (amount == null ||
          !amount.isFinite ||
          amount <= 0 ||
          (item.piecewise && amount != amount.roundToDouble())) {
        _refuse(messenger, 'Check the amount to order for ${item.name}.');
        return;
      }
    }
    FocusScope.of(context).unfocus();
    final plan = {
      for (final item in widget.items)
        item.id: OrderPlanEntry(
          amount: double.tryParse(_amounts[item.id]!.text.trim()),
          note: _notes[item.id]!.text.trim(),
        ),
    };
    setState(() => _busy = true);
    try {
      if (pdf) {
        await Printing.sharePdf(
          bytes: await orderListPdf(widget.items, plan: plan),
          filename: 'order-list.pdf',
        );
      } else {
        await SharePlus.instance.share(
          ShareParams(text: orderListText(widget.items, plan: plan)),
        );
      }
    } catch (error) {
      if (mounted) _refuse(messenger, friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refuse(ScaffoldMessengerState? messenger, String message) {
    if (messenger == null) return;
    GlassToast.showVia(messenger, message);
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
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
                        'Order plan',
                        style: GlassType.pageTitle.copyWith(
                          color: glass.text,
                          fontSize: 24,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Form(
                    key: _form,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 2, 14, 26),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                          child: Text(
                            widget.items.isEmpty
                                ? 'Nothing is at its order level right now.'
                                : 'Add an optional amount and note for each item. '
                                      'This draft does not change stock, and it '
                                      'is not saved after you leave.',
                            style: GlassType.body.copyWith(
                              color: glass.textSoft,
                              fontSize: 12.5,
                              height: 1.55,
                            ),
                          ),
                        ),
                        for (final item in widget.items) ...[
                          GlassPanel(
                            radius: GlassRadius.tile,
                            blur: 22,
                            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GlassType.rowTitle.copyWith(
                                              color: glass.text,
                                              fontSize: 15,
                                            ),
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            '${formatQuantity(item.quantity)} '
                                            '${item.unit} on shelf',
                                            style: GlassType.caption.copyWith(
                                              color: glass.textSoft,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: glass.orange.withValues(
                                          alpha: .16,
                                        ),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        'LOW',
                                        style: GlassType.mono.copyWith(
                                          color: glass.orange,
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                GlassField(
                                  controller: _amounts[item.id]!,
                                  label: 'Amount to order',
                                  hint: 'optional',
                                  suffix: item.unit,
                                  enabled: !_busy,
                                  keyboardType:
                                      TextInputType.numberWithOptions(
                                        decimal: !item.piecewise,
                                      ),
                                  validator: (text) {
                                    if (text == null || text.trim().isEmpty) {
                                      return null;
                                    }
                                    final amount = double.tryParse(
                                      text.trim(),
                                    );
                                    if (amount == null ||
                                        !amount.isFinite ||
                                        amount <= 0) {
                                      return 'Enter an amount above zero';
                                    }
                                    if (item.piecewise &&
                                        amount != amount.roundToDouble()) {
                                      return 'Enter a whole number';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 10),
                                GlassField(
                                  controller: _notes[item.id]!,
                                  label: 'Note',
                                  hint: 'optional',
                                  enabled: !_busy,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        const SizedBox(height: 6),
                        GlassActionButton(
                          label: 'Share as a message',
                          icon: Icons.chat_outlined,
                          busy: _busy,
                          onTap: () => _share(pdf: false),
                        ),
                        const SizedBox(height: 8),
                        _GhostButton(
                          label: 'Share as PDF',
                          icon: Icons.picture_as_pdf_outlined,
                          onTap: _busy ? null : () => _share(pdf: true),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final enabled = onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(GlassRadius.control),
          border: Border.all(color: glass.hairline, width: .5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: enabled ? glass.textSoft : glass.textDim,
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: GlassType.rowTitle.copyWith(
                color: enabled ? glass.text : glass.textDim,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
