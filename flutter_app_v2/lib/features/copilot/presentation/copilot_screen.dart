import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../../app/providers.dart';
import '../../../core/motion.dart';
import '../../../core/sound/sound_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/glass_jar.dart';
import '../../../core/widgets/jar_metrics.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../reports/presentation/usage_bars.dart';
import '../domain/copilot_brain.dart';
import '../domain/copilot_command.dart';

/// The Talking Shelf.
///
/// You say a sentence; the app changes its mind out loud. Not a chat window:
/// an answer is a jar that drains, a month's bars filling in, a number counting
/// down — the sentence underneath is only the caption.
///
/// Everything runs on the phone. The grammar is pure Dart, the speech comes
/// from the device's own recogniser where it has an offline one, and nothing
/// is sent anywhere.
class CopilotScreen extends ConsumerStatefulWidget {
  const CopilotScreen({super.key});

  /// Rises from the bottom like a sheet, because that is what it is: a
  /// conversation you pull up over whatever you were doing.
  static Route<void> route() {
    return PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, animation, secondaryAnimation) =>
          const CopilotScreen(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (LabMotion.reduced(context)) return child;
        final curve = CurvedAnimation(
          parent: animation,
          curve: LabMotion.enterCurve,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, .06),
              end: Offset.zero,
            ).animate(curve),
            child: child,
          ),
        );
      },
    );
  }

  @override
  ConsumerState<CopilotScreen> createState() => _CopilotScreenState();
}

