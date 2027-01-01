import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/providers.dart';
import '../../core/error_text.dart';
import '../../core/sound/sound_service.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/widgets/glass/glass.dart';
import '../inventory/domain/item_view.dart';
import '../inventory/domain/models.dart';
import 'glass_controls.dart';

/// Logging a whole bench session at once.
///
/// A practical uses six reagents and three beakers. Logging those one at a time
/// is nine panels and nine confirmations; here it is nine numbers and one save,
/// which is also how the session is written on paper.
///
/// The `+1` / `−1` buttons the old screen carried are gone. An amount that
/// arrived by tapping is an amount nobody chose, and the journal's whole claim
/// is that its numbers are true — so every amount here is typed.
class GlassSessionScreen extends ConsumerStatefulWidget {
  const GlassSessionScreen({super.key});

  @override
  ConsumerState<GlassSessionScreen> createState() => _GlassSessionScreenState();
}

class _GlassSessionScreenState extends ConsumerState<GlassSessionScreen> {
  /// Only the items that actually moved, keyed by id. Absent means "untouched",
  /// which is different from zero and never written.
  final Map<String, double> _amounts = {};
  final _search = TextEditingController();
  bool _saving = false;

  /// Null means both shelves in one list — the point of a batch is that a
  /// practical uses reagents *and* glassware, and switching tabs to reach the
  /// second half of the same session is how an entry gets forgotten.
  ItemKind? _kind;
  late DateTime _date = DateTime.now();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<ItemView> _items(InventoryState state) {
    final query = _search.text.trim().toLowerCase();
    final views = [
      ...state.chemicals.map(ItemView.fromChemical),
      ...state.apparatus.map(ItemView.fromApparatus),
    ].where((item) => _kind == null || item.kind == _kind);
    return views
        .where(
          (item) =>
              query.isEmpty ||
              '${item.name} ${item.subtitle}'.toLowerCase().contains(query),
        )
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Future<void> _enterAmount(ItemView item) async {
    final input = TextEditingController(
      text: _amounts[item.id] == null ? '' : formatQuantity(_amounts[item.id]!),
    );
    final form = GlobalKey<FormState>();
    final result = await showGlassSheet<double>(
      context,
      child: Padding(
        padding: EdgeInsets.only(
          left: 10,
          right: 10,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 10,
        ),
        child: GlassPanel(
          radius: 32,
          blur: 34,
          gradient: context.glass.liftGradient,
          padding: const EdgeInsets.fromLTRB(18, 9, 18, 18),
          child: Form(
            key: form,
            child: SingleChildScrollView(
              child: Builder(
                builder: (context) {
                  final glass = context.glass;
                  return Column(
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
                      Text(
                        item.name,
                        style: GlassType.sheetTitle.copyWith(
                          color: glass.text,
                          fontSize: 20,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${formatQuantity(item.quantity)} ${item.unit} on '
                        'shelf now. Enter 0 to leave it out of the session.',
                        style: GlassType.caption.copyWith(
                          color: glass.textSoft,
                          fontSize: 11.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 16),
                      GlassField(
                        controller: input,
                        label: item.isChemical
                            ? 'Amount used'
                            : 'Number broken',
                        suffix: item.unit,
                        autofocus: true,
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: item.isChemical,
                        ),
                        validator: (text) {
                          final value = double.tryParse(
                            (text ?? '').trim().replaceAll(',', '.'),
                          );
                          if (value == null || !value.isFinite || value < 0) {
                            return 'Enter a valid amount of 0 or more';
                          }
                          if (item.piecewise &&
                              value != value.roundToDouble()) {
                            return 'Enter a whole number';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      GlassActionButton(
                        label: 'Done',
                        onTap: () {
                          if (form.currentState?.validate() != true) return;
                          Navigator.pop(
                            context,
                            double.parse(input.text.trim().replaceAll(',', '.')),
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    input.dispose();
    if (result == null || !mounted) return;
    setState(() {
      if (result == 0) {
        _amounts.remove(item.id);
      } else {
        _amounts[item.id] = result;
      }
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: 'When was the session?',
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (_amounts.isEmpty || _saving) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    final state = ref.read(inventoryProvider);
    final views = <String, ItemView>{
      for (final item in [
        ...state.chemicals.map(ItemView.fromChemical),
        ...state.apparatus.map(ItemView.fromApparatus),
      ])
        item.id: item,
    };
    var saved = 0;
    final savedIds = <String>[];
    final failures = <String>[];
    for (final entry in _amounts.entries) {
      final item = views[entry.key];
      if (item == null) {
        failures.add('An item is no longer on the shelf.');
        continue;
      }
      try {
        await ref
            .read(inventoryProvider.notifier)
            .applyAction(
              itemId: item.id,
              itemType: item.kind,
              action: item.isChemical
                  ? InventoryAction.consume
                  : InventoryAction.breakage,
              amount: entry.value,
              note: 'Session',
              date: _date,
            );
        saved++;
        savedIds.add(entry.key);
      } catch (error) {
        failures.add('${item.name}: ${friendlyError(error)}');
      }
    }
    if (!mounted) return;
    setState(() {
      for (final id in savedIds) {
        _amounts.remove(id);
      }
      _saving = false;
    });
    ref
        .read(soundServiceProvider)
        .play(failures.isEmpty ? LabSound.saved : LabSound.error);
    if (messenger == null) return;
    if (failures.isEmpty) {
      HapticFeedback.mediumImpact();
      GlassToast.showVia(messenger, 'Logged $saved items');
      if (navigator.canPop()) navigator.pop();
    } else {
      // The successful ones are already gone from the map, so a second tap on
      // save retries only what failed.
      GlassToast.showVia(
        messenger,
        '$saved saved; ${failures.length} could not be logged. '
        'Only the remaining items will be retried. ${failures.first}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final state = ref.watch(inventoryProvider);
    final items = _items(state);
    final count = _amounts.length;
    final today = DateTime.now();
    final sameDay = _date.year == today.year &&
        _date.month == today.month &&
        _date.day == today.day;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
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
                      Expanded(
                        child: Text(
                          'Log a session',
                          style: GlassType.pageTitle.copyWith(
                            color: glass.text,
                            fontSize: 24,
                          ),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _saving ? null : _pickDate,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .1),
                            borderRadius: BorderRadius.circular(
                              GlassRadius.control,
                            ),
                            border: Border.all(
                              color: glass.hairline,
                              width: .5,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.event_outlined,
                                size: 14,
                                color: glass.textSoft,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                sameDay
                                    ? 'Today'
                                    : DateFormat('d MMM').format(_date),
                                style: GlassType.caption.copyWith(
                                  color: glass.textSoft,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        count == 0
                            ? 'Nothing counted yet'
                            : '$count item${count == 1 ? '' : 's'} ready',
                        style: GlassType.rowTitle.copyWith(
                          color: glass.text,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Only the items you count are saved; everything else is '
                        'left exactly as it is.',
                        style: GlassType.caption.copyWith(
                          color: glass.textDim,
                          fontSize: 11.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: GlassSegmented(
                    labels: const ['All', 'Chemicals', 'Apparatus'],
                    index: _kind == null
                        ? 0
                        : _kind == ItemKind.chemical
                        ? 1
                        : 2,
                    onChanged: (index) => setState(
                      () => _kind = index == 0
                          ? null
                          : index == 1
                          ? ItemKind.chemical
                          : ItemKind.apparatus,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: GlassPanel(
                    radius: GlassRadius.row,
                    blur: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: Row(
                      children: [
                        Icon(Icons.search, size: 17, color: glass.textSoft),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            cursorColor: glass.blue,
                            style: GlassType.rowTitle.copyWith(
                              color: glass.text,
                              fontSize: 14.5,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                              hintText: 'Find an item',
                              hintStyle: GlassType.body.copyWith(
                                color: glass.textDim,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final amount = _amounts[item.id];
                      return _SessionRow(
                        item: item,
                        amount: amount,
                        onTap: _saving ? null : () => _enterAmount(item),
                        onClear: amount == null || _saving
                            ? null
                            : () => setState(() => _amounts.remove(item.id)),
                      );
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                    child: GlassActionButton(
                      label: _amounts.isEmpty
                          ? 'Nothing counted yet'
                          : 'Save $count item${count == 1 ? '' : 's'}',
                      busy: _saving,
                      onTap: _amounts.isEmpty || _saving ? null : _save,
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

class _SessionRow extends StatelessWidget {
  const _SessionRow({
    required this.item,
    required this.amount,
    required this.onTap,
    required this.onClear,
  });

  final ItemView item;
  final double? amount;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final counted = amount != null;
    return GlassPanel(
      radius: GlassRadius.row,
      blur: 18,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassType.rowTitle.copyWith(
                      color: glass.text,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${formatQuantity(item.quantity)} ${item.unit} on shelf',
                    style: GlassType.caption.copyWith(
                      color: glass.textSoft,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minWidth: 66),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: counted
                    ? glass.blue.withValues(alpha: .2)
                    : Colors.white.withValues(alpha: .07),
                borderRadius: BorderRadius.circular(GlassRadius.control),
                border: Border.all(
                  color: counted
                      ? glass.blue.withValues(alpha: .55)
                      : glass.hairline,
                  width: .5,
                ),
              ),
              child: Text(
                counted ? formatQuantity(amount!) : 'Enter',
                style: GlassType.numeral.copyWith(
                  color: counted ? glass.blue : glass.textSoft,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
          if (counted) ...[
            const SizedBox(width: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClear,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.close,
                  size: 14,
                  color: glass.textDim,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
