import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/theme/chalk_theme.dart';
import '../../../core/widgets/chalk/chalk_frame.dart';
import '../../../core/widgets/chalk/chalk_marks.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';

/// Which way the amount moves the shelf.
enum LogMode { consume, restock }

/// The consumption panel: it says how much, then logs it.
///
/// This replaces the soft dial (839 lines of arc geometry, a sweeping knob and a
/// dead zone at the bottom where the finger snapped to whichever end was nearer).
/// The dial was clever and slow: to record pouring 40 mL you dragged an arc to a
/// radius that meant 40, and to record the *same* 40 mL twice you did it again.
/// Writing `40` is faster, and it is what the old app did, which is why this exists.
///
/// Two behaviours are carried over from the dial because they were the only parts
/// of it that were doing real work:
///
/// - **It opens with the last amount for this item already written**, so logging
///   the usual dose is one tap and not a keystroke. Restock looks at the last
///   restock, consumption at the last use.
/// - **The bound is real.** You cannot consume more than the shelf holds, and a
///   restock is capped at the bottle's original size. Exceeding it explains itself
///   in the sheet rather than silently clamping the number you typed.
///
/// It returns the [ConsumptionLog] on success, or null. Callers stage undo from
/// that value; the sheet never pops the shelf or writes anything itself.
Future<ConsumptionLog?> showLogAmountSheet(
  BuildContext context,
  ItemView item, {
  LogMode mode = LogMode.consume,
}) {
  return showModalBottomSheet<ConsumptionLog>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AmountSheet(item: item, mode: mode),
  );
}

class _AmountSheet extends ConsumerStatefulWidget {
  const _AmountSheet({required this.item, required this.mode});

  final ItemView item;
  final LogMode mode;

