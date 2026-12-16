import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../inventory/domain/item_view.dart';
import '../../inventory/domain/models.dart';
import '../../reports/domain/monthly_report.dart';
import 'copilot_command.dart';

/// What the app should do with an answer.
enum CopilotKind {
  /// It wrote something. See [CopilotAnswer.log].
  acted,

  /// It knows the answer and is telling you.
  answered,

  /// It knows the item but not enough to act — how much, or which one.
  needsDetail,

  /// Several items fit. It will not pick for you.
  ambiguous,

  /// Nothing understood. Say so; never guess at a number.
  unsaid,
}

/// One item that matches what the person said, and how sure it is.
class CopilotMatch {
  const CopilotMatch({required this.item, required this.score});

  final ItemView item;
  final double score;
}

/// A finished answer: what to say, what to draw, what to write.
class CopilotAnswer {
  const CopilotAnswer({
    required this.kind,
    required this.speech,
    required this.command,
    this.item,
    this.from,
    this.to,
    this.amount,
    this.unit,
    this.bars = const [],
    this.options = const [],
    this.log,
    this.month,
  });

  final CopilotKind kind;

  /// What the app says back. Plain sentences, because a voice will read them.
  final String speech;

  final CopilotCommand command;
  final ItemView? item;

  /// The level before, and after. The jar animates between them; for a
  /// question they are equal and the jar simply sits at its level.
  final double? from;
  final double? to;

  /// How much to write. Null for questions.
  final double? amount;
  final String? unit;

  /// The month's heaviest draws, when the question was about usage.
  final List<UsageBar> bars;

  /// Runners-up, when it is refusing to choose.
  final List<ItemView> options;

  /// The action to perform once the person confirms — or immediately, when the
  /// setting says so.
  final CopilotLog? log;

  /// The month a usage answer is about, so the screen can step through months
  /// without the person retyping the question.
  final DateTime? month;
}

/// The write that an action answer intends to make.
class CopilotLog {
  const CopilotLog({
    required this.itemId,
    required this.kind,
    required this.action,
    required this.amount,
  });

  final String itemId;
  final ItemKind kind;
  final InventoryAction action;
  final double amount;
}

/// Turns a [CopilotCommand] into an answer.
///
/// Pure: no providers, no database, no clock beyond the one passed in. Every
/// sentence the agent can say is reachable from a test.
abstract final class CopilotBrain {
  /// Below this, the app says it does not know the item.
  static const double _sure = 0.55;

  /// Two items this close together means the sentence was genuinely ambiguous.
  static const double _tie = 0.06;

  // ---------------------------------------------------------------- matching

