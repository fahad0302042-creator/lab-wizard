import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';
import 'glass_controls.dart';

/// Editing and removing an item.
///
/// Deleting is two taps in place rather than a dialog: a dialog is a second
/// surface to get right, and every accidental delete here costs a bottle its
/// history row. The confirmation text says what does *not* go away, because the
/// thing people fear is losing the log.
Future<void> showGlassEditItemSheet(
  BuildContext context, {
  required ItemView item,
}) {
  return showGlassSheet<void>(context, child: _GlassEditItemSheet(item: item));
}

class _GlassEditItemSheet extends ConsumerStatefulWidget {
  const _GlassEditItemSheet({required this.item});

  final ItemView item;

  @override
  ConsumerState<_GlassEditItemSheet> createState() =>
      _GlassEditItemSheetState();
}

class _GlassEditItemSheetState extends ConsumerState<_GlassEditItemSheet> {
  late final _name = TextEditingController(text: widget.item.name);
  late final _subtitle = TextEditingController(text: widget.item.subtitle);
  late final _unit = TextEditingController(text: widget.item.unit);
  late final _quantity = TextEditingController(
    text: formatQuantity(widget.item.quantity),
  );
  late final _level = TextEditingController(
    text: widget.item.threshold > 0 ? formatQuantity(widget.item.threshold) : '',
  );
  late final _notes = TextEditingController(text: widget.item.notes);

  bool _busy = false;
  bool _armed = false;

  bool get _isChemical => widget.item.kind == ItemKind.chemical;

  @override
  void dispose() {
    _name.dispose();
    _subtitle.dispose();
    _unit.dispose();
    _quantity.dispose();
    _level.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (_name.text.trim().isEmpty) {
      if (messenger != null) GlassToast.showVia(messenger, 'A name is needed');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(inventoryProvider.notifier)
          .updateItem(
            type: widget.item.kind,
            id: widget.item.id,
            changes: {
              'name': _name.text.trim(),
              if (_isChemical) 'formula': _subtitle.text.trim(),
              if (_isChemical)
                'unit': _unit.text.trim().isEmpty ? 'mL' : _unit.text.trim(),
              'quantity': double.tryParse(_quantity.text.trim()) ?? 0,
              'low_stock_threshold': double.tryParse(_level.text.trim()) ?? 0,
              'notes': _notes.text.trim(),
              if (!_isChemical && _subtitle.text.trim().isNotEmpty)
                'category': _subtitle.text.trim(),
            },
          );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop();
      if (messenger != null) {
        GlassToast.showVia(messenger, 'Saved ${_name.text.trim()}');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (messenger != null) GlassToast.showVia(messenger, friendlyError(error));
    }
  }

  Future<void> _delete() async {
    if (!_armed) {
      setState(() => _armed = true);
      HapticFeedback.selectionClick();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(inventoryProvider.notifier)
          .deleteItem(widget.item.kind, widget.item.id);
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.of(context).pop();
      if (messenger != null) {
        GlassToast.showVia(
          messenger,
          'Removed ${widget.item.name} — its entries stay in the Journal',
        );
      }
    } catch (error) {
      // Refused on purpose when the item still has queued changes: the queued
      // write would be stranded against a row that no longer exists.
      if (!mounted) return;
      setState(() {
        _busy = false;
        _armed = false;
      });
      if (messenger != null) GlassToast.showVia(messenger, friendlyError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      _isChemical ? 'REAGENT' : 'APPARATUS',
                      style: GlassType.mono.copyWith(
                        color: glass.textSoft,
                        fontSize: 11,
                      ),
                    ),
                  ),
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
                      child: Icon(
                        Icons.close,
                        size: 15,
                        color: glass.textSoft,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Edit item',
                style: GlassType.pageTitle.copyWith(
                  color: glass.text,
                  fontSize: 25,
                ),
              ),
              const SizedBox(height: 16),
              GlassField(
                controller: _name,
                label: 'Name',
                enabled: !_busy,
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 12),
              GlassField(
                controller: _subtitle,
                label: _isChemical ? 'Formula' : 'Category',
                enabled: !_busy,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: GlassField(
                      controller: _quantity,
                      label: 'On the shelf now',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      enabled: !_busy,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: GlassField(
                      controller: _unit,
                      label: 'Unit',
                      enabled: !_busy && _isChemical,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              GlassField(
                controller: _level,
                label: 'Order level',
                hint: 'Empty for no warning',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                enabled: !_busy,
                suffix: _isChemical ? _unit.text : 'pcs',
              ),
              const SizedBox(height: 12),
              GlassField(
                controller: _notes,
                label: 'Notes',
                maxLines: 2,
                enabled: !_busy,
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 18),
              GlassActionButton(
                label: 'Save changes',
                busy: _busy,
                onTap: _save,
              ),
              const SizedBox(height: 10),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _busy ? null : _delete,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: glass.red.withValues(alpha: _armed ? .22 : .08),
                    borderRadius: BorderRadius.circular(GlassRadius.control),
                    border: Border.all(
                      color: glass.red.withValues(alpha: _armed ? .7 : .3),
                      width: _armed ? 1 : .5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        _armed
                            ? 'Tap again to remove it'
                            : 'Remove ${widget.item.name}',
                        textAlign: TextAlign.center,
                        style: GlassType.rowTitle.copyWith(
                          color: glass.red,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _armed
                            ? 'Its past entries stay in the Journal and in '
                                  'reports'
                            : 'Past entries are never deleted with it',
                        textAlign: TextAlign.center,
                        style: GlassType.caption.copyWith(
                          color: glass.textDim,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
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