  @override
  ConsumerState<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends ConsumerState<_AmountSheet> {
  late final TextEditingController _field = TextEditingController(
    text: _lastAmount(),
  );
  late LogMode _mode = widget.mode;
  bool _saving = false;
  String? _notice;

  ItemView get item => widget.item;

  /// The amount the person wrote last time for this kind of entry, as the dial
  /// did. A lab pours the same 50 mL a hundred times; re-typing it is the work
  /// the old app never made you do.
  String _lastAmount() {
    final logs = ref
        .read(inventoryProvider)
        .logs
        .where(
          (log) =>
              log.itemId == item.id &&
              (_mode == LogMode.restock
                  ? log.action == InventoryAction.restock
                  : log.action != InventoryAction.restock),
        )
        .toList()
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));
    if (logs.isEmpty) return '';
    final amount = logs.first.amount;
    return amount <= 0 ? '' : formatQuantity(amount);
  }

  /// What the field may reach. Consumption is capped by what is on the shelf;
  /// a restock is capped by the size the item was bought at, because logging a
  /// 5 L top-up into a 500 mL bottle is a mistake, not a restock.
  double get _bound {
    if (_mode == LogMode.consume) return item.quantity;
    final reference = item.initialQuantity > 0
        ? item.initialQuantity
        : item.quantity + 10;
    return (reference - item.quantity).clamp(1.0, double.infinity).toDouble();
  }

  double? get _amount {
    final parsed = double.tryParse(_field.text.trim().replaceAll(',', '.'));
    if (parsed == null || parsed <= 0) return null;
    // The dial's rounding rule, kept: a 450 mL bottle is logged as 40, not
    // 40.3172, but a 0.25 g weigh still needs its decimals.
    if (item.isChemical && parsed >= 10) return parsed.roundToDouble();
    return (parsed * 100).round() / 100;
  }

  double get _after => _mode == LogMode.consume
      ? (item.quantity - (_amount ?? 0)).clamp(0.0, double.infinity)
      : item.quantity + (_amount ?? 0);

  Future<void> _log() async {
    final amount = _amount;
    if (amount == null || _saving) {
      setState(() => _notice = amount == null
          ? 'write an amount first'
          : 'still saving the last one');
      return;
    }
    if (amount > _bound) {
      setState(
        () => _notice = _mode == LogMode.consume
            ? 'only ${formatQuantity(item.quantity)} ${item.unit} is left'
            : 'that bottle holds ${formatQuantity(_bound)} ${item.unit} more',
      );
      ref.read(soundServiceProvider).play(LabSound.error);
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      final log = await ref
          .read(inventoryProvider.notifier)
          .applyAction(
            itemId: item.id,
            itemType: item.kind,
            action: _mode == LogMode.restock
                ? InventoryAction.restock
                : (item.isChemical
                      ? InventoryAction.consume
                      : InventoryAction.breakage),
            amount: amount,
            note: '',
            date: DateTime.now(),
          );
      HapticFeedback.mediumImpact();
      ref.read(soundServiceProvider).play(
        _mode == LogMode.restock ? LabSound.backIn : LabSound.broke,
      );
      if (!mounted) return;
      Navigator.of(context).pop(log);
    } catch (error) {
      if (!mounted) return;
      ref.read(soundServiceProvider).play(LabSound.error);
      HapticFeedback.heavyImpact();
      // Inline, not a snackbar: the person is mid-entry, and a bar that slides
      // over the keyboard hides what they just typed.
      setState(() {
        _saving = false;
        _notice = 'that did not save — try again';
      });
    }
  }

  void _setMode(LogMode mode) {
    if (mode == _mode) return;
    HapticFeedback.selectionClick();
    // The remembered amount belongs to the other verb, so it goes with it.
    setState(() {
      _mode = mode;
      _notice = null;
      _field.text = _lastAmount();
      _field.selection = TextSelection.collapsed(offset: _field.text.length);
    });
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chalk = context.chalk;
    final amount = _amount;
    // The sheet is the board, not a panel floating above it: no radius, no
    // gradient, no blur. A single drawn rule at the top edge is what says
    // "this is a different surface" now that a shadow is not allowed to.
    return Material(
      color: Colors.transparent,
      child: ColoredBox(
        color: chalk.boardDeep,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Given a height. Every other mark in the app sits inside a
                  // bounded box, but this one is a direct child of a Column in a
                  // scroll view, and ChalkMark resolves to constraints.biggest
                  // there — infinity — which makes RenderCustomPaint throw and
                  // takes the whole sheet, plus two unrelated tests that run after
                  // it in the same file, down with it.
                  SizedBox(
                    height: 10,
                    child: ChalkMark(
                      kind: ChalkKind.line,
                      seedKey: 'sheet-rule',
                      color: chalk.hairline,
                      width: 2,
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Which way this swipe went, spelled out — the row can be swiped
                  // either way, and the sheet has to say which one it understood.
                  IntrinsicHeight(
                    child: Row(
                    children: [
                      _ModeWord(
                        label: item.isChemical ? 'consume' : 'broke',
                        icon: ChalkKind.cross,
                        selected: _mode == LogMode.consume,
                        color: chalk.pink,
                        onTap: () => _setMode(LogMode.consume),
                      ),
                      const SizedBox(width: 14),
                      _ModeWord(
                        label: 'add',
                        icon: ChalkKind.tick,
                        selected: _mode == LogMode.restock,
                        color: chalk.green,
                        onTap: () => _setMode(LogMode.restock),
                      ),
                    ],
                  ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    item.name,
                    style: ChalkType.hand(
                      chalk,
                      size: ChalkType.title,
                      color: chalk.chalk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatQuantity(item.quantity)} ${item.unit} on the shelf',
                    style: ChalkType.written(
                      chalk,
                      size: ChalkType.small,
                      color: chalk.chalkDim,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    height: 76,
                    child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextField(
                              controller: _field,
                              autofocus: true,
                              enabled: !_saving,
                              // Rebuild as the amount changes. Without it the
                              // before -> after preview and the commit button keep
                              // whatever the field was pre-filled with, so the panel
                              // shows 'log 40 as used' while you are typing 900 —
                              // the figure you are about to commit is the one thing
                              // it must never get wrong. It also clears a refusal
                              // the moment the person starts correcting it.
                              onChanged: (_) => setState(() {
                                if (_notice != null) _notice = null;
                              }),
                              keyboardType: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              textInputAction: TextInputAction.done,
                              inputFormatters: <TextInputFormatter>[
                                // r'[0-9].' is the character class [0-9] followed
                                // by "any character" — a misplaced bracket. As an
                                // allow-filter it keeps only spans matching
                                // "digit then something", so typing 900 came out as
                                // 90, and typing 9a was allowed. The class has to
                                // close after the dot.
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]'),
                                ),
                                LengthLimitingTextInputFormatter(9),
                              ],
                              onSubmitted: (_) => _log(),
                              style: ChalkType.hand(
                                chalk,
                                size: ChalkType.display,
                                color: chalk.chalk,
                              ),
                              decoration: InputDecoration(
                                // No box. The drawn rule under the figures is the
                                // field's border, the way a form on a board is a
                                // line with a number on it.
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                hintText: 'how much?',
                                hintStyle: ChalkType.hand(
                                  chalk,
                                  size: ChalkType.display,
                                  color: chalk.chalkDim,
                                ),
                              ),
                            ),
                            // A Column gives its children an unbounded height —
                            // that is the whole point of one — so a ChalkMark put
                            // directly in one resolves to infinity and throws in
                            // layout. It needs a height like this one, or an
                            // IntrinsicHeight around whatever holds it.
                            SizedBox(
                              height: 12,
                              child: ChalkMark(
                                kind: ChalkKind.line,
                                seedKey: 'amount-rule',
                                color: chalk.chalk,
                                width: 2.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          item.unit,
                          style: ChalkType.written(
                            chalk,
                            size: ChalkType.lead,
                            color: chalk.chalkDim,
                          ),
                        ),
                      ),
                    ],
                  ),
                  ),
                  const SizedBox(height: 14),
                  if (amount != null && amount <= _bound)
                    // Before → after, in the same handwriting as the rest, so the
                    // consequence of the tap is readable before the tap happens.
                    IntrinsicHeight(
                      child: Row(
                      children: [
                        Text(
                          formatQuantity(item.quantity),
                          style: ChalkType.hand(
                            chalk,
                            size: ChalkType.lead,
                            color: chalk.chalkDim,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: ChalkMark(
                              kind: ChalkKind.arrow,
                              seedKey: 'preview-arrow',
                              color: chalk.chalkDim,
                              width: 2,
                              toRight: _mode == LogMode.restock,
                            ),
                          ),
                        ),
                        ChalkNumber(
                          value: formatQuantity(_after),
                          unit: item.unit,
                          seedKey: 'preview-after',
                          size: ChalkType.lead,
                          color: _after <= 0
                              ? chalk.pink
                              : (_after <= item.threshold
                              ? chalk.yellow
                              : chalk.chalk),
                          mark: _after <= 0
                              ? ChalkNumberMark.box
                              : null,
                        ),
                      ],
                    ),
                    )
                  else
                    Text(
                      'Writes how much $_modeWord. It is not saved until you log it.',
                      style: ChalkType.written(
                        chalk,
                        size: ChalkType.small,
                        color: chalk.chalkDim,
                      ),
                    ),
                  if (_notice != null) ...[
                    const SizedBox(height: 10),
                    // IntrinsicHeight for the same reason as the rows above: this
                    // is a Column child inside a scroll view, so its height is
                    // unbounded, and Align sizes itself to constraints.biggest.
                    IntrinsicHeight(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: IntrinsicWidth(
                          child: ChalkNote(_notice!, color: chalk.pink, size: 15),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 58,
                    child: Row(
                    children: [
                      Expanded(
                        child: _LogButton(
                          label: _saving
                              ? 'logging…'
                              : 'log ${amount == null ? "" : formatQuantity(amount)} $_modeWord',
                          onTap: _saving ? null : _log,
                        ),
                      ),
                      const SizedBox(width: 14),
                      // Bounded, for the reason the shelf's filter row learned the
                      // hard way: ChalkWord draws its underline with
                      // Positioned(left: 11, right: 11), and a Row hands an
                      // un-expanded child unlimited width to resolve that against.
                      SizedBox(
                        width: 96,
                        child: ChalkWord(
                          label: 'cancel',
                          selected: false,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ],
                  ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _modeWord => _mode == LogMode.restock ? 'as added' : 'as used';
}

/// One of the two verbs, written the way the nav words are: a word with the
/// chosen one underlined. Two buttons in a row is how a dialog says "pick one";
/// a board says it with a line.
class _ModeWord extends StatelessWidget {
  const _ModeWord({
    required this.label,
    required this.icon,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final ChalkKind icon;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chalk = context.chalk;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 17,
              height: 17,
              child: ChalkMark(
                kind: icon,
                seedKey: 'mode-$label',
                color: selected ? color : chalk.chalkDim,
                width: 2,
              ),
            ),
            const SizedBox(width: 7),
            Align(
              alignment: Alignment.centerLeft,
              child: IntrinsicWidth(
                child: selected
                    ? ChalkUnderline(
                        seedKey: 'mode-$label',
                        color: color,
                        child: _text(chalk, color),
                      )
                    : _text(chalk, chalk.chalkDim),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _text(ChalkPalette chalk, Color tone) => Text(
    label,
    style: ChalkType.written(
      chalk,
      size: ChalkType.lead,
      weight: FontWeight.w700,
      color: tone,
    ),
  );
}

/// The commit action. A drawn rectangle with a word in it — the only filled
/// button left on this screen, because the thing it commits is destructive to
/// the count and deserves an edge.
class _LogButton extends StatelessWidget {
  const _LogButton({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final chalk = context.chalk;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Log this entry',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1 : .45,
          child: ChalkBox(
            seedKey: 'log-commit',
            color: chalk.chalk,
            width: 2.4,
            padding: const EdgeInsets.symmetric(vertical: 15),
            overshoot: 2.6,
            child: Center(
              child: Text(
                label,
                style: ChalkType.written(
                  chalk,
                  size: ChalkType.lead,
                  weight: FontWeight.w700,
                  color: chalk.chalk,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