  /// Items that answer to [query], best first.
  static List<CopilotMatch> matches(
    String query,
    List<ItemView> items, {
    int limit = 4,
  }) {
    if (query.trim().isEmpty) return const [];
    final scored = items
        .map((item) => CopilotMatch(item: item, score: _score(query, item)))
        .where((match) => match.score > 0)
        .toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.item.name.compareTo(b.item.name);
      });
    return scored.take(limit).toList();
  }

  /// How well one item answers to a phrase. Name beats formula beats a partial
  /// word match; nothing here is fuzzy in the edit-distance sense, because
  /// "close enough" is not a standard an inventory should act on.
  static double _score(String query, ItemView item) {
    final q = _clean(query);
    if (q.isEmpty) return 0;
    final name = _clean(item.name);
    final sub = _clean(item.subtitle);
    final nameWords = name.split(' ');
    final subWords = sub.split(' ');

    if (q == name || q == sub) return 1;
    if (name.startsWith(q)) return .92;
    if (sub == q) return .9;
    if (name.contains(q)) return .85;

    final words = q.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return 0;
    var hits = 0;
    for (final word in words) {
      if (_hits(word, nameWords, subWords)) hits++;
    }
    return (hits / words.length) * .8;
  }

  static bool _hits(String word, List<String> nameWords, List<String> subWords) {
    final singular =
        word.length > 3 && word.endsWith('s') ? word.substring(0, word.length - 1) : word;
    bool fits(String candidate) {
      if (candidate.isEmpty) return false;
      if (candidate == singular) return true;
      if (singular.length < 3 || candidate.length < 3) return false;
      return candidate.startsWith(singular) || singular.startsWith(candidate);
    }

    // A formula is short and exact: 'hcl', 'naoh', 'cuso4'.
    if (subWords.any((w) => w == word || w == singular)) return true;
    return nameWords.any(fits);
  }

  static String _clean(String text) {
    final lower = text.toLowerCase();
    var out = '';
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      out += RegExp(r'[a-z0-9]').hasMatch(char) ? char : ' ';
    }
    return out.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  // ---------------------------------------------------------------- answers

  /// The whole agent: command in, answer out.
  static CopilotAnswer respond({
    required CopilotCommand command,
    required List<ItemView> items,
    required List<Chemical> chemicals,
    required List<Apparatus> apparatus,
    required List<ConsumptionLog> logs,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final hits = matches(command.query, items);
    final best = hits.isEmpty ? null : hits.first;
    final runnerUp = hits.length > 1 ? hits[1] : null;
    final tied = best != null &&
        runnerUp != null &&
        best.score - runnerUp.score < _tie &&
        best.score >= _sure;

    switch (command.intent) {
      case CopilotIntent.consume:
      case CopilotIntent.restock:
        return _act(command, best, tied ? hits : const []);

      case CopilotIntent.checkStock:
        return _stock(command, best, runnerUp, tied ? hits : const [], items);

      case CopilotIntent.checkUsage:
        return _usage(
          command,
          best: best,
          chemicals: chemicals,
          apparatus: apparatus,
          logs: logs,
          clock: clock,
        );

      case CopilotIntent.checkLow:
        return _short(items, command, ordering: false);

      case CopilotIntent.checkOrder:
        return _short(items, command, ordering: true);

      case CopilotIntent.unknown:
        return CopilotAnswer(
          kind: CopilotKind.unsaid,
          command: command,
          speech: command.raw.trim().isEmpty
              ? 'Ask me something, or tell me what you used.'
              : 'I did not understand "${command.raw.trim()}". '
                  'Try "used 200 mL of HCl", "how much ethanol", '
                  'or "what did we use last month".',
        );
    }
  }

  // ------------------------------------------------------------------ verbs

  static CopilotAnswer _act(
    CopilotCommand command,
    CopilotMatch? best,
    List<CopilotMatch> tied,
  ) {
    final restocking = command.intent == CopilotIntent.restock;

    if (tied.isNotEmpty) {
      return CopilotAnswer(
        kind: CopilotKind.ambiguous,
        command: command,
        speech: 'Which one? '
            '${tied.take(3).map((m) => m.item.name).join(", or ")}.',
        options: tied.take(3).map((m) => m.item).toList(),
      );
    }
    if (best == null || best.score < _sure) {
      return CopilotAnswer(
        kind: CopilotKind.needsDetail,
        command: command,
        speech: command.query.isEmpty
            ? 'Which item? Say its name — "used 200 mL of hydrochloric acid".'
            : 'Nothing here is called "${command.query.trim()}".',
      );
    }

    final item = best.item;
    final said = command.amount;
    if (said == null || said <= 0) {
      return CopilotAnswer(
        kind: CopilotKind.needsDetail,
        command: command,
        item: item,
        speech: 'How much of ${item.name}? '
            'It is counted in ${item.unit}.',
      );
    }

    var amount = said;
    if (command.unit != null && command.unit != item.unit) {
      final converted = CopilotParser.convert(said, command.unit!, item.unit);
      if (converted == null) {
        return CopilotAnswer(
          kind: CopilotKind.needsDetail,
          command: command,
          item: item,
          speech: '${item.name} is counted in ${item.unit}, '
              'so I did not log ${formatQuantity(said)} ${command.unit}.',
        );
      }
      amount = converted;
    }

    final from = item.quantity;
    if (!restocking && amount > from) {
      return CopilotAnswer(
        kind: CopilotKind.answered,
        command: command,
        item: item,
        from: from,
        to: from,
        speech: 'Only ${formatQuantity(from)} ${item.unit} of ${item.name} '
            'is left, so I did not log ${formatQuantity(amount)}.',
      );
    }

    final to = restocking ? from + amount : from - amount;
    return CopilotAnswer(
      kind: CopilotKind.acted,
      command: command,
      item: item,
      from: from,
      to: to,
      amount: amount,
      unit: item.unit,
      speech: '${item.name} · ${formatQuantity(from)} → ${formatQuantity(to)} '
          '${item.unit}',
      log: CopilotLog(
        itemId: item.id,
        kind: item.kind,
        // Apparatus is not "consumed" — it is broken. The app already
        // words it that way, and a beaker's disappearance should be recorded
        // as damage, not usage.
        action: restocking
            ? InventoryAction.restock
            : (item.isChemical
                ? InventoryAction.consume
                : InventoryAction.breakage),
        amount: amount,
      ),
    );
  }

  // ----------------------------------------------------------------- nouns

  static CopilotAnswer _stock(
    CopilotCommand command,
    CopilotMatch? best,
    CopilotMatch? runnerUp,
    List<CopilotMatch> tied,
    List<ItemView> items,
  ) {
    if (tied.isNotEmpty) {
      return CopilotAnswer(
        kind: CopilotKind.ambiguous,
        command: command,
        speech: 'Which one? '
            '${tied.take(3).map((m) => m.item.name).join(", or ")}.',
        options: tied.take(3).map((m) => m.item).toList(),
      );
    }

    if (best == null || best.score < _sure) {
      if (command.query.trim().isEmpty) {
        final low = _shortList(items);
        final chemicals = items.where((i) => i.isChemical).length;
        final apparatus = items.length - chemicals;
        return CopilotAnswer(
          kind: CopilotKind.answered,
          command: command,
          speech: low.isEmpty
              ? 'Everything is in stock: $chemicals chemicals and '
                  '$apparatus pieces of apparatus.'
              : '${low.length} need ordering: '
                  '${low.take(3).map((i) => i.name).join(", ")}'
                  '${low.length > 3 ? " and ${low.length - 3} more" : ""}.',
        );
      }
      final close = matches(command.query, items, limit: 2);
      return CopilotAnswer(
        kind: CopilotKind.unsaid,
        command: command,
        speech: close.isEmpty
            ? 'Nothing here is called "${command.query.trim()}".'
            : 'Nothing is called "${command.query.trim()}". '
                'Did you mean ${close.first.item.name}?',
      );
    }

    final item = best.item;
    final metrics = item.metrics;
    final buffer = StringBuffer(
      '${item.name}: ${formatQuantity(item.quantity)} ${item.unit} left',
    );
    if (item.initialQuantity > 0) {
      buffer.write(
        ' — ${(metrics.fill * 100).round()} % of the '
        '${formatQuantity(item.initialQuantity)} ${item.unit} you started with',
      );
    }
    buffer.write('. ');
    if (metrics.isEmpty) {
      buffer.write('It is empty. ');
    } else if (metrics.signal == StockSignal.order) {
      buffer.write('That is below the order level. ');
    }
    if (metrics.hasLimit) {
      buffer.write(
        'You order it at ${formatQuantity(item.threshold)} ${item.unit}.',
      );
    } else {
      buffer.write('No order level is set for it yet.');
    }

    return CopilotAnswer(
      kind: CopilotKind.answered,
      command: command,
      item: item,
      from: item.quantity,
      to: item.quantity,
      unit: item.unit,
      options: runnerUp == null || runnerUp.score < _sure
          ? const []
          : [runnerUp.item],
      speech: buffer.toString(),
    );
  }

  static CopilotAnswer _usage(
    CopilotCommand command, {
    required CopilotMatch? best,
    required List<Chemical> chemicals,
    required List<Apparatus> apparatus,
    required List<ConsumptionLog> logs,
    required DateTime clock,
  }) {
    final month = command.month ?? DateTime(clock.year, clock.month, 1);
    final chem = buildMonthlyReport(
      kind: ItemKind.chemical,
      chemicals: chemicals,
      apparatus: apparatus,
      logs: logs,
      month: month,
    );
    final app = buildMonthlyReport(
      kind: ItemKind.apparatus,
      chemicals: chemicals,
      apparatus: apparatus,
      logs: logs,
      month: month,
    );

    final bars = [...chem.usageBars(), ...app.usageBars()]
      ..sort((a, b) => b.share.compareTo(a.share));
    final top = bars.take(5).toList();
    final label = DateFormat('MMMM yyyy').format(month);
    final events = chem.events + app.events;
    final items = chem.itemsConsumed + app.itemsConsumed;

    // "How much HCl did we use" — one item's own number, not the shelf total.
    if (best != null && best.score >= _sure) {
      final row = [...chem.rows, ...app.rows].where(
        (r) => r.id == best.item.id,
      );
      if (row.isEmpty || row.first.used <= 0) {
        return CopilotAnswer(
          kind: CopilotKind.answered,
          command: command,
          item: best.item,
          bars: top,
          month: month,
          speech: 'No ${best.item.name} was logged in $label.',
        );
      }
      final used = row.first;
      final buffer = StringBuffer(
        'You used ${formatQuantity(used.used)} ${used.unit} of '
        '${best.item.name} in $label',
      );
      buffer.write(used.added > 0
          ? ', and restocked ${formatQuantity(used.added)} ${used.unit}.'
          : '.');
      return CopilotAnswer(
        kind: CopilotKind.answered,
        command: command,
        item: best.item,
        bars: top,
        month: month,
        speech: buffer.toString(),
      );
    }

    if (events == 0) {
      return CopilotAnswer(
        kind: CopilotKind.answered,
        command: command,
        bars: const [],
        month: month,
        speech: 'Nothing was logged in $label.',
      );
    }

    final first = top.isEmpty
        ? ''
        : ' Most used: ${top.first.row.name} '
            '(${formatQuantity(top.first.row.used)} ${top.first.unit}).';
    return CopilotAnswer(
      kind: CopilotKind.answered,
      command: command,
      bars: top,
      month: month,
      speech: 'In $label: $events '
          '${events == 1 ? "log" : "logs"} across $items '
          '${items == 1 ? "item" : "items"}.$first',
    );
  }

  // ------------------------------------------------------------------ lists

  /// Items at or below their order level, emptiest first.
  static List<ItemView> _shortList(List<ItemView> items) {
    final short = items.where((item) {
      final metrics = item.metrics;
      return metrics.isEmpty || metrics.signal == StockSignal.order;
    }).toList()
      ..sort((a, b) => a.metrics.fill.compareTo(b.metrics.fill));
    return short;
  }

  static CopilotAnswer _short(
    List<ItemView> items,
    CopilotCommand command, {
    required bool ordering,
  }) {
    final short = _shortList(items);
    if (short.isEmpty) {
      return CopilotAnswer(
        kind: CopilotKind.answered,
        command: command,
        speech: 'Nothing is low. Every item is above its order level.',
      );
    }
    final described = short
        .take(4)
        .map((i) => '${i.name} '
            '(${formatQuantity(i.quantity)} ${i.unit})')
        .join(', ');
    final rest = short.length > 4 ? ' and ${short.length - 4} more' : '';
    return CopilotAnswer(
      kind: CopilotKind.answered,
      command: command,
      speech: ordering
          ? 'Order ${short.length}: $described$rest.'
          : '${short.length} ${short.length == 1 ? "item is" : "items are"} '
              'low: $described$rest.',
      options: short.take(4).toList(),
    );
  }
}
