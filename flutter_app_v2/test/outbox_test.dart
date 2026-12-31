import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/inventory/domain/outbox.dart';

PendingOperation _op(
  String id,
  Map<String, dynamic> payload, {
  int minutes = 0,
}) => PendingOperation(
  id: id,
  userId: 'user-1',
  type: 'undo_action',
  payload: payload,
  createdAt: DateTime(2026, 7, 3, 9).add(Duration(minutes: minutes)),
);

void main() {
  group('a change is a delta, not a snapshot', () {
    test('undoing a consume restocks by the same amount', () {
      final delta = deltaForUndo(InventoryAction.consume, 12);
      expect(delta.action, InventoryAction.restock);
      expect(delta.amount, 12);
    });

    test('undoing a breakage restocks; undoing a restock consumes', () {
      expect(deltaForUndo(InventoryAction.breakage, 3).action,
          InventoryAction.restock);
      expect(deltaForUndo(InventoryAction.restock, 3).action,
          InventoryAction.consume);
    });

    test('an undo reverses exactly what the action did', () {
      // The hazard this guards: a queued undo used to carry the quantity the
      // phone was showing when the user tapped. Restating it as an inverse
      // action means replaying it after a restock from another device adjusts
      // that restock instead of erasing it.
      for (final action in InventoryAction.values) {
        final delta = deltaForUndo(action, 40);
        expect(delta.effect, -signedEffect(action, 40));
      }
    });

    test('the amount is always positive, because direction is in the action', () {
      for (final action in InventoryAction.values) {
        expect(deltaForUndo(action, 7).amount, greaterThan(0));
      }
    });
  });

  group('correcting a log', () {
    test('a smaller consume gives the difference back', () {
      final delta = deltaForCorrection(
        oldAction: InventoryAction.consume,
        oldAmount: 10,
        newAction: InventoryAction.consume,
        newAmount: 4,
      );
      expect(delta, const QuantityDelta(InventoryAction.restock, 6));
    });

    test('a consume rewritten as a restock moves twice the amount', () {
      final delta = deltaForCorrection(
        oldAction: InventoryAction.consume,
        oldAmount: 25,
        newAction: InventoryAction.restock,
        newAmount: 25,
      );
      expect(delta!.effect, 50);
      expect(delta.action, InventoryAction.restock);
    });

    test('breakage into consume of the same size changes no quantity at all', () {
      // Editing only the note or the category must not touch the number. This is
      // the case an absolute write got wrong: it re-sent a quantity anyway, so
      // any change made elsewhere in the meantime was overwritten for nothing.
      expect(
        deltaForCorrection(
          oldAction: InventoryAction.breakage,
          oldAmount: 5,
          newAction: InventoryAction.consume,
          newAmount: 5,
        ),
        isNull,
      );
    });

    test('an unchanged correction is a no-op', () {
      expect(
        deltaForCorrection(
          oldAction: InventoryAction.restock,
          oldAmount: 5,
          newAction: InventoryAction.restock,
          newAmount: 5,
        ),
        isNull,
      );
    });
  });

  group('the retry budget', () {
    test('three failures are still trying, four have stopped', () {
      expect(outboxIsStuck(0), isFalse);
      expect(outboxIsStuck(outboxAttemptBudget - 1), isFalse);
      expect(outboxIsStuck(outboxAttemptBudget), isTrue);
      expect(outboxIsStuck(outboxAttemptBudget + 9), isTrue);
    });

    test('the budget is not zero, which would sync nothing', () {
      expect(outboxAttemptBudget, greaterThan(0));
    });
  });

  group('one item at a time', () {
    test('two changes to one item contend, two items do not', () {
      final a = _op('1', {'item_id': 'hcl', 'item_type': 'chemical'});
      final b = _op('2', {'item_id': 'hcl', 'item_type': 'chemical'});
      final c = _op('3', {'item_id': 'naoh', 'item_type': 'chemical'});
      final groups = outboxGroups([a, b, c]);
      expect(groups.map((g) => g.length), <int>[2, 1]);
    });

    test('a chemical and a piece of apparatus never share a key', () {
      // Both tables are keyed by uuid, so a bare item_id would let a chemical and
      // an apparatus with the same id queue behind each other. They cannot have
      // the same id in practice, but a grouping rule that depends on that
      // assumption is one bad migration away from reordering the queue.
      expect(
        outboxGroupKey(_op('1', {'item_id': 'x', 'item_type': 'chemical'})),
        isNot(outboxGroupKey(
          _op('2', {'item_id': 'x', 'item_type': 'apparatus'}),
        )),
      );
    });

    test('order within an item is the order the user made the changes', () {
      final first = _op('1', {'item_id': 'hcl'}, minutes: 0);
      final second = _op('2', {'item_id': 'hcl'}, minutes: 5);
      final third = _op('3', {'item_id': 'naoh'}, minutes: 2);
      final groups = outboxGroups([first, second, third]);
      expect(groups.first.map((o) => o.id), <String>['1', '2']);
    });

    test('an operation naming no item is still its own group', () {
      final a = _op('1', {'unexpected': true});
      final b = _op('2', {'unexpected': true});
      // Two unknown shapes must not collide on an empty key, or an unrelated
      // failure would stop both of them.
      expect(outboxGroupKey(a), isNot(outboxGroupKey(b)));
      expect(outboxGroups([a, b]).length, 2);
    });
  });

  test('queued payloads are versioned, so an upgrade keeps old ones readable', () {
    expect(outboxPayloadVersion, greaterThanOrEqualTo(2));
  });
}
