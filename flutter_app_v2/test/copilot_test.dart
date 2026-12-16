import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/features/copilot/domain/copilot_brain.dart';
import 'package:lab_wizard_v2/features/copilot/domain/copilot_command.dart';
import 'package:lab_wizard_v2/features/inventory/domain/item_view.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';

/// Mid-December 2026. Every month question below is relative to this, so the
/// tests do not change meaning in January.
final _now = DateTime(2026, 12, 15);

Chemical _chem({
  String id = 'hcl',
  String name = 'Hydrochloric acid',
  String formula = 'HCl',
  String unit = 'mL',
  double quantity = 450,
  double initial = 500,
  double threshold = 100,
}) => Chemical(
  id: id,
  name: name,
  formula: formula,
  unit: unit,
  quantity: quantity,
  initialQuantity: initial,
  lowStockThreshold: threshold,
  notes: '',
  qrCode: '',
  createdAt: DateTime(2026, 1),
);

Apparatus _app({
  String id = 'beaker',
  String name = 'Beaker',
  String category = 'Glassware',
  double quantity = 12,
  double initial = 12,
  double threshold = 3,
}) => Apparatus(
  id: id,
  name: name,
  category: category,
  quantity: quantity,
  initialQuantity: initial,
  lowStockThreshold: threshold,
  notes: '',
  createdAt: DateTime(2026, 1),
);

ConsumptionLog _log({
  String itemId = 'hcl',
  ItemKind kind = ItemKind.chemical,
  InventoryAction action = InventoryAction.consume,
  double amount = 300,
  DateTime? at,
}) => ConsumptionLog(
  id: 'log-$itemId-${(at ?? DateTime(2026, 10, 5)).month}',
  itemId: itemId,
  itemType: kind,
  action: action,
  amount: amount,
  note: '',
  loggedAt: at ?? DateTime(2026, 10, 5),
  createdAt: at ?? DateTime(2026, 10, 5),
);

CopilotCommand _parse(String text) => CopilotParser.parse(text, now: _now);

CopilotAnswer _ask(
  String text, {
  List<Chemical>? chemicals,
  List<Apparatus>? apparatus,
  List<ConsumptionLog>? logs,
}) {
  final chems = chemicals ?? [_chem()];
  final apps = apparatus ?? [_app()];
  final items = [
    ...chems.map(ItemView.fromChemical),
    ...apps.map(ItemView.fromApparatus),
  ];
  return CopilotBrain.respond(
    command: _parse(text),
    items: items,
    chemicals: chems,
    apparatus: apps,
    logs: logs ?? const [],
    now: _now,
  );
}

