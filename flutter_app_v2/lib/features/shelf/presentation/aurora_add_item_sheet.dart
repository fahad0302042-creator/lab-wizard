import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/error_text.dart';
import '../../../core/theme/aurora_theme.dart';
import '../../../core/widgets/aurora_sheet.dart';
import '../../inventory/domain/models.dart';

/// Add a chemical or an apparatus piece from the Aurora shelf.
///
/// Same fields and validation as the previous add sheet, restyled for the dark
/// glass sheet so the menu's "Add" action keeps working.
Future<void> showAuroraAddItemSheet(BuildContext context, ItemKind kind) {
  return showAuroraSheet<void>(
    context: context,
    builder: (_) => _AuroraAddItemSheet(kind: kind),
  );
}

class _AuroraAddItemSheet extends ConsumerStatefulWidget {
  const _AuroraAddItemSheet({required this.kind});

  final ItemKind kind;

  @override
  ConsumerState<_AuroraAddItemSheet> createState() =>
      _AuroraAddItemSheetState();
}

class _AuroraAddItemSheetState extends ConsumerState<_AuroraAddItemSheet> {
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
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: AuroraSheet(
        eyebrow: _isChemical ? 'REAGENT' : 'APPARATUS',
        title: _isChemical ? 'New reagent' : 'New apparatus',
        padding: const EdgeInsets.fromLTRB(22, 10, 22, 26),
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (value) =>
                      (value ?? '').trim().isEmpty ? 'Give it a name' : null,
                ),
                if (_isChemical)
                  TextFormField(
                    controller: _detail,
                    decoration: const InputDecoration(labelText: 'Formula'),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: _categories
                        .map(
                          (value) =>
                              DropdownMenuItem(value: value, child: Text(value)),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _category = value);
                    },
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _quantity,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'How much do you have',
                        ),
                        validator: (value) {
                          final parsed = double.tryParse((value ?? '').trim());
                          return parsed == null || parsed <= 0
                              ? 'Enter an amount'
                              : null;
                        },
                      ),
                    ),
                    if (_isChemical) ...[
                      const SizedBox(width: 14),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _unit,
                          decoration: const InputDecoration(labelText: 'Unit'),
                          items: _units
                              .map(
                                (unit) => DropdownMenuItem(
                                  value: unit,
                                  child: Text(unit),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            if (value != null) setState(() => _unit = value);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                TextFormField(
                  controller: _limit,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Order level (optional)',
                    helperText: 'Leave empty and it stays fine until empty',
                    suffixText: _isChemical ? _unit : 'pcs',
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add to shelf'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
