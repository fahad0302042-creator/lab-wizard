/// What a spoken or typed sentence means, reduced to something a database
/// can act on.
///
/// This is a grammar, not a language model. It knows the vocabulary of a lab —
/// six verbs, a dozen units, the twelve months — and refuses anything outside
/// it rather than guessing. That trade is deliberate: a small on-device model
/// would understand "a beaker's worth of acid" and also occasionally invent a
/// number, and an invented number in an inventory log is worse than an honest
/// "I didn't catch that".
///
/// Everything here is pure Dart with no clock, no storage and no Flutter, so
/// the whole vocabulary is provable in CI without a phone.
library;

/// What the person wants done.
enum CopilotIntent {
  /// Take stock out: use, pour, break, spend.
  consume,

  /// Put stock back: restock, add, receive, refill.
  restock,

  /// "How much HCl do we have?"
  checkStock,

  /// "What did we use in October?", "how much did we use 2 months ago?"
  checkUsage,

  /// "What's low?", "what's running out?"
  checkLow,

  /// "What should I order?"
  checkOrder,

  /// Nothing recognised. The app should say so rather than guess.
  unknown,
}

/// One sentence, parsed.
class CopilotCommand {
  const CopilotCommand({
    required this.intent,
    required this.raw,
    this.amount,
    this.unit,
    this.query = '',
    this.month,
  });

  final CopilotIntent intent;
  final String raw;

  /// The number they said, before any unit conversion. Null when they only
  /// asked a question.
  final double? amount;

  /// The unit they said, normalised to how the app writes it ('mL', 'g').
  /// Null when they said a bare number ("use 200 of the hcl").
  final String? unit;

  /// What they named, with the verbs, numbers, months and filler stripped:
  /// 'hcl', 'sodium hydroxide', 'beaker'.
  final String query;

  /// The month a usage question is about, always the first of the month.
  /// Null means "they didn't say".
  final DateTime? month;

  bool get isAction =>
      intent == CopilotIntent.consume || intent == CopilotIntent.restock;

  bool get understood => intent != CopilotIntent.unknown;

  @override
  String toString() =>
      'CopilotCommand($intent, amount: $amount, unit: $unit, '
      'query: "$query", month: $month)';
}

abstract final class CopilotParser {
  // ------------------------------------------------------------------ words

  /// The verbs that take stock out. `use` doubles as a noun in "what did we
  /// use", so the question check runs before the verb check.
  static const Set<String> consumeVerbs = {
    'use', 'uses', 'used', 'using', //
    'consume', 'consumes', 'consumed', 'consuming',
    'take', 'takes', 'took', 'taken', 'taking',
    'pour', 'pours', 'poured', 'pouring',
    'spend', 'spent', 'spending',
    'break', 'breaks', 'broke', 'broken', 'breaking',
    'damage', 'damages', 'damaged', 'damaging',
    'empty', 'emptied', 'finish', 'finished', 'finishing',
    'lost', 'lose',
  };

  static const Set<String> restockVerbs = {
    'restock', 'restocks', 'restocked', 'restocking', //
    'add', 'adds', 'added', 'adding',
    'receive', 'received', 'receiving',
    'buy', 'bought', 'buying',
    'refill', 'refilled', 'refilling',
    'replenish', 'replenished',
    'top', 'topped', 'topping',
    'delivered', 'arrived',
  };

  static const Set<String> lowWords = {
    'low', 'running', 'reorder', 'shortage', 'almost', 'nearly',
  };

  static const Set<String> orderWords = {
    'order', 'ordering', 'shopping', 'purchase', 'procure',
  };

  static const Set<String> usageWords = {
    'usage', 'history', 'report', 'consumed', 'used', 'use', 'spent',
  };

  static const Set<String> questionStarts = {
    'how', 'what', 'whats', 'which', 'when', 'where', 'who', //
    'do', 'did', 'does', 'is', 'are', 'can', 'show', 'tell', 'list',
    'give', 'find', 'any', 'much', 'many',
  };

  /// Words that never help identify an item.
  static const Set<String> filler = {
    'a', 'an', 'the', 'of', 'some', 'in', 'on', 'from', 'for', 'to', 'at', //
    'we', 'i', 'me', 'my', 'our', 'us', 'you', 'it', 'its', 'this', 'that',
    'have', 'has', 'had', 'do', 'does', 'did', 'is', 'are', 'was', 'were',
    'there', 'please', 'now', 'left', 'remaining', 'much', 'many', 'more',
    'what', 'whats', 'how', 'which', 'when', 'where', 'tell', 'show', 'give',
    'and', 'or', 'than', 'about', 'approx', 'approximately', 'roughly',
    'month', 'months', 'last', 'ago', 'today', 'yesterday', 'week', 'weeks',
    'stock', 'quantity', 'amount', 'total', 'altogether', 'again', 'just',
    'list', 'check', 'see', 'know', 'need', 'want', 'got', 'get', 'still',
  };