void main() {
  group('reading the sentence', () {
    test('use, with a unit and filler words', () {
      final command = _parse('Used 200 ml of the HCl');
      expect(command.intent, CopilotIntent.consume);
      expect(command.amount, 200);
      expect(command.unit, 'mL');
      expect(command.query, 'hcl');
    });

    test('a bare number takes the item\'s own unit', () {
      final command = _parse('consume 200 of HCl');
      expect(command.intent, CopilotIntent.consume);
      expect(command.amount, 200);
      expect(command.unit, isNull);
      expect(command.query, 'hcl');
    });

    test('restocking is not consuming', () {
      final command = _parse('restock 500 ml ethanol');
      expect(command.intent, CopilotIntent.restock);
      expect(command.amount, 500);
      expect(command.unit, 'mL');
      expect(command.query, 'ethanol');
    });

    test('"how much" is a question, not an instruction', () {
      final command = _parse('how much HCl do we have');
      expect(command.intent, CopilotIntent.checkStock);
      expect(command.query, 'hcl');
      expect(command.amount, isNull);
    });

    test('"what did we use in October" is a usage question', () {
      final command = _parse('what did we use in October');
      expect(command.intent, CopilotIntent.checkUsage);
      expect(command.month, DateTime(2026, 10, 1));
    });

    test('a month can be counted backwards from today', () {
      expect(_parse('how much did we use 2 months ago').month,
          DateTime(2026, 10, 1));
      expect(_parse('what did we use last month').month,
          DateTime(2026, 11, 1));
      expect(_parse('what did we use this month').month,
          DateTime(2026, 12, 1));
    });

    test('a month name in the future means last year', () {
      // Said in December, "March" is this year's March.
      expect(_parse('what did we use in March').month, DateTime(2026, 3, 1));
      // Said in December, "February" is this year's February too.
      expect(_parse('what did we use in February').month, DateTime(2026, 2, 1));
    });

    test('an explicit year is respected', () {
      expect(_parse('what did we use in March 2025').month,
          DateTime(2025, 3, 1));
    });

    test('low and order are their own intents', () {
      expect(_parse("what's low").intent, CopilotIntent.checkLow);
      expect(_parse('what is running out').intent, CopilotIntent.checkLow);
      expect(_parse('what should I order').intent, CopilotIntent.checkOrder);
      expect(_parse('order list').intent, CopilotIntent.checkOrder);
    });

    test('a noun after the number can still be the item', () {
      final command = _parse('I broke 2 beakers');
      expect(command.intent, CopilotIntent.consume);
      expect(command.amount, 2);
      expect(command.query, 'beakers');
    });

    test('a bare noun is a question about stock', () {
      expect(_parse('hcl').intent, CopilotIntent.checkStock);
      expect(_parse('hcl').query, 'hcl');
    });

    test('empty and nonsense fall back honestly', () {
      expect(_parse('').intent, CopilotIntent.unknown);
      expect(_parse('um uh').intent, CopilotIntent.unknown);
    });

    test('helium fillers are ignored', () {
      expect(_parse('um use like 200 ml of hcl').amount, 200);
      expect(_parse('um use like 200 ml of hcl').query, 'hcl');
    });

    test('units that measure different things do not convert', () {
      expect(CopilotParser.convert(1, 'L', 'mL'), 1000);
      expect(CopilotParser.convert(500, 'mL', 'L'), .5);
      expect(CopilotParser.convert(1, 'kg', 'g'), 1000);
      expect(CopilotParser.convert(200, 'g', 'mL'), isNull);
      expect(CopilotParser.convert(2, 'pcs', 'pcs'), 2);
    });
  });

  group('finding the item', () {
    test('a formula is an exact name', () {
      final hits = CopilotBrain.matches('hcl', [ItemView.fromChemical(_chem())]);
      expect(hits.single.item.name, 'Hydrochloric acid');
      expect(hits.single.score, 1);
    });

    test('words in the name are enough', () {
      final hits = CopilotBrain.matches(
        'hydrochloric',
        [ItemView.fromChemical(_chem())],
      );
      expect(hits.single.score, greaterThan(.8));
    });

    test('a plural still finds the piece of apparatus', () {
      final hits = CopilotBrain.matches(
        'beakers',
        [ItemView.fromApparatus(_app())],
      );
      expect(hits.single.item.name, 'Beaker');
    });

    test('an unknown word matches nothing', () {
      expect(
        CopilotBrain.matches('tungsten', [ItemView.fromChemical(_chem())]),
        isEmpty,
      );
    });
  });

  group('the shorthand you actually type', () {
    test('"used" then the item then the amount', () {
      final command = _parse('used hcl 200');
      expect(command.intent, CopilotIntent.consume);
      expect(command.amount, 200);
      expect(command.query, 'hcl');
    });

    test('no verb at all: an item and a number is a use', () {
      final command = _parse('hcl 200');
      expect(command.intent, CopilotIntent.consume);
      expect(command.amount, 200);
      expect(command.query, 'hcl');
    });

    test('"add" is a restock, whichever side the number is on', () {
      expect(_parse('add 200 hcl').intent, CopilotIntent.restock);
      expect(_parse('add hcl 200').intent, CopilotIntent.restock);
      expect(_parse('add hcl 200').amount, 200);
    });

    test('apparatus takes a count, not a volume', () {
      final answer = _ask('used beakers 2');
      expect(answer.kind, CopilotKind.acted);
      expect(answer.unit, 'pcs');
      expect(answer.to, 10);
      expect(answer.log!.action, InventoryAction.breakage);
    });

    test('the amount can come first as well as last', () {
      expect(_ask('used 2 beakers').to, 10);
      expect(_ask('used 2 beakers').amount, 2);
    });
  });

  group('acting', () {
    test('using 200 of 450 leaves 250, and says so', () {
      final answer = _ask('used 200 ml of hcl');
      expect(answer.kind, CopilotKind.acted);
      expect(answer.from, 450);
      expect(answer.to, 250);
      expect(answer.amount, 200);
      expect(answer.unit, 'mL');
      expect(answer.log!.action, InventoryAction.consume);
      expect(answer.log!.amount, 200);
      expect(answer.speech, contains('450'));
      expect(answer.speech, contains('250'));
    });

    test('litres become millilitres for a jar counted in mL', () {
      final answer = _ask(
        'used 1 litre of hcl',
        chemicals: [_chem(quantity: 2000, initial: 2000)],
      );
      expect(answer.amount, 1000);
      expect(answer.to, 1000);
    });

    test('it refuses to log more than is there', () {
      final answer = _ask('used 900 ml of hcl');
      expect(answer.kind, CopilotKind.answered);
      expect(answer.log, isNull);
      expect(answer.speech, contains('Only'));
    });

    test('the wrong unit is refused, not converted', () {
      final answer = _ask('used 200 g of hcl');
      expect(answer.kind, CopilotKind.needsDetail);
      expect(answer.log, isNull);
      expect(answer.speech, contains('mL'));
    });

    test('an amount with no item asks which one', () {
      final answer = _ask('used 200 ml');
      expect(answer.kind, CopilotKind.needsDetail);
      expect(answer.speech, contains('Which item'));
    });

    test('an item with no amount asks how much', () {
      final answer = _ask('used some hcl');
      expect(answer.kind, CopilotKind.needsDetail);
      expect(answer.speech, contains('How much'));
    });

    test('breaking apparatus logs breakage, not consumption', () {
      final answer = _ask('I broke 2 beakers');
      expect(answer.log!.action, InventoryAction.breakage);
      expect(answer.to, 10);
    });

    test('two items that both fit make it ask, not guess', () {
      final answer = _ask(
        'used 100 ml of sodium',
        chemicals: [
          _chem(id: 'nacl', name: 'Sodium chloride', formula: 'NaCl'),
          _chem(id: 'naoh', name: 'Sodium hydroxide', formula: 'NaOH'),
        ],
        apparatus: const [],
      );
      expect(answer.kind, CopilotKind.ambiguous);
      expect(answer.options.length, 2);
      expect(answer.log, isNull);
    });

    test('restock widens the jar instead of draining it', () {
      final answer = _ask('restock 500 ml of hcl');
      expect(answer.from, 450);
      expect(answer.to, 950);
      expect(answer.log!.action, InventoryAction.restock);
    });
  });

  group('answering', () {
    test('a stock question names the amount and the order level', () {
      final answer = _ask('how much hcl do we have');
      expect(answer.kind, CopilotKind.answered);
      expect(answer.speech, contains('450'));
      expect(answer.speech, contains('90 %'));
      expect(answer.speech, contains('100'));
    });

    test('an empty jar is called empty', () {
      final answer = _ask(
        'how much hcl do we have',
        chemicals: [_chem(quantity: 0)],
      );
      expect(answer.speech, contains('empty'));
    });

    test('a usage question about one item gives that item\'s own number', () {
      final answer = _ask(
        'how much did we use of hcl 2 months ago',
        logs: [_log(amount: 300)],
      );
      expect(answer.kind, CopilotKind.answered);
      expect(answer.speech, contains('300'));
      expect(answer.speech, contains('October 2026'));
      expect(answer.bars, isNotEmpty);
    });

    test('a usage answer knows which month it is about', () {
      final answer = _ask('what did we use in October', logs: [_log()]);
      expect(answer.month, DateTime(2026, 10, 1));
    });

    test('a usage question with no item summarises the month', () {
      final answer = _ask('what did we use in October', logs: [_log()]);
      expect(answer.speech, contains('October 2026'));
      expect(answer.speech, contains('1 log'));
      expect(answer.bars.single.row.name, 'Hydrochloric acid');
    });

    test('a silent month says so instead of drawing an empty chart', () {
      final answer = _ask('what did we use in November');
      expect(answer.bars, isEmpty);
      expect(answer.speech, contains('Nothing was logged'));
    });

    test('low stock lists the items, emptiest first', () {
      final answer = _ask(
        "what's low",
        chemicals: [
          _chem(id: 'a', name: 'Acetone', formula: '', quantity: 80),
          _chem(id: 'b', name: 'Ethanol', formula: '', quantity: 10),
        ],
      );
      expect(answer.kind, CopilotKind.answered);
      expect(answer.speech, contains('2 items are low'));
      expect(answer.speech.indexOf('Ethanol'), lessThan(answer.speech.indexOf('Acetone')));
    });

    test('nothing low is a real answer', () {
      expect(_ask("what's low").speech, contains('Nothing is low'));
    });

    test('an unknown word gets an honest no, with a suggestion', () {
      final answer = _ask('how much tungston do we have');
      expect(answer.kind, CopilotKind.unsaid);
      expect(answer.speech, contains('Nothing here is called'));
    });

    test('nonsense is refused rather than invented', () {
      // "tell me a joke" parses as a question about an item called "joke";
      // the app says it has no such thing instead of making one up.
      final answer = _ask('tell me a joke');
      expect(answer.kind, CopilotKind.unsaid);
      expect(answer.speech, contains('Nothing here is called'));
    });

    test('a sentence with no words at all says it did not understand', () {
      final answer = _ask('um uh');
      expect(answer.kind, CopilotKind.unsaid);
      expect(answer.speech, contains('did not understand'));
    });
  });
}