class _CopilotScreenState extends ConsumerState<CopilotScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];

  /// Kept across turns so the recogniser only initialises once.
  final _speech = stt.SpeechToText();
  bool _ready = false;
  bool _listening = false;
  String _heard = '';
  String? _notice;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _stopListening();
    super.dispose();
  }

  // ------------------------------------------------------------------ voice

  Future<void> _talk() async {
    if (_listening) {
      await _stopListening();
      return;
    }
    setState(() => _notice = null);

    if (!_ready) {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted) return;
          if (status == stt.SpeechToText.doneStatus ||
              status == stt.SpeechToText.notListeningStatus) {
            setState(() => _listening = false);
          }
        },
        onError: (error) {
          if (!mounted) return;
          setState(() {
            _listening = false;
            _notice = _hearError(error.errorMsg);
          });
        },
      );
      if (!mounted) return;
      if (!ok) {
        setState(
          () => _notice = 'This phone has no speech recognition. '
              'Type the sentence instead — the same words work.',
        );
        return;
      }
      _ready = true;
    }

    setState(() {
      _listening = true;
      _heard = '';
    });

    // On-device first: a lab's stock is nobody else's business. If the phone
    // has no offline recogniser the plugin errors, and the user is told rather
    // than silently traded to a server.
    await _speech.listen(
      onResult: (result) {
        if (!mounted) return;
        setState(() => _heard = result.recognizedWords);
        if (result.finalResult) {
          setState(() => _listening = false);
          _submit(result.recognizedWords);
        }
      },
      listenOptions: stt.SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        onDevice: true,
      ),
    );
  }

  String _hearError(String raw) {
    if (raw.contains('no_match')) return 'I did not catch that. Try again.';
    if (raw.contains('insufficient_permissions')) {
      return 'Microphone permission is off. Allow it in Settings, '
          'or type instead.';
    }
    if (raw.contains('network')) {
      return 'On-device speech is not installed on this phone. '
          'Typing works the same.';
    }
    return 'The microphone stopped listening. Try again, or type.';
  }

  Future<void> _stopListening() async {
    if (!_listening) return;
    await _speech.stop();
    if (mounted) setState(() => _listening = false);
  }

  // ------------------------------------------------------------------- ask

  Future<void> _submit(String text) async {
    final said = text.trim();
    if (said.isEmpty) return;
    _input.clear();
    await _run(said, CopilotParser.parse(said));
  }

  /// A chip tapped instead of a word: the same sentence, with the item they
  /// picked in place of the one it could not choose between.
  Future<void> _pick(String said, ItemView item) async {
    final base = CopilotParser.parse(said);
    await _run(
      '$said · ${item.name}',
      CopilotCommand(
        intent: base.intent,
        raw: base.raw,
        amount: base.amount,
        unit: base.unit,
        query: item.name,
        month: base.month,
      ),
    );
  }

  Future<void> _run(String said, CopilotCommand command) async {
    final state = ref.read(inventoryProvider);
    final items = <ItemView>[
      ...state.chemicals.map(ItemView.fromChemical),
      ...state.apparatus.map(ItemView.fromApparatus),
    ];
    final answer = CopilotBrain.respond(
      command: command,
      items: items,
      chemicals: state.chemicals,
      apparatus: state.apparatus,
      logs: state.logs,
    );

    // The whole point of the agent: it acts. One sentence in, one record out,
    // with the sentence itself stored as the note so the change can be
    // explained a month later.
    ConsumptionLog? written;
    var shown = answer;
    final intent = answer.log;
    if (intent != null) {
      try {
        written = await ref.read(inventoryProvider.notifier).applyAction(
          itemId: intent.itemId,
          itemType: intent.kind,
          action: intent.action,
          amount: intent.amount,
          note: 'Said: "$said"',
          date: DateTime.now(),
        );
        ref.read(soundServiceProvider).play(
          intent.action == InventoryAction.restock
              ? LabSound.backIn
              : LabSound.broke,
        );
      } catch (error) {
        ref.read(soundServiceProvider).play(LabSound.error);
        shown = CopilotAnswer(
          kind: CopilotKind.unsaid,
          command: command,
          speech: error is StateError
              ? error.message
              : 'That did not go through. Nothing was changed.',
        );
      }
    }

    if (!mounted) return;
    setState(() {
      _turns.add(_Turn(said, shown, log: written));
      _heard = '';
    });
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        // Zero, not maxScrollExtent: the list is reversed.
        0,
        duration: LabMotion.of(context, LabMotion.standard),
        curve: LabMotion.enterCurve,
      );
    });
  }

  /// Another month, same question. Replaces the answer rather than piling up
  /// turns: "what did we use in September" was the question all along.
  Future<void> _shiftMonth(_Turn turn, int delta) async {
    final current = turn.answer.month;
    if (current == null) return;
    final next = DateTime(current.year, current.month + delta, 1);
    final now = DateTime.now();
    if (next.isAfter(DateTime(now.year, now.month, 1))) return;

    final base = CopilotParser.parse(turn.said);
    final state = ref.read(inventoryProvider);
    final answer = CopilotBrain.respond(
      command: CopilotCommand(
        intent: base.intent,
        raw: base.raw,
        amount: base.amount,
        unit: base.unit,
        query: base.query,
        month: next,
      ),
      items: [
        ...state.chemicals.map(ItemView.fromChemical),
        ...state.apparatus.map(ItemView.fromApparatus),
      ],
      chemicals: state.chemicals,
      apparatus: state.apparatus,
      logs: state.logs,
    );

    if (!mounted) return;
    HapticFeedback.selectionClick();
    setState(() => turn.answer = answer);
  }

  Future<void> _undo(_Turn turn) async {
    final log = turn.log;
    if (log == null) return;
    try {
      await ref.read(inventoryProvider.notifier).undoAction(log);
      ref.read(soundServiceProvider).play(LabSound.undo);
    } catch (_) {
      ref.read(soundServiceProvider).play(LabSound.error);
      rethrow;
    }
    if (!mounted) return;
    setState(() => turn.undone = true);
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final aside = context.aside;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            _header(lab, aside),
            Expanded(
              child: _turns.isEmpty
                  ? _opening(lab, aside)
                  // Reversed: the newest exchange sits against the talk bar
                  // and the thread grows upward, so a short conversation is a
                  // conversation rather than two lines in an empty room.
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                      itemCount: _turns.length,
                      itemBuilder: (context, index) {
                        final turn = _turns[_turns.length - 1 - index];
                        return Padding(
                          padding: const EdgeInsets.only(top: 22),
                          child: _TurnView(
                            key: ValueKey(turn),
                            turn: turn,
                            onUndo: () => _undo(turn),
                            onPick: (item) => _pick(turn.said, item),
                            onMonth: turn.answer.month == null
                                ? null
                                : (delta) => _shiftMonth(turn, delta),
                            canForward: _canStepForward(turn),
                          ),
                        );
                      },
                    ),
            ),
            if (_notice != null) _noticeLine(lab),
            if (_listening) _heardLine(lab, aside),
            _talkBar(lab),
          ],
        ),
      ),
    );
  }

  /// The future has no usage in it yet, so the forward arrow stops at the
  /// current month.
  bool _canStepForward(_Turn turn) {
    final month = turn.answer.month;
    if (month == null) return false;
    final now = DateTime.now();
    final next = DateTime(month.year, month.month + 1, 1);
    return !next.isAfter(DateTime(now.year, now.month, 1));
  }

  Widget _header(LabPalette lab, TextStyle aside) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 10, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Copilot',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: lab.ink,
                    letterSpacing: -.3,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'on this phone — nothing leaves it',
                  style: aside.copyWith(fontSize: 15, color: lab.soft),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.close_rounded, color: lab.soft),
            tooltip: 'Close',
          ),
        ],
      ),
    );
  }

  Widget _opening(LabPalette lab, TextStyle aside) {
    const examples = [
      'how much HCl do we have',
      'used 200 mL of HCl',
      'what did we use last month  ',
      "what's low",
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
      children: [
        const SizedBox(height: 30),
        Text(
          'Say what you did.',
          style: TextStyle(
            fontSize: 30,
            height: 1.1,
            fontWeight: FontWeight.w600,
            color: lab.ink,
            letterSpacing: -.6,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'It writes the entry, or answers — and the answer moves.',
          style: aside.copyWith(fontSize: 17, color: lab.soft),
        ),
        const SizedBox(height: 26),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final example in examples)
              ActionChip(
                label: Text(example.trim()),
                onPressed: () => _submit(example),
                backgroundColor: lab.card,
                side: BorderSide(color: lab.hair),
                labelStyle: TextStyle(fontSize: 13, color: lab.ink),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _noticeLine(LabPalette lab) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 14, color: lab.clay),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _notice!,
              style: TextStyle(fontSize: 12.5, color: lab.clay),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heardLine(LabPalette lab, TextStyle aside) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
      child: Text(
        _heard.isEmpty ? 'Listening…' : _heard,
        style: aside.copyWith(
          fontSize: 19,
          color: _heard.isEmpty ? lab.soft : lab.ink,
        ),
      ),
    );
  }

  Widget _talkBar(LabPalette lab) {
    final listening = _listening;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
      decoration: BoxDecoration(
        color: lab.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: listening ? lab.sage : lab.hair),
      ),
      child: Row(
        children: [
          _MicButton(listening: listening, onTap: _talk),
          const SizedBox(width: 4),
          Expanded(
            child: TextField(
              controller: _input,
              textInputAction: TextInputAction.send,
              onSubmitted: _submit,
              style: TextStyle(fontSize: 15, color: lab.ink),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: listening ? 'Listening…' : 'use 200 mL of HCl',
                hintStyle: TextStyle(fontSize: 15, color: lab.soft),
              ),
            ),
          ),
          _SendButton(onTap: () => _submit(_input.text)),
        ],
      ),
    );
  }
}

