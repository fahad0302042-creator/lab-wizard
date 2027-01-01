import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/models.dart';
import 'glass_controls.dart';

/// Adding an item.
///
/// The port left this behind: the glass tabs could log against what was already
/// on the shelf but had no way to put anything on it, because the add sheet
/// lived in the old shelf screen. Same fields, same validation, same two
/// repository calls as before.
Future<void> showGlassAddItemSheet(BuildContext context, ItemKind kind) {
  return showGlassSheet<void>(context, child: GlassAddItemSheet(kind: kind));
}

class GlassAddItemSheet extends ConsumerStatefulWidget {
  const GlassAddItemSheet({required this.kind, super.key});

  final ItemKind kind;

  @override
  ConsumerState<GlassAddItemSheet> createState() => _GlassAddItemSheetState();
}

class _GlassAddItemSheetState extends ConsumerState<GlassAddItemSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _detail = TextEditingController();
  final _quantity = TextEditingController();
  final _limit = TextEditingController();
  String _unit = 'mL';
  String _category = 'glassware';
  bool _saving = false;

  static const _units = ['mL', 'L', 'g', 'mg', 'kg', 'drops', 'pcs'];
  static const _categories = [
    'glassware',
    'balances',
    'heating',
    'measurement',
    'other',
  ];

  bool get _isChemical => widget.kind == ItemKind.chemical;

  @override
  void dispose() {
    _name.dispose();
    _detail.dispose();
    _quantity.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_form.currentState?.validate() != true) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _saving = true);
    final quantity = double.parse(_quantity.text.trim());
    final threshold = double.tryParse(_limit.text.trim()) ?? 0;
    try {
      if (_isChemical) {
        await ref
            .read(inventoryProvider.notifier)
            .addChemical(
              name: _name.text,
              formula: _detail.text,
              unit: _unit,
              quantity: quantity,
              threshold: threshold,
              notes: '',
            );
      } else {
        await ref
            .read(inventoryProvider.notifier)
            .addApparatus(
              name: _name.text,
              category: _category,
              quantity: quantity,
              threshold: threshold,
              notes: '',
            );
      }
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      final name = _name.text.trim();
      Navigator.of(context).pop();
      if (messenger != null) {
        GlassToast.showVia(messenger, 'Added $name');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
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
        child: Form(
          key: _form,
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
                        _isChemical ? 'NEW REAGENT' : 'NEW APPARATUS',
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
                  _isChemical ? 'New reagent' : 'New apparatus',
                  style: GlassType.pageTitle.copyWith(
                    color: glass.text,
                    fontSize: 25,
                  ),
                ),
                const SizedBox(height: 16),
                GlassField(
                  controller: _name,
                  label: 'Name',
                  hint: _isChemical ? 'Hydrochloric acid' : 'Beaker 250 mL',
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Give it a name'
                      : null,
                ),
                const SizedBox(height: 12),
                if (_isChemical)
                  GlassField(
                    controller: _detail,
                    label: 'Formula',
                    hint: 'HCl',
                    textCapitalization: TextCapitalization.characters,
                  )
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(left: 3, bottom: 6),
                    child: Text(
                      'CATEGORY',
                      style: GlassType.section.copyWith(
                        color: glass.textSoft,
                        fontSize: 9.5,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final category in _categories)
                        GlassPill(
                          label: category,
                          selected: _category == category,
                          onTap: () => setState(() => _category = category),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: GlassField(
                        controller: _quantity,
                        label: 'How much you have',
                        hint: '0',
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(
                            (value ?? '').trim().replaceAll(',', '.'),
                          );
                          return parsed == null || parsed <= 0
                              ? 'Enter an amount'
                              : null;
                        },
                      ),
                    ),
                    if (!_isChemical) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 20),
                          child: Container(
                            height: 45,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .05),
                              borderRadius: BorderRadius.circular(
                                GlassRadius.control,
                              ),
                              border: Border.all(
                                color: glass.hairline,
                                width: .5,
                              ),
                            ),
                            child: Text(
                              'pcs',
                              style: GlassType.mono.copyWith(
                                color: glass.textDim,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (_isChemical) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.only(left: 3, bottom: 6),
                    child: Text(
                      'UNIT',
                      style: GlassType.section.copyWith(
                        color: glass.textSoft,
                        fontSize: 9.5,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final unit in _units)
                        GlassPill(
                          label: unit,
                          selected: _unit == unit,
                          onTap: () => setState(() => _unit = unit),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                GlassField(
                  controller: _limit,
                  label: 'Order level (optional)',
                  hint: 'Leave empty and it stays fine until empty',
                  suffix: _isChemical ? _unit : 'pcs',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 18),
                GlassActionButton(
                  label: 'Add to shelf',
                  busy: _saving,
                  onTap: _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
