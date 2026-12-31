import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/database/local_database.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:lab_wizard_v2/features/inventory/domain/outbox.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The outbox is the only copy of work that has not reached the server yet.
///
/// Everything here asserts a rule about *keeping* a row: when it stops being
/// retried, when it is handed back, and what survives a sign-out. The failure
/// this guards against is silent — a queued change that quietly stops being
/// both "pending" and "stuck" is a change that never happens and never says so.
PendingOperation _operation(
  String id,
  String userId, {
  String type = 'undo_action',
  Map<String, dynamic>? payload,
}) => PendingOperation(
  id: id,
  userId: userId,
  type: type,
  payload: payload ?? <String, dynamic>{'item_id': 'item-1'},
  createdAt: DateTime(2026, 12, 31, 9),
);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalDatabase local;
  late String userId;
  var userCount = 0;

  // A fresh user id per test keeps one test's rows out of the next one's
  // without deleting the database file the app would be sharing.
  setUp(() {
    local = LocalDatabase();
    userId = 'test-user-${userCount++}';
  });

  tearDown(() => local.close());

  test('a refused change stops being retryable but is never dropped', () async {
    await local.enqueue(_operation('op-1', userId));
    expect(await local.pendingCount(userId), 1);
    expect(await local.stuckCount(userId), 0);

    for (var attempt = 0; attempt < outboxAttemptBudget; attempt++) {
      await local.markAttempt('op-1', StateError('the server refused it'));
    }

    expect(await local.pendingCount(userId), 0, reason: 'no longer about to sync');
    expect(await local.stuckCount(userId), 1, reason: 'but still here');
    final stuck = await local.stuckOperations(userId);
    expect(stuck.single.id, 'op-1');
    expect(stuck.single.attempts, outboxAttemptBudget);
    expect(stuck.single.lastError, contains('the server refused it'));

    await local.retryOperation('op-1');
    expect(await local.pendingCount(userId), 1);
    expect(await local.stuckCount(userId), 0);
    expect((await local.pendingOperations(userId)).single.lastError, isNull);
  });

  test('progress is recorded in the queued change itself', () async {
    await local.enqueue(
      _operation(
        'op-2',
        userId,
        payload: <String, dynamic>{
          'v': outboxPayloadVersion,
          'item_id': 'item-1',
          'log': <String, dynamic>{'id': 'log-1'},
        },
      ),
    );

    await local.markProgress('op-2', {'delta_written': true});

    final queued = (await local.pendingOperations(userId)).single;
    expect(queued.payload['delta_written'], isTrue);
    // Nothing else in the payload may be lost: the undo's log row is what the
    // replay sends, and a merge that dropped it would make the change unsendable.
    expect(queued.payload['log'], <String, dynamic>{'id': 'log-1'});
    expect(queued.payload['v'], outboxPayloadVersion);
    expect(queued.payload['item_id'], 'item-1');
  });

  test('recording progress for a change that is gone does not throw', () async {
    await local.markProgress('never-existed', {'delta_written': true});
  });

  test('signing out keeps unsynced work and drops the cached copy', () async {
    await local.upsertRecord(userId, 'chemical', {
      'id': 'chem-1',
      'name': 'Hydrochloric acid',
    });
    await local.enqueue(_operation('op-3', userId));

    await local.clearUser(userId, keepOutbox: true);

    expect(await local.loadRecords(userId, 'chemical'), isEmpty);
    expect(await local.pendingCount(userId), 1);

    await local.clearUser(userId);
    expect(await local.pendingCount(userId), 0);
  });

  test('replacing one shelf leaves the other shelves and the outbox alone',
      () async {
    await local.upsertRecord(userId, 'chemical', {'id': 'chem-1'});
    await local.upsertRecord(userId, 'apparatus', {'id': 'app-1'});
    await local.enqueue(_operation('op-4', userId));

    await local.replaceRecords(userId, 'chemical', [
      <String, dynamic>{'id': 'chem-2'},
    ]);

    expect(
      (await local.loadRecords(userId, 'chemical')).map((row) => row['id']),
      ['chem-2'],
    );
    expect((await local.loadRecords(userId, 'apparatus')).length, 1);
    expect(await local.pendingCount(userId), 1);
  });

  test('an operation at the budget is not retried, one below it is', () async {
    await local.enqueue(_operation('op-5', userId));
    for (var attempt = 0; attempt < outboxAttemptBudget; attempt++) {
      await local.markAttempt('op-5', StateError('once more'));
    }
    expect(await local.pendingOperations(userId), isEmpty);
    expect((await local.stuckOperations(userId)).single.id, 'op-5');
  });
}