/// One thing said, and what came of it.
class _Turn {
  _Turn(this.said, this.answer, {this.log});

  final String said;

  /// Replaced in place when a month is stepped: the question did not change,
  /// only the month it was asked about.
  CopilotAnswer answer;

  /// The record written, when the sentence changed something.
  final ConsumptionLog? log;
  bool undone = false;
}

class _TurnView extends StatelessWidget {
  const _TurnView({
    required this.turn,
    required this.onUndo,
    required this.onPick,
    required this.onMonth,
    required this.canForward,
    super.key,
  });

  final _Turn turn;
  final VoidCallback onUndo;
  final ValueChanged<ItemView> onPick;

  /// Null when the answer is not about a month.
  final ValueChanged<int>? onMonth;
  final bool canForward;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final answer = turn.answer;
    final jar = answer.item != null && answer.from != null && answer.to != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Your words, in their own bubble: it reads as a note you made, not
        // a message you sent to a machine.
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 7),
            decoration: BoxDecoration(
              color: lab.bone,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: lab.hair),
            ),
            child: Text(
              turn.said,
              textAlign: TextAlign.right,
              style: context.aside.copyWith(fontSize: 18, color: lab.ink),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (jar)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _JarVerdict(turn: turn),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WriteIn(
                      child: Text(
                        answer.speech,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.35,
                          color: lab.ink,
                        ),
                      ),
                    ),
                    if (turn.log != null) ...[
                      const SizedBox(height: 8),
                      _UndoLine(turn: turn, onUndo: onUndo),
                    ],
                  ],
                ),
              ),
            ],
          )
        else
          WriteIn(
            child: Text(
              answer.speech,
              style: TextStyle(
                fontSize: 16.5,
                height: 1.4,
                color: answer.kind == CopilotKind.unsaid ? lab.soft : lab.ink,
              ),
            ),
          ),
        if (answer.month != null && onMonth != null) ...[
          const SizedBox(height: 10),
          _MonthStepper(
            month: answer.month!,
            canForward: canForward,
            onShift: onMonth!,
          ),
        ],
        if (answer.bars.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            decoration: BoxDecoration(
              color: lab.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: lab.hair),
            ),
            // Keyed by month: the bars are rebuilt, so stepping to another
            // month refills them instead of leaving September's lengths under
            // October's numbers.
            child: UsageBars(
              key: ValueKey<DateTime?>(answer.month),
              bars: answer.bars,
              title: 'MOST USED',
            ),
          ),
        ],
        if (answer.options.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in answer.options)
                ActionChip(
                  label: Text(item.name),
                  onPressed: () => onPick(item),
                  backgroundColor: lab.card,
                  side: BorderSide(color: lab.hair),
                  labelStyle: TextStyle(fontSize: 13, color: lab.ink),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The jar, plus the count from what it was to what it is.
///
/// This is the whole agent in one widget: you see the level go down and the
/// number go with it, at the same time, after the record already exists.
class _JarVerdict extends StatelessWidget {
  const _JarVerdict({required this.turn});

  final _Turn turn;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final answer = turn.answer;
    final item = answer.item!;
    final from = answer.from!;
    final to = turn.undone ? from : answer.to!;
    final span = LabMotion.reduced(context)
        ? Duration.zero
        : const Duration(milliseconds: 720);

    return Container(
      width: 108,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: lab.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: lab.hair),
      ),
      child: Column(
        children: [
          // The jar is told the new level once; its own wave does the settling.
          GlassJar(
            metrics: jarMetrics(
              quantity: to,
              initialQuantity: item.initialQuantity,
              threshold: item.threshold,
              piecewise: item.piecewise,
            ),
            width: 44,
            height: 58,
            semanticLabel: '${item.name} at ${formatQuantity(to)} '
                '${item.unit}',
          ),
          const SizedBox(height: 8),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: from, end: to),
            duration: span,
            curve: LabMotion.enterCurve,
            builder: (context, value, child) => Text(
              formatQuantity(value),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: lab.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Text(
            item.unit,
            style: TextStyle(fontSize: 11, color: lab.soft),
          ),
        ],
      ),
    );
  }
}