  /// Singular → canonical, for the units the app writes.
  static const Map<String, String> units = {
    'ml': 'mL', 'mls': 'mL', 'mil': 'mL', 'mils': 'mL',
    'milliliter': 'mL', 'milliliters': 'mL',
    'millilitre': 'mL', 'millilitres': 'mL',
    'l': 'L', 'lt': 'L', 'ltr': 'L', 'ltrs': 'L',
    'liter': 'L', 'liters': 'L', 'litre': 'L', 'litres': 'L',
    'g': 'g', 'gm': 'g', 'gms': 'g', 'gram': 'g', 'grams': 'g',
    'kg': 'kg', 'kgs': 'kg', 'kilo': 'kg', 'kilos': 'kg',
    'kilogram': 'kg', 'kilograms': 'kg',
    'mg': 'mg', 'milligram': 'mg', 'milligrams': 'mg',
    'pcs': 'pcs', 'pc': 'pcs', 'piece': 'pcs', 'pieces': 'pcs',
    'unit': 'pcs', 'units': 'pcs', 'nos': 'pcs',
  };

  static const Map<String, int> months = {
    'january': 1, 'jan': 1,
    'february': 2, 'feb': 2,
    'march': 3, 'mar': 3,
    'april': 4, 'apr': 4,
    'may': 5,
    'june': 6, 'jun': 6,
    'july': 7, 'jul': 7,
    'august': 8, 'aug': 8,
    'september': 9, 'sep': 9, 'sept': 9,
    'october': 10, 'oct': 10,
    'november': 11, 'nov': 11,
    'december': 12, 'dec': 12,
  };

  /// Formula subscripts you can come across on a label: CuSO₄.
  static const Map<String, String> _subscripts = {
    '₀': '0', '₁': '1', '₂': '2', '₃': '3', '₄': '4',
    '₅': '5', '₆': '6', '₇': '7', '₈': '8', '₉': '9',
  };

  /// Words a voice recogniser inserts that carry no meaning.
  static const Set<String> _hesitations = {
    'um', 'uh', 'er', 'hmm', 'like', 'well', 'okay', 'ok', 'so',
  };

  // Not preceded by a letter or digit: "CuSO4" and "H2O" are names, not
  // amounts, and reading them as numbers would log nonsense.
  static final RegExp _numberUnit =
      RegExp(r'(?<![a-z0-9])(\d+(?:\.\d+)?)\s*([a-z]{1,14})?');
  static final RegExp _monthsAgo = RegExp(r'(\d{1,2})\s+months?\s+(?:ago|back)');
  static final RegExp _spaces = RegExp(r'\s+');

  // ------------------------------------------------------------------ parse

  /// Reads one sentence. [now] is injectable so tests never depend on the
  /// calendar.
  static CopilotCommand parse(String text, {DateTime? now}) {
    final clock = now ?? DateTime.now();
    final raw = text.trim();
    if (raw.isEmpty) {
      return CopilotCommand(intent: CopilotIntent.unknown, raw: raw);
    }

    var body = _normalise(raw);

    // Months first, and removed from the sentence's copy before the number
    // pass: otherwise the year in "October 2026" is eaten as an amount.
    final (month, afterMonth) = _readMonth(body, clock);
    body = afterMonth;

    final (amount, unit, unitWord, afterAmount) = _readAmount(body);
    body = afterAmount;

    final words = body
        .split(' ')
        .where((word) => word.isNotEmpty && !_hesitations.contains(word))
        .toList();

    // Verbs are stripped from the item name too, or "I broke 2 beakers" would
    // look for an item called "broke".
    final queryWords = words
        .where((w) => !filler.contains(w) && !_isVerb(w))
        .toList();
    var query = queryWords.join(' ');
    // "use 2 beakers" — the noun after the number is the item, not a unit.
    if (query.isEmpty && unitWord != null && unit == null) {
      query = unitWord;
    }

    final leading = words.isEmpty ? '' : words.first;
    final asks = questionStarts.contains(leading) ||
        body.contains(' did we ') ||
        body.contains(' do we ') ||
        body.contains(' have we ');

    final said = words.toSet();
    final mentionsUsage = said.intersection(usageWords).isNotEmpty;
    final wantsOrder = said.intersection(orderWords).isNotEmpty;
    final wantsLow = said.intersection(lowWords).isNotEmpty;
    final restocks = said.intersection(restockVerbs).isNotEmpty;
    final consumes = said.intersection(consumeVerbs).isNotEmpty;

    // 1. "What should I order" / "order list" — but "order 200 ml of X" would
    //    be a restock, so an amount wins.
    if (wantsOrder && amount == null) {
      return CopilotCommand(
        intent: CopilotIntent.checkOrder,
        raw: raw,
        query: query,
        month: month,
      );
    }

    // 2. "What's low", "what's running out".
    if (wantsLow && !restocks && !consumes) {
      return CopilotCommand(
        intent: CopilotIntent.checkLow,
        raw: raw,
        query: query,
        month: month,
      );
    }

    // 3. Questions. "What did we use in October" is a usage question even
    //    though it contains the verb "use".
    if (asks) {
      final aboutUsage = mentionsUsage || month != null;
      return CopilotCommand(
        intent: aboutUsage ? CopilotIntent.checkUsage : CopilotIntent.checkStock,
        raw: raw,
        amount: amount,
        unit: unit,
        query: query,
        month: month,
      );
    }

    // 4. Statements with a verb.
    if (restocks) {
      return CopilotCommand(
        intent: CopilotIntent.restock,
        raw: raw,
        amount: amount,
        unit: unit,
        query: query,
        month: month,
      );
    }
    if (consumes) {
      return CopilotCommand(
        intent: CopilotIntent.consume,
        raw: raw,
        amount: amount,
        unit: unit,
        query: query,
        month: month,
      );
    }

    // 5. A bare "200 ml hcl" still means use it. A bare "hcl" is a question.
    if (amount != null || query.isEmpty) {
      return CopilotCommand(
        intent: amount != null ? CopilotIntent.consume : CopilotIntent.unknown,
        raw: raw,
        amount: amount,
        unit: unit,
        query: query,
        month: month,
      );
    }
    return CopilotCommand(
      intent: CopilotIntent.checkStock,
      raw: raw,
      query: query,
      month: month,
    );
  }

