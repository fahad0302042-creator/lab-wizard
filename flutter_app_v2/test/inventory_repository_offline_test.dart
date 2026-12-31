import 'package:flutter_test/flutter_test.dart';
import 'package:lab_wizard_v2/core/database/local_database.dart';
import 'package:lab_wizard_v2/features/inventory/data/inventory_repository.dart';
import 'package:lab_wizard_v2/features/inventory/domain/models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// What the app does when the phone has no connection.
///
/// These run the repository with no Supabase client at all, which is the same
/// path a phone takes with no signal. The rules under test are the ones that
/// decide whether a lab's records survive that: a logged action is cached *and*
/// queued, an undo removes the entry and restores the shelf in the same breath,
/// and neither of them claims a server write that never happened — which is what
/// would make a replay skip a half of the change.
Chemical _hydrochloricAcid() => Chemical(
  id: 'chem-1',
  name: 'Hydrochloric acid',
  formula: 'HCl',
  unit: 'mL',
  quantity: 500,
  initialQuantity: 500,
  lowStockThreshold: 100,
  notes: '',
  qrCode: '',
  createdAt: DateTime(2026, 1, 1),
);

Future<void> _dropOutbox(LocalDatabase local, String userId) async {
  for (final operation in await local.pendingOperations(userId)) {
    await local.completeOperation(operation.id);
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late LocalDatabase local;
  late InventoryRepository repository;
  late String userId;
  var userCount = 0;

  setUp(() async {
    local = LocalDatabase();
    repository = InventoryRepository(local: local, remote: null);
    userId = 'offline-user-${userCount++}';
    await local.upsertRecord(userId, 'chemical', _hydrochloricAcid().toMap());
  });

  tearDown(() => local.close());

  test('a logged action is cached and queued exactly once', () async {
    final log = await repository.applyAction(
      userId: userId,
      itemId: 'chem-1',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: 50,
      previousQuantity: 500,
      note: 'titration',
      loggedAt: DateTime(2026, 12, 30),
    );

    final cachedChemicals = await local.loadRecords(userId, 'chemical');
    expect(cachedChemicals.single['quantity'], 450);

    final cachedLogs = await local.loadRecords(userId, 'log');
    expect(cachedLogs.single['id'], log.id);
    expect(cachedLogs.single['amount'], 50);

    final queued = await local.pendingOperations(userId);
    expect(queued.single.type, 'inventory_action');
    expect(queued.single.payload['operation_id'], log.operationId);
    expect(queued.single.payload['local_log_id'], log.id);
  });

  test('undoing offline removes the entry, restores the shelf and claims no '
      'server write', () async {
    await repository.applyAction(
      userId: userId,
      itemId: 'chem-1',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: 50,
      previousQuantity: 500,
      note: '',
      loggedAt: DateTime(2026, 12, 30),
    );
    final log = ConsumptionLog.fromMap(
      (await local.loadRecords(userId, 'log')).single,
    );
    // Start from a clean queue so the undo is the only thing in it.
    await _dropOutbox(local, userId);

    final restored = await repository.revertAction(
      userId: userId,
      log: log,
      currentQuantity: 450,
    );

    expect(restored, 500);
    expect(await local.loadRecords(userId, 'log'), isEmpty);
    expect((await local.loadRecords(userId, 'chemical')).single['quantity'], 500);

    final queued = (await local.pendingOperations(userId)).single;
    expect(queued.type, 'undo_action');
    expect(queued.payload['log'], isNotNull);
    // Nothing reached the server, so the replay must apply the delta. A marker
    // here would tell it to skip the very write it still has to make.
    expect(queued.payload['quantity_written'], isNull);
  });

  test('a correction made offline carries the edit and the move, and no '
      'half-written marker', () async {
    await repository.applyAction(
      userId: userId,
      itemId: 'chem-1',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: 50,
      previousQuantity: 500,
      note: '',
      loggedAt: DateTime(2026, 12, 30),
    );
    final log = ConsumptionLog.fromMap(
      (await local.loadRecords(userId, 'log')).single,
    );
    await _dropOutbox(local, userId);

    final corrected = await repository.correctAction(
      userId: userId,
      log: log,
      action: InventoryAction.consume,
      amount: 80,
      note: 'pipette was 80, not 50',
      loggedAt: DateTime(2026, 12, 30),
      currentQuantity: 450,
    );

    expect(corrected, 420);
    expect((await local.loadRecords(userId, 'chemical')).single['quantity'], 420);
    expect((await local.loadRecords(userId, 'log')).single['amount'], 80);

    final queued = (await local.pendingOperations(userId)).single;
    expect(queued.type, 'correct_action');
    expect(queued.payload['log_written'], isNull);
    expect(queued.payload['quantity_written'], isNull);
    expect(queued.payload['delta_amount'], 30);
  });

  test('an item with a change waiting to sync is reported as queued', () async {
    await repository.applyAction(
      userId: userId,
      itemId: 'chem-1',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: 10,
      previousQuantity: 500,
      note: '',
      loggedAt: DateTime(2026, 12, 30),
    );

    expect(await repository.queuedItemIds(userId), {'chem-1'});
    expect(
      await repository.cachedQuantity(
        userId: userId,
        type: ItemKind.chemical,
        id: 'chem-1',
      ),
      490,
    );
  });

  test('deleting an item needs a connection, so nothing is lost offline',
      () async {
    await expectLater(
      repository.deleteItem(
        userId: userId,
        type: ItemKind.chemical,
        id: 'chem-1',
      ),
      throwsA(isA<StateError>()),
    );
    expect(await local.loadRecords(userId, 'chemical'), isNotEmpty);
  });

  test('the cached copy reports what is still unsynced', () async {
    await repository.applyAction(
      userId: userId,
      itemId: 'chem-1',
      itemType: ItemKind.chemical,
      action: InventoryAction.consume,
      amount: 10,
      previousQuantity: 500,
      note: '',
      loggedAt: DateTime(2026, 12, 30),
    );

    final snapshot = await repository.refresh(userId);
    expect(snapshot.pendingCount, 1);
    expect(snapshot.stuckCount, 0);
    expect(snapshot.logs, hasLength(1));
    expect(snapshot.chemicals.single.quantity, 490);
  });
}