/// Which month the answer is about, and the two ways out of it.
class _MonthStepper extends StatelessWidget {
  const _MonthStepper({
    required this.month,
    required this.canForward,
    required this.onShift,
  });

  final DateTime month;
  final bool canForward;
  final ValueChanged<int> onShift;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Row(
      children: [
        _Chevron(
          icon: Icons.chevron_left_rounded,
          label: 'Previous month',
          onTap: () => onShift(-1),
        ),
        Expanded(
          child: Text(
            DateFormat('MMMM yyyy').format(month),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              letterSpacing: .3,
              fontWeight: FontWeight.w600,
              color: lab.soft,
            ),
          ),
        ),
        _Chevron(
          icon: Icons.chevron_right_rounded,
          label: 'Next month',
          onTap: canForward ? () => onShift(1) : null,
        ),
      ],
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: lab.hair),
          ),
          child: Icon(icon, size: 18, color: enabled ? lab.ink : lab.hair),
        ),
      ),
    );
  }
}

class _UndoLine extends StatelessWidget {
  const _UndoLine({required this.turn, required this.onUndo});

  final _Turn turn;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    if (turn.undone) {
      return Text(
        'Undone',
        style: context.aside.copyWith(fontSize: 15, color: lab.soft),
      );
    }
    final at = turn.log?.loggedAt ?? DateTime.now();
    return Row(
      children: [
        Text(
          'logged ${DateFormat('HH:mm').format(at)}',
          style: TextStyle(fontSize: 12, color: lab.soft),
        ),
        const SizedBox(width: 10),
        TextButton(
          onPressed: onUndo,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(0, 26),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: lab.clay,
          ),
          child: const Text('Undo', style: TextStyle(fontSize: 12.5)),
        ),
      ],
    );
  }
}

class _MicButton extends StatefulWidget {
  const _MicButton({required this.listening, required this.onTap});

  final bool listening;
  final VoidCallback onTap;

  @override
  State<_MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<_MicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.listening) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _MicButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.listening && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.listening && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final listening = widget.listening;
    final reduce = LabMotion.reduced(context);

    return Semantics(
      button: true,
      label: listening ? 'Stop listening' : 'Speak instead of typing',
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) {
            // The controller used to drive a violet drop shadow, and deleting the
            // shadow left this animation running to change nothing at all — a
            // repaint every frame for the life of a listening session. Rather
            // than leave that, the pulse now does what it was trying to say: a
            // listening ring breathes. Rule 4 bans glow, not motion, and reduced
            // motion pins it to the still value, which is what `reduce` is for.
            final breath = reduce || !listening ? 0.0 : _pulse.value;
            return Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: listening ? lab.sage : lab.bone,
                border: Border.all(
                  color: listening
                      ? lab.sage.withValues(alpha: 0.45 + 0.55 * breath)
                      : lab.hair,
                  width: listening ? 1.5 + breath : 1,
                ),
              ),
              child: Icon(
                listening ? Icons.graphic_eq_rounded : Icons.mic_none_rounded,
                size: 20,
                color: listening ? lab.bone : lab.ink,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Semantics(
      button: true,
      label: 'Send',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          margin: const EdgeInsets.only(left: 2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: lab.ink,
          ),
          child: Icon(
            Icons.arrow_upward_rounded,
            size: 19,
            color: lab.bone,
          ),
        ),
      ),
    );
  }
}