  // ------------------------------------------------------------------ parts

  static bool _isVerb(String word) =>
      consumeVerbs.contains(word) ||
      restockVerbs.contains(word) ||
      lowWords.contains(word) ||
      orderWords.contains(word);

  static String _normalise(String text) {
    var lower = text.toLowerCase();
    _subscripts.forEach((from, to) => lower = lower.replaceAll(from, to));
    return lower
        .replaceAll(RegExp(r'[^a-z0-9.\s]'), ' ')
        .replaceAll(_spaces, ' ')
        .trim();
  }

  /// Finds a month reference and removes it from the sentence.
  ///
  /// Understands "last month", "this month", "2 months ago", "in October",
  /// "October 2026" and "in March". A bare month name means the most recent
  /// one that has already started.
  static (DateTime?, String) _readMonth(String body, DateTime now) {
    var rest = body;

    final ago = _monthsAgo.firstMatch(rest);
    if (ago != null) {
      final back = int.parse(ago.group(1)!);
      rest = rest.replaceFirst(ago.group(0)!, ' ');
      return (DateTime(now.year, now.month - back, 1), rest);
    }

    if (RegExp(r'\blast month\b').hasMatch(rest)) {
      rest = rest.replaceFirst(RegExp(r'\blast month\b'), ' ');
      return (DateTime(now.year, now.month - 1, 1), rest);
    }
    if (RegExp(r'\b(this|current) month\b').hasMatch(rest)) {
      rest = rest.replaceFirst(RegExp(r'\b(this|current) month\b'), ' ');
      return (DateTime(now.year, now.month, 1), rest);
    }

    final names = months.keys.map(RegExp.escape).join('|');
    final named = RegExp('\\b($names)\\b(?:\\s+(\\d{4}))?').firstMatch(rest);
    if (named != null) {
      final number = months[named.group(1)]!;
      final year = named.group(2) != null
          ? int.parse(named.group(2)!)
          // "In October" said in January means last October, not next.
          : (number <= now.month ? now.year : now.year - 1);
      rest = rest.replaceFirst(named.group(0)!, ' ');
      return (DateTime(year, number, 1), rest);
    }

    return (null, rest);
  }

  /// Pulls the first number, and the word after it if it is a unit.
  static (double?, String?, String?, String) _readAmount(String body) {
    final match = _numberUnit.firstMatch(body);
    if (match == null) return (null, null, null, body);

    final amount = double.tryParse(match.group(1)!);
    final word = match.group(2);
    final unit = word == null ? null : units[word];
    final rest = body.replaceRange(match.start, match.end, ' ');
    return (amount, unit, word, rest);
  }

  /// Converts [amount] from one unit to another when both measure the same
  /// thing, so "use 1 litre" against a jar counted in mL lands as 1000.
  /// Returns null when they do not measure the same thing.
  static double? convert(double amount, String from, String to) {
    if (from == to) return amount;
    // Mass and volume are different dimensions: 200 g of acid is not 200 mL
    // of it, and silently treating one as the other is how a record goes wrong.
    if (_family(from) == null || _family(from) != _family(to)) return null;
    return amount * _toBase(from)! / _toBase(to)!;
  }

  static String? _family(String unit) => switch (unit) {
    'mL' || 'L' => 'volume',
    'mg' || 'g' || 'kg' => 'mass',
    'pcs' => 'count',
    _ => null,
  };

  /// Everything measurable reduced to its base sibling: mL, g, pcs.
  static double? _toBase(String unit) => switch (unit) {
    'mL' => 1,
    'L' => 1000,
    'mg' => 0.001,
    'g' => 1,
    'kg' => 1000,
    'pcs' => 1,
    _ => null,
  };
}
