import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';
import 'glass_edit_item_sheet.dart';

/// Opens the item panel: quantity, three weeks of use, and a field to type the
/// amount into.
///
/// There is deliberately no "quick +5". An amount that a person did not type is
/// a guess recorded as a fact, and the whole point of the journal is that its
/// numbers are true.
Future<void> showGlassItemSheet(
  BuildContext context, {
  required ItemView item,
  InventoryAction initial = InventoryAction.consume,
}) {
  return showGlassSheet<void>(
    context,
    child: _GlassItemSheet(item: item, initial: initial),
  );
}

class _GlassItemSheet extends ConsumerStatefulWidget {
  const _GlassItemSheet({required this.item, required this.initial});

  final ItemView item;
  final InventoryAction initial;

  @override
  ConsumerState<_GlassItemSheet> createState() => _GlassItemSheetState();
}

class _GlassItemSheetState extends ConsumerState<_GlassItemSheet> {
  late InventoryAction _action = widget.initial;
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _amount.addListener(_onAmountChanged);
  }

  @override
  void dispose() {
    _amount
      ..removeListener(_onAmountChanged)
      ..dispose();
    _note.dispose();
    super.dispose();
  }

  /// Opens the edit sheet above this one and closes this one on the way back,
  /// so the row behind it cannot keep showing a quantity that was just changed
  /// or an item that was just removed.
  Future<void> _edit() async {
    await showGlassEditItemSheet(context, item: widget.item);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _onAmountChanged() {
    if (mounted) setState(() {});
  }

  double get _typed {
    final raw = _amount.text.replaceAll(',', '.').trim();
    return double.tryParse(raw) ?? 0;
  }

  double _quantityNow() {
    final state = ref.read(inventoryProvider);
    if (widget.item.isChemical) {
      for (final item in state.chemicals) {
        if (item.id == widget.item.id) return item.quantity;
      }
    } else {
      for (final item in state.apparatus) {
        if (item.id == widget.item.id) return item.quantity;
      }
    }
    return widget.item.quantity;
  }

  List<double> _dailyUsage() {
    final logs = ref.watch(inventoryProvider).logs;
    final today = DateUtils.dateOnly(DateTime.now());
    final buckets = List<double>.filled(21, 0);
    for (final log in logs) {
      if (log.itemId != widget.item.id) continue;
      if (log.action == InventoryAction.restock) continue;
      final day = DateUtils.dateOnly(log.loggedAt);
      final back = today.difference(day).inDays;
      if (back >= 0 && back < 21) buckets[20 - back] += log.amount;
    }
    return buckets;
  }

  Future<void> _submit() async {
    final amount = _typed;
    final quantity = _quantityNow();
    if (amount <= 0 || _busy) return;
    if (_action != InventoryAction.restock && amount > quantity) return;

    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final controller = ref.read(inventoryProvider.notifier);
    try {
      final log = await controller.applyAction(
        itemId: widget.item.id,
        itemType: widget.item.kind,
        action: _action,
        amount: amount,
        note: _note.text.trim(),
        date: DateTime.now(),
      );
      if (!mounted) return;
      navigator.pop();
      GlassToast.showVia(
        messenger,
        '${_pastTense(_action)} ${formatQuantity(amount)} '
        '${widget.item.unit} · ${widget.item.name}',
        actionLabel: 'Undo',
        onAction: () => controller.undoAction(log),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      GlassToast.show(context, friendlyError(error));
    }
  }

  static String _pastTense(InventoryAction action) => switch (action) {
    InventoryAction.consume => 'Used',
    InventoryAction.restock => 'Restocked',
    InventoryAction.breakage => 'Breakage logged',
  };

  static String _present(InventoryAction action) => switch (action) {
    InventoryAction.consume => 'Log use',
    InventoryAction.restock => 'Restock',
    InventoryAction.breakage => 'Log breakage',
  };

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final item = widget.item;
    final quantity = _quantityNow();
    final amount = _typed;
    final restocking = _action == InventoryAction.restock;
    final tooMuch = !restocking && amount > quantity;
    final after = restocking
        ? quantity + amount
        : (quantity - amount).clamp(0.0, double.infinity).toDouble();
    final usage = _dailyUsage();
    final peak = usage.fold<double>(1, (a, b) => b > a ? b : a);
    final quick = item.piecewise
        ? const [1, 2, 3, 5]
        : const [10, 25, 50, 100];

    return Padding(
      padding: EdgeInsets.only(
        left: 10,
        right: 10,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 10,
      ),
      child: GlassPanel(
        radius: 32,
        blur: 34,
        gradient: glass.liftGradient,
        padding: const EdgeInsets.fromLTRB(18, 9, 18, 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .34),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.isChemical ? 'Reagent' : 'Apparatus',
                      style: GlassType.mono.copyWith(
                        color: glass.textSoft,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  _SignalCapsule(item: item, quantity: quantity),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _edit,
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .14),
                        shape: BoxShape.circle,
                        border: Border.all(color: glass.hairline, width: .5),
                      ),
                      child: Icon(
                        Icons.edit_outlined,
                        size: 14,
                        color: glass.textSoft,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .14),
                        shape: BoxShape.circle,
                        border: Border.all(color: glass.hairline, width: .5),
                      ),
                      child: Icon(Icons.close, size: 15, color: glass.textSoft),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.name,
                style: GlassType.sheetTitle.copyWith(color: glass.text),
              ),
              if (item.subtitle.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  item.subtitle,
                  style: GlassType.caption.copyWith(color: glass.textSoft),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: formatQuantity(quantity),
                            style: GlassType.amount.copyWith(color: glass.text),
                          ),
                          TextSpan(
                            text: '  ${item.unit}',
                            style: GlassType.caption.copyWith(
                              color: glass.textSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'order at ${formatQuantity(item.threshold)}',
                        style: GlassType.mono.copyWith(
                          color: glass.textSoft,
                          fontSize: 10,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.piecewise ? 'counted in pieces' : 'measured',
                        style: GlassType.mono.copyWith(
                          color: glass.textDim,
                          fontSize: 9,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 44,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < usage.length; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.6),
                          child: FractionallySizedBox(
                            alignment: Alignment.bottomCenter,
                            heightFactor: (usage[i] / peak).clamp(.06, 1),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: usage[i] > 0
                                    ? glass.blue.withValues(alpha: .85)
                                    : Colors.white.withValues(alpha: .16),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '21 days ago',
                    style: GlassType.mono.copyWith(
                      color: glass.textDim,
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    'use per day',
                    style: GlassType.mono.copyWith(
                      color: glass.textDim,
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GlassSegmented(
                labels: [
                  item.piecewise ? 'Damage' : 'Use',
                  'Restock',
                  'Breakage',
                ],
                index: switch (_action) {
                  InventoryAction.consume => 0,
                  InventoryAction.restock => 1,
                  InventoryAction.breakage => 2,
                },
                onChanged: (index) => setState(() {
                  _action = switch (index) {
                    0 => InventoryAction.consume,
                    1 => InventoryAction.restock,
                    _ => InventoryAction.breakage,
                  };
                }),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: glass.hairline, width: .5),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _amount,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        textAlign: TextAlign.center,
                        cursorColor: glass.blue,
                        style: GlassType.amount.copyWith(color: glass.text),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: '0',
                          hintStyle: GlassType.amount.copyWith(
                            color: Colors.white.withValues(alpha: .28),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        item.unit,
                        style: GlassType.caption.copyWith(
                          color: glass.textSoft,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final value in quick)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: GestureDetector(
                          onTap: () {
                            _amount.text = value.toString();
                            _amount.selection = TextSelection.collapsed(
                              offset: _amount.text.length,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: glass.hairline,
                                width: .5,
                              ),
                            ),
                            child: Text(
                              '$value',
                              style: GlassType.numeral.copyWith(
                                color: glass.text.withValues(alpha: .82),
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                cursorColor: glass.blue,
                style: GlassType.body.copyWith(color: glass.text),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: .10),
                  hintText: 'Note for the journal (optional)',
                  hintStyle: GlassType.body.copyWith(color: glass.textDim),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: glass.hairline, width: .5),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(color: glass.hairline, width: .5),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(13),
                    borderSide: BorderSide(
                      color: glass.blue.withValues(alpha: .6),
                      width: 1,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'after this',
                    style: GlassType.caption.copyWith(color: glass.textDim),
                  ),
                  Text(
                    tooMuch
                        ? 'only ${formatQuantity(quantity)} available'
                        : '${formatQuantity(after)} ${item.unit}',
                    style: GlassType.numeral.copyWith(
                      fontSize: 13,
                      color: tooMuch ? glass.red : glass.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 50,
                child: FilledButton(
                  onPressed: amount <= 0 || tooMuch || _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: glass.blue,
                    disabledBackgroundColor: Colors.white.withValues(alpha: .14),
                    disabledForegroundColor:
                        Colors.white.withValues(alpha: .42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(GlassRadius.control),
                    ),
                    textStyle: GlassType.rowTitle.copyWith(fontSize: 16),
                  ),
                  child: Text(
                    _busy
                        ? 'Saving…'
                        : '${_present(_action)}${amount > 0 ? ' · ${formatQuantity(amount)} ${item.unit}' : ''}',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignalCapsule extends StatelessWidget {
  const _SignalCapsule({required this.item, required this.quantity});

  final ItemView item;
  final double quantity;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final empty = quantity <= 0;
    final low = !empty && item.threshold > 0 && quantity <= item.threshold;
    final tone = empty
        ? glass.red
        : low
        ? glass.orange
        : glass.green;
    final label = empty
        ? 'empty'
        : low
        ? 'low'
        : 'in stock';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(GlassRadius.pill),
        border: Border.all(color: tone.withValues(alpha: .3), width: .5),
      ),
      child: Text(
        label,
        style: GlassType.caption.copyWith(
          color: tone,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
