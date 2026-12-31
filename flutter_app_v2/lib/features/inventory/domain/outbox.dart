/// The rules that decide what a queued change *means*, which ones may run
/// together, and when to stop trying.
///
/// Everything here is pure, on purpose. The repository needs a live Supabase
/// client and a sqlite file to do anything, which is exactly why none of these
/// rules had ever been tested: the retry budget, the grouping and the direction
/// of a compensating change all lived inline inside `syncPending`, where no test
/// could reach them. Three of the four bugs this file exists to fix were found
/// by reading, not by running.
library;

import 'models.dart';

/// How many times a queued change is offered to the server before it stops being
/// "pending" and becomes "stuck".
///
/// Four is not a magic number: it is enough to survive a restart plus a couple
/// of brief signal drops, and small enough that a genuinely rejected change
/// (spending stock that is not there) surfaces within a session rather than
/// rotting quietly in a table.
const int outboxAttemptBudget = 4;

/// Whether an operation has used up its retries.
bool outboxIsStuck(int attempts) => attempts >= outboxAttemptBudget;

/// The signed effect a logged action has on an item's quantity.
///
/// A restock adds; a consume and a breakage both remove. Restated here because
/// the same switch was written out three times in the repository, in slightly
/// different ways, which is how an undo ended up able to add a restock that the
/// forward path would have clamped to zero.
double signedEffect(InventoryAction action, double amount) =>
    action == InventoryAction.restock ? amount : -amount;

/// The action that would undo [action].
///
/// Restating an undo as "the inverse action" rather than as "the quantity the
/// phone happened to be showing at the time" is the whole point: an undo replayed
/// hours later must adjust whatever the server holds *now*, not overwrite it with
/// a stale guess.
InventoryAction inverseOf(InventoryAction action) =>
    action == InventoryAction.restock
    ? InventoryAction.consume
    : InventoryAction.restock;

/// A quantity change expressed as a delta to apply at replay time.
///
/// [amount] is always positive, because that is what the server's action
/// vocabulary expects; direction lives in [action]. Zero means "nothing to do",
/// which is a real case: correcting a consume of 5 into a consume of 5 changes
/// only the note.
class QuantityDelta {
  const QuantityDelta(this.action, this.amount);

  final InventoryAction action;
  final double amount;

  /// Signed, for arithmetic. `signedEffect(action, amount)` and this are the
  /// same number; callers should not have to remember which way round it goes.
  double get effect => signedEffect(action, amount);

  @override
  bool operator ==(Object other) =>
      other is QuantityDelta && other.action == action && other.amount == amount;

  @override
  int get hashCode => Object.hash(action, amount);

  @override
  String toString() => 'QuantityDelta(${action.name}, $amount)';
}

/// The change that reverses a logged action.
QuantityDelta deltaForUndo(InventoryAction action, double amount) =>
    QuantityDelta(inverseOf(action), amount);

/// The net change of rewriting a log from one action to another.
///
/// Derived by subtracting what the old log did from what the new one does,
/// rather than by recomputing the absolute quantity — so the number that goes
/// over the wire is the user's *intent*, and it stays valid no matter what the
/// item's quantity has become in the meantime.
QuantityDelta? deltaForCorrection({
  required InventoryAction oldAction,
  required double oldAmount,
  required InventoryAction newAction,
  required double newAmount,
}) {
  final net = signedEffect(newAction, newAmount) -
      signedEffect(oldAction, oldAmount);
  if (net == 0) return null;
  return QuantityDelta(
    net > 0 ? InventoryAction.restock : InventoryAction.consume,
    net.abs(),
  );
}

/// The payload version stamped into every queued change.
///
/// Phones keep an outbox across app versions, and an upgrade must never discard
/// a queued edit. Replay branches on this: v1 payloads carry an absolute
/// quantity and are applied the way they always were, v2 carry a delta.
const int outboxPayloadVersion = 2;

/// The outbox key an operation contends on.
///
/// Two queued changes to the *same item* must be applied in the order the user
/// made them, so they belong to one group. Changes to unrelated items do not,
/// and must not be able to block each other — which is the bug this key exists
/// to make impossible.
///
/// Falls back to the operation's own id when a payload names no item, so an
/// unfamiliar shape is always its own group rather than colliding with every
/// other unfamiliar shape on an empty-string key.
String outboxGroupKey(PendingOperation operation) {
  final payload = operation.payload;
  final itemId = payload['item_id'] ?? payload['id'];
  if (itemId is String && itemId.isNotEmpty) {
    return '${payload['item_type'] ?? '?'}/$itemId';
  }
  final logId = payload['local_log_id'] ?? payload['log_id'] ?? payload['log'];
  if (logId is String && logId.isNotEmpty) return 'log/$logId';
  return 'op/${operation.id}';
}

/// Groups queued operations so that each item's changes stay in order, while a
/// failure in one item's chain cannot stop another item's chain from syncing.
///
/// Input order is treated as already correct (the outbox is read `ORDER BY
/// created_at ASC`), and is preserved within a group. Groups themselves are
/// ordered by their earliest operation, so the queue stays roughly oldest-first.
List<List<PendingOperation>> outboxGroups(
  Iterable<PendingOperation> operations,
) {
  final buckets = <String, List<PendingOperation>>{};
  for (final operation in operations) {
    (buckets[outboxGroupKey(operation)] ??= <PendingOperation>[]).add(operation);
  }
  return buckets.values.toList(growable: false);
}
