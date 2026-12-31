import 'package:collection/collection.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database.dart';
import '../../../core/error_text.dart';
import '../domain/models.dart';
import '../domain/outbox.dart';

class InventorySnapshot {
  const InventorySnapshot({
    required this.chemicals,
    required this.apparatus,
    required this.logs,
    required this.pendingCount,
    required this.fromCache,
    this.stuckCount = 0,
  });

  final List<Chemical> chemicals;
  final List<Apparatus> apparatus;
  final List<ConsumptionLog> logs;
  final int pendingCount;
  final bool fromCache;

  /// Changes the server has refused [outboxAttemptBudget] times.
  ///
  /// Kept apart from [pendingCount] because they need different sentences: a
  /// pending change wants "syncing", a stuck one wants "this was never saved".
  /// Together they are the whole outbox, and `pendingCount` alone is not.
  final int stuckCount;

  /// Anything at all that the server does not have yet.
  int get unsyncedCount => pendingCount + stuckCount;
}

class InventoryRepository {
  InventoryRepository({required this.local, required this.remote});

  final LocalDatabase local;
  final SupabaseClient? remote;
  final Uuid _uuid = const Uuid();
  bool? _atomicRpcAvailable;

  Future<InventorySnapshot> loadCached(String userId) async {
    final results = await Future.wait([
      local.loadRecords(userId, 'chemical'),
      local.loadRecords(userId, 'apparatus'),
      local.loadRecords(userId, 'log'),
      local.pendingCount(userId),
      local.stuckCount(userId),
    ]);
    return InventorySnapshot(
      chemicals: (results[0] as List<Map<String, dynamic>>)
          .map(Chemical.fromMap)
          .toList(),
      apparatus: (results[1] as List<Map<String, dynamic>>)
          .map(Apparatus.fromMap)
          .toList(),
      logs: (results[2] as List<Map<String, dynamic>>)
          .map(ConsumptionLog.fromMap)
          .toList(),
      pendingCount: results[3] as int,
      stuckCount: results[4] as int,
      fromCache: true,
    );
  }

  Future<InventorySnapshot> refresh(String userId) async {
    final client = remote;
    if (client == null) return loadCached(userId);

    final responses = await Future.wait<dynamic>([
      client.from('chemicals').select().order('created_at', ascending: false),
      client.from('apparatus').select().order('created_at', ascending: false),
      client
          .from('consumption_logs')
          .select()
          .order('logged_at', ascending: false),
    ]);

    final chemicalMaps = _mapList(responses[0]);
    final apparatusMaps = _mapList(responses[1]);
    final logMaps = _mapList(responses[2]);

    // Anything with an operation still in the outbox is newer than the server
    // copy, so the local row wins. Without this, a pull-to-refresh after a
    // failed upload quietly reverts the user's own changes. Both retryable and
    // stuck operations are included: running out of retries means the server
    // refused a write, not that the user's edit stopped existing on the phone.
    final outbox = [
      ...await local.pendingOperations(userId),
      ...await local.stuckOperations(userId),
    ];
    final protectedChemicals = <String>{};
    final protectedApparatus = <String>{};
    final protectedLogs = <String>{};
    // Logs an offline undo removed: they must not be resurrected by a refresh
    // while the undo is still waiting to reach the server.
    final removedLogs = <String>{};
    for (final operation in outbox) {
      final payload = operation.payload;
      final itemId = payload['item_id'] ?? payload['id'];
      if (itemId is String) {
        if (payload['item_type'] == 'apparatus' ||
            operation.type == 'add_apparatus') {
          protectedApparatus.add(itemId);
        } else {
          protectedChemicals.add(itemId);
        }
      }
      final logId = payload['local_log_id'] ?? payload['log_id'];
      if (logId is String) protectedLogs.add(logId);
      final nestedLog = payload['log'];
      if (nestedLog is Map) {
        final nestedId = nestedLog['id'];
        if (nestedId is String) {
          protectedLogs.add(nestedId);
          if (operation.type == 'undo_action') removedLogs.add(nestedId);
        }
      }
    }

    Future<List<Map<String, dynamic>>> merged(
      String kind,
      List<Map<String, dynamic>> fromServer,
      Set<String> protected, {
      Set<String> removed = const {},
    }) async {
      if (protected.isEmpty && removed.isEmpty) return fromServer;
      final cached = await local.loadRecords(userId, kind);
      final keep = cached
          .where((row) => protected.contains(row['id'] as String?))
          .toList();
      final keptIds = keep.map((row) => row['id']).toSet();
      final fresh = fromServer
          .where((row) => !keptIds.contains(row['id']))
          .where((row) => !removed.contains(row['id']));
      return [...keep, ...fresh];
    }

    final chemicals = await merged(
      'chemical',
      chemicalMaps,
      protectedChemicals,
    );
    final apparatus = await merged(
      'apparatus',
      apparatusMaps,
      protectedApparatus,
    );
    final logs = await merged(
      'log',
      logMaps,
      protectedLogs,
      removed: removedLogs,
    );

    await Future.wait([
      local.replaceRecords(userId, 'chemical', chemicals),
      local.replaceRecords(userId, 'apparatus', apparatus),
      local.replaceRecords(userId, 'log', logs),
    ]);

    return InventorySnapshot(
      chemicals: chemicals.map(Chemical.fromMap).toList(),
      apparatus: apparatus.map(Apparatus.fromMap).toList(),
      logs: logs.map(ConsumptionLog.fromMap).toList(),
      pendingCount: await local.pendingCount(userId),
      stuckCount: await local.stuckCount(userId),
      fromCache: false,
    );
  }

  Future<Chemical> addChemical({
    required String userId,
    required String name,
    required String formula,
    required String unit,
    required double quantity,
    required double threshold,
    required String notes,
  }) async {
    final now = DateTime.now();
    final chemical = Chemical(
      id: _uuid.v4(),
      name: name.trim(),
      formula: formula.trim(),
      unit: unit,
      quantity: quantity,
      initialQuantity: quantity,
      lowStockThreshold: threshold,
      notes: notes.trim(),
      qrCode: _uuid.v4(),
      createdAt: now,
    );
    final payload = {...chemical.toMap(), 'user_id': userId};
    try {
      final data = await remote!
          .from('chemicals')
          .insert(payload)
          .select()
          .single();
      final saved = Chemical.fromMap(data);
      await local.upsertRecord(userId, 'chemical', saved.toMap());
      return saved;
    } catch (error) {
      if (remote == null || isConnectivityError(error)) {
        await local.upsertRecord(userId, 'chemical', chemical.toMap());
        await local.enqueue(
          PendingOperation(
            id: _uuid.v4(),
            userId: userId,
            type: 'add_chemical',
            payload: payload,
            createdAt: now,
          ),
        );
        return chemical;
      }
      rethrow;
    }
  }

  Future<Apparatus> addApparatus({
    required String userId,
    required String name,
    required String category,
    required double quantity,
    required double threshold,
    required String notes,
  }) async {
    final now = DateTime.now();
    final item = Apparatus(
      id: _uuid.v4(),
      name: name.trim(),
      category: category,
      quantity: quantity,
      initialQuantity: quantity,
      lowStockThreshold: threshold,
      notes: notes.trim(),
      createdAt: now,
    );
    final payload = {...item.toMap(), 'user_id': userId};
    try {
      final data = await remote!
          .from('apparatus')
          .insert(payload)
          .select()
          .single();
      final saved = Apparatus.fromMap(data);
      await local.upsertRecord(userId, 'apparatus', saved.toMap());
      return saved;
    } catch (error) {
      if (remote == null || isConnectivityError(error)) {
        await local.upsertRecord(userId, 'apparatus', item.toMap());
        await local.enqueue(
          PendingOperation(
            id: _uuid.v4(),
            userId: userId,
            type: 'add_apparatus',
            payload: payload,
            createdAt: now,
          ),
        );
        return item;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> updateItem({
    required String userId,
    required ItemKind type,
    required String id,
    required Map<String, dynamic> changes,
  }) async {
    final table = type == ItemKind.chemical ? 'chemicals' : 'apparatus';
    try {
      final data = await remote!
          .from(table)
          .update(changes)
          .eq('id', id)
          .select()
          .single();
      final saved = Map<String, dynamic>.from(data);
      await local.upsertRecord(userId, type.name, saved);
      return saved;
    } catch (error) {
      if (remote != null && !isConnectivityError(error)) rethrow;
      final records = await local.loadRecords(userId, type.name);
      final current = records.where((row) => row['id'] == id).firstOrNull;
      if (current == null) {
        throw StateError('The item is not available offline.');
      }
      final saved = <String, dynamic>{...current, ...changes, 'id': id};
      await local.upsertRecord(userId, type.name, saved);
      await local.enqueue(
        PendingOperation(
          id: _uuid.v4(),
          userId: userId,
          type: 'update_item',
          payload: {'id': id, 'item_type': type.name, 'changes': changes},
          createdAt: DateTime.now(),
        ),
      );
      return saved;
    }
  }

  Future<ConsumptionLog> applyAction({
    required String userId,
    required String itemId,
    required ItemKind itemType,
    required InventoryAction action,
    required double amount,
    required double previousQuantity,
    required String note,
    required DateTime loggedAt,
  }) async {
    final operationId = _uuid.v4();
    final newQuantity = _quantityAfter(previousQuantity, action, amount);
    final optimisticLog = ConsumptionLog(
      id: _uuid.v4(),
      itemId: itemId,
      itemType: itemType,
      action: action,
      amount: amount,
      note: note.trim(),
      loggedAt: localDayAtNoon(loggedAt),
      createdAt: DateTime.now(),
      operationId: operationId,
    );

    final payload = <String, dynamic>{
      'operation_id': operationId,
      'item_id': itemId,
      'item_type': itemType.name,
      'action': action.name,
      'amount': amount,
      'previous_quantity': previousQuantity,
      'new_quantity': newQuantity,
      'note': note.trim(),
      'logged_at': optimisticLog.loggedAt.toUtc().toIso8601String(),
      'local_log_id': optimisticLog.id,
    };

    try {
      if (remote == null) throw const _OfflineException();
      final result = await _applyRemoteAction(userId, payload);
      final logMap = result['log'];
      final itemMap = result['item'];
      final log = logMap is Map
          ? ConsumptionLog.fromMap(Map<String, dynamic>.from(logMap))
          : optimisticLog;
      if (itemMap is Map) {
        await local.upsertRecord(
          userId,
          itemType.name,
          Map<String, dynamic>.from(itemMap),
        );
      }
      await local.upsertRecord(userId, 'log', log.toMap());
      return log;
    } catch (error) {
      if (!isConnectivityError(error) && error is! _OfflineException) rethrow;
      await _cacheOptimisticQuantity(
        userId: userId,
        itemType: itemType,
        itemId: itemId,
        newQuantity: newQuantity,
      );
      await local.upsertRecord(userId, 'log', optimisticLog.toMap());
      await local.enqueue(
        PendingOperation(
          id: operationId,
          userId: userId,
          type: 'inventory_action',
          payload: payload,
          createdAt: DateTime.now(),
        ),
      );
      return optimisticLog;
    }
  }

  Future<Map<String, dynamic>> _applyRemoteAction(
    String userId,
    Map<String, dynamic> payload,
  ) async {
    if (_atomicRpcAvailable != false) {
      try {
        final response = await remote!.rpc(
          'apply_inventory_action',
          params: {
            'p_operation_id': payload['operation_id'],
            'p_item_id': payload['item_id'],
            'p_item_type': payload['item_type'],
            'p_action': payload['action'],
            'p_amount': payload['amount'],
            'p_note': payload['note'],
            'p_logged_at': payload['logged_at'],
          },
        );
        _atomicRpcAvailable = true;
        return Map<String, dynamic>.from(response as Map);
      } on PostgrestException catch (error) {
        if (!_isMissingFunction(error)) rethrow;
        _atomicRpcAvailable = false;
      }
    }
    return _compatibilityAction(userId, payload);
  }

  Future<Map<String, dynamic>> _compatibilityAction(
    String userId,
    Map<String, dynamic> payload,
  ) async {
    final table = payload['item_type'] == 'chemical'
        ? 'chemicals'
        : 'apparatus';
    final itemId = payload['item_id'] as String;
    final previous = _asNum(payload['previous_quantity']);
    final updated = await remote!
        .from(table)
        .update({'quantity': payload['new_quantity']})
        .eq('id', itemId)
        .select()
        .single();
    try {
      final logPayload = {
        'id': payload['local_log_id'],
        'user_id': userId,
        'item_id': itemId,
        'item_type': payload['item_type'],
        'action': payload['action'],
        'amount': payload['amount'],
        'note': payload['note'],
        'logged_at': payload['logged_at'],
      };
      final log = await remote!
          .from('consumption_logs')
          .insert(logPayload)
          .select()
          .single();
      return {'item': updated, 'log': log};
    } catch (_) {
      // Best-effort compensation for deployments that have not installed the
      // additive transactional RPC yet.
      await remote!.from(table).update({'quantity': previous}).eq('id', itemId);
      rethrow;
    }
  }

  Future<void> _cacheOptimisticQuantity({
    required String userId,
    required ItemKind itemType,
    required String itemId,
    required double newQuantity,
  }) async {
    final rows = await local.loadRecords(userId, itemType.name);
    final current = rows.where((row) => row['id'] == itemId).firstOrNull;
    if (current == null) return;
    await local.upsertRecord(userId, itemType.name, {
      ...current,
      'quantity': newQuantity,
    });
  }

  /// Reverses a logged action: the quantity is restored and the log removed.
  /// Queued for later if the phone is offline, so undo works on a bad signal.
  Future<double> revertAction({
    required String userId,
    required ConsumptionLog log,
    required double currentQuantity,
  }) async {
    final restored = switch (log.action) {
      InventoryAction.restock => (currentQuantity - log.amount)
          .clamp(0, double.infinity)
          .toDouble(),
      InventoryAction.consume ||
      InventoryAction.breakage => currentQuantity + log.amount,
    };
    final table = log.itemType == ItemKind.chemical ? 'chemicals' : 'apparatus';
    final delta = deltaForUndo(log.action, log.amount);

    // Whether the shelf was already restored on the server. Two writes cannot
    // both land or both fail, so if the delete below is the one that failed, the
    // queued change must only remove the log — replaying the delta as well would
    // credit the same amount a second time.
    var quantityWritten = false;
    try {
      if (remote == null) throw const _OfflineException();
      await remote!
          .from(table)
          .update({'quantity': restored})
          .eq('id', log.itemId);
      quantityWritten = true;
      await remote!.from('consumption_logs').delete().eq('id', log.id);
    } catch (error) {
      if (!isConnectivityError(error) && error is! _OfflineException) rethrow;
      await local.enqueue(
        PendingOperation(
          id: _uuid.v4(),
          userId: userId,
          type: 'undo_action',
          // A delta, never `restored`: the queue may be replayed hours after it
          // was written, by which time the number the phone is showing here is a
          // guess about the past, and writing it to the server would erase any
          // restock made from another device in the meantime.
          payload: <String, dynamic>{
            'v': outboxPayloadVersion,
            'log': log.toMap(),
            'item_id': log.itemId,
            'item_type': log.itemType.name,
            'delta_action': delta.action.name,
            'delta_amount': delta.amount,
            if (quantityWritten) 'quantity_written': true,
          },
          createdAt: DateTime.now(),
        ),
      );
    }

    final rows = await local.loadRecords(userId, log.itemType.name);
    final current = rows
        .where((row) => row['id'] == log.itemId)
        .firstOrNull;
    if (current != null) {
      await local.upsertRecord(userId, log.itemType.name, {
        ...current,
        'quantity': restored,
      });
    }
    await local.deleteRecord(userId, 'log', log.id);
    return restored;
  }

  /// Corrects an entry that was logged wrong, days later.
  ///
  /// Nothing is guessed at: the quantity is first wound back to what it was
  /// before the old entry, then wound forward by the corrected entry, so the
  /// shelf ends up exactly where it would have been had the entry been right
  /// the first time. The log keeps its id, so the report simply shows the
  /// corrected numbers.
  Future<double> correctAction({
    required String userId,
    required ConsumptionLog log,
    required InventoryAction action,
    required double amount,
    required String note,
    required DateTime loggedAt,
    required double currentQuantity,
  }) async {
    final corrected = quantityAfterCorrection(
      currentQuantity: currentQuantity,
      oldAction: log.action,
      oldAmount: log.amount,
      newAction: action,
      newAmount: amount,
    );
    final table = log.itemType == ItemKind.chemical ? 'chemicals' : 'apparatus';
    final delta = deltaForCorrection(
      oldAction: log.action,
      oldAmount: log.amount,
      newAction: action,
      newAmount: amount,
    );
    final fields = <String, dynamic>{
      'action': action.name,
      'amount': amount,
      'note': note.trim(),
      'logged_at': localDayAtNoon(loggedAt).toUtc().toIso8601String(),
    };

    // Two writes, and the connection can drop between them. Recording which
    // half landed is what stops a replay from correcting the same quantity
    // twice — or from editing a log whose number never moved.
    var logWritten = false;
    var quantityWritten = false;
    try {
      if (remote == null) throw const _OfflineException();
      await remote!
          .from('consumption_logs')
          .update(fields)
          .eq('id', log.id);
      logWritten = true;
      await remote!
          .from(table)
          .update({'quantity': corrected})
          .eq('id', log.itemId);
      quantityWritten = true;
    } catch (error) {
      if (!isConnectivityError(error) && error is! _OfflineException) rethrow;
      await local.enqueue(
        PendingOperation(
          id: _uuid.v4(),
          userId: userId,
          type: 'correct_action',
          payload: {
            'log_id': log.id,
            'item_id': log.itemId,
            'item_type': log.itemType.name,
            'fields': fields,
            // Null when the edit does not move the quantity at all — a
            // breakage rewritten as a consume of the same size. Then only the
            // log row needs replaying, and no number is touched.
            if (delta != null) ...<String, dynamic>{
              'delta_action': delta.action.name,
              'delta_amount': delta.amount,
            },
            if (logWritten) 'log_written': true,
            if (quantityWritten) 'quantity_written': true,
          },
          createdAt: DateTime.now(),
        ),
      );
    }

    final rows = await local.loadRecords(userId, log.itemType.name);
    final current = rows.where((row) => row['id'] == log.itemId).firstOrNull;
    if (current != null) {
      await local.upsertRecord(userId, log.itemType.name, {
        ...current,
        'quantity': corrected,
      });
    }
    await local.upsertRecord(userId, 'log', {
      ...log.toMap(),
      ...fields,
    });
    return corrected;
  }

  /// Removes an item from the shelf without erasing its history.
  ///
  /// Every entry in `consumption_logs` stays, so the Log and monthly reports
  /// still account for what was used before the item was removed. The history
  /// screen resolves names from the live shelf and deliberately shows an
  /// 'item no longer on the shelf' row for an id it cannot name.
  Future<void> deleteItem({
    required String userId,
    required ItemKind type,
    required String id,
  }) async {
    final table = type == ItemKind.chemical ? 'chemicals' : 'apparatus';
    if (remote == null) {
      throw StateError('Deleting items requires a connection.');
    }
    await remote!.from(table).delete().eq('id', id);
    await local.deleteRecord(userId, type.name, id);
  }

  /// The quantity the app actually saved for an item, or null if it has none.
  ///
  /// Screens use this instead of adding the amount to whatever they were
  /// showing: after a write the cached row is the truth — the server's own
  /// number when the change went through, the optimistic one when it is queued
  /// — and re-deriving it from a stale value is how two devices drift apart
  /// while both believe they agree.
  Future<double?> cachedQuantity({
    required String userId,
    required ItemKind type,
    required String id,
  }) async {
    final rows = await local.loadRecords(userId, type.name);
    final row = rows.where((value) => value['id'] == id).firstOrNull;
    if (row == null) return null;
    final quantity = row['quantity'];
    return quantity is num ? quantity.toDouble() : null;
  }

  /// Items with changes still waiting to reach the server.
  ///
  /// Deleting one of these would leave queued work pointing at an item that no
  /// longer exists: the change would fail on every retry and end up stuck, with
  /// nothing on screen explaining why. Deleting is refused instead.
  Future<Set<String>> queuedItemIds(String userId) async {
    final outbox = [
      ...await local.pendingOperations(userId),
      ...await local.stuckOperations(userId),
    ];
    final ids = <String>{};
    for (final operation in outbox) {
      final id = operation.payload['item_id'] ?? operation.payload['id'];
      if (id is String) ids.add(id);
    }
    return ids;
  }

  /// Changes the server refused, still kept in the outbox for inspection.
  Future<List<PendingOperation>> stuckOperations(String userId) =>
      local.stuckOperations(userId);

  /// Puts a refused change back in line once the user has fixed whatever the
  /// server objected to.
  Future<void> retryOperation(String id) => local.retryOperation(id);

  /// Sends everything queued, oldest first, and returns what is still waiting.
  ///
  /// The queue is walked one *item* at a time rather than as a single flat list.
  /// Two changes to the same bottle must be applied in the order they were made,
  /// so a failure stops that bottle's chain — but it used to `break` out of the
  /// whole loop, which meant one rejected operation anywhere in the outbox
  /// silently stopped every other item from ever syncing again. With a retry
  /// budget that nothing read, that combination is how a queue wedged forever
  /// while the badge stayed a number nobody could explain.
  Future<int> syncPending(String userId) async {
    if (remote == null) return local.pendingCount(userId);
    final operations = await local.pendingOperations(userId);
    for (final group in outboxGroups(operations)) {
      for (final operation in group) {
        try {
          await _deliver(operation, userId);
          await local.completeOperation(operation.id);
        } catch (error) {
          // A dropped connection is not a rejection: leave the attempt budget
          // untouched so a long offline stretch cannot strand unsynced logs in
          // the "stuck" state. Genuine server errors still get a finite budget.
          if (!isConnectivityError(error)) {
            await local.markAttempt(operation.id, error);
          }
          break;
        }
      }
    }
    return local.pendingCount(userId);
  }

  /// Everything the app will do on the user's behalf for one queued change.
  Future<void> _deliver(
    PendingOperation operation,
    String userId,
  ) async {
    final payload = operation.payload;
    switch (operation.type) {
      case 'add_chemical':
        await remote!.from('chemicals').upsert(payload);
      case 'add_apparatus':
        await remote!.from('apparatus').upsert(payload);
      case 'inventory_action':
        await _applyRemoteAction(userId, payload);
      case 'update_item':
        final table = payload['item_type'] == 'chemical'
            ? 'chemicals'
            : 'apparatus';
        await remote!
            .from(table)
            .update(Map<String, dynamic>.from(payload['changes'] as Map))
            .eq('id', payload['id']);
      case 'undo_action':
        await _replayUndo(operation);
      case 'correct_action':
        await _replayCorrect(operation);
      default:
        throw StateError('Unknown operation ${operation.type}');
    }
  }

  Future<void> _replayUndo(PendingOperation operation) async {
    final payload = operation.payload;
    final log = ConsumptionLog.fromMap(
      Map<String, dynamic>.from(payload['log'] as Map),
    );
    final table = log.itemType == ItemKind.chemical
        ? 'chemicals'
        : 'apparatus';
    // The log goes first, deliberately. Undo is two writes with no transaction
    // across them, so the order decides what a retry does: apply the quantity and
    // then fail to delete the log, and the next attempt reads the moved quantity,
    // passes the compare-and-set, and credits the same amount a second time — a
    // silent error that compounds on every retry. Delete the log first, and a
    // retry re-deletes nothing (a no-op) and applies the delta exactly once. The
    // leftover case is a log removed with the quantity not yet restored, which is
    // recoverable: the payload still carries the amount, and Settings names it.
    await remote!.from('consumption_logs').delete().eq('id', log.id);
    // The shelf was already restored before this change was queued: the only
    // thing left to send was the log deletion that just landed.
    if (payload['quantity_written'] == true) return;
    // Derived from the log itself rather than from `payload['v']`, so a queue
    // written before deltas existed replays correctly too: the log carries the
    // action and the amount, which is all an inverse needs. Nothing on a phone
    // has to be rewritten by an upgrade.
    await _applyDelta(
      table: table,
      itemId: log.itemId,
      delta: deltaForUndo(log.action, log.amount),
    );
    await local.markProgress(operation.id, {'quantity_written': true});
  }

  Future<void> _replayCorrect(PendingOperation operation) async {
    final payload = operation.payload;
    final itemType = payload['item_type'] as String;
    final table = itemType == 'apparatus' ? 'apparatus' : 'chemicals';
    final logId = payload['log_id'] as String;
    final fields = Map<String, dynamic>.from(payload['fields'] as Map);
    final action = payload['delta_action'];
    final amount = payload['delta_amount'];
    // Which half of this two-write change already landed, either while the user
    // was online or on an earlier replay. Both flags are written into the queued
    // operation itself, so the intent survives a restart.
    final logDone = payload['log_written'] == true;
    final quantityDone =
        payload['quantity_written'] == true ||
        payload['delta_written'] == true;

    if (action is String && amount is num) {
      if (!logDone) {
        final existing = await remote!
            .from('consumption_logs')
            .select('id')
            .eq('id', logId);
        // The entry was undone or removed on another device, so there is
        // nothing left to correct. The shelf is left exactly as it is: applying
        // the delta to an entry that no longer exists would move a quantity no
        // log explains.
        if (existing.isEmpty) return;
      }
      if (!quantityDone) {
        await _applyDelta(
          table: table,
          itemId: payload['item_id'] as String,
          delta: QuantityDelta(
            InventoryAction.values.byName(action),
            amount.toDouble(),
          ),
        );
        // Recorded before the log edit, because the log edit is the cheaper of
        // the two to repeat: skipping a landed delta is what keeps the ledger
        // right, re-writing a log row changes nothing.
        await local.markProgress(operation.id, {'delta_written': true});
      }
      if (!logDone) {
        await remote!.from('consumption_logs').update(fields).eq('id', logId);
      }
      return;
    }
    // A correction queued by an older build carries no `v`, only an absolute
    // quantity, and it carries no old action or amount, so the delta cannot be
    // recovered from it. Apply it as it was always applied. A *versioned*
    // payload with no delta is a note-only edit, and must not touch a quantity
    // even if a `quantity` key appears in it for another reason. Once every
    // phone in use has queued at least one correction, this branch has no
    // readers left.
    final legacy = payload['quantity'];
    if (legacy is num && payload['v'] == null) {
      await remote!
          .from(table)
          .update({'quantity': legacy.toDouble()})
          .eq('id', payload['item_id'] as String);
    }
    if (!logDone) {
      await remote!.from('consumption_logs').update(fields).eq('id', logId);
    }
  }

  /// Applies a quantity change to whatever the server holds at replay time.
  ///
  /// Read, adjust, then write back only if the row still holds the value that was
  /// read — the same compare-and-set the transactional RPC uses internally. If it
  /// does not, another device moved this bottle while the phone was offline, so
  /// the operation is retried against the new value rather than over it. A change
  /// that would take the quantity below zero fails loudly instead of clamping:
  /// an undo that quietly lands as a partial number is a ledger that no longer
  /// balances, and `apply_inventory_action` raises rather than clamps too.
  Future<void> _applyDelta({
    required String table,
    required String itemId,
    required QuantityDelta delta,
  }) async {
    final client = remote!;
    for (var attempt = 0; attempt < 2; attempt++) {
      final row = await client
          .from(table)
          .select('quantity')
          .eq('id', itemId)
          .maybeSingle();
      if (row == null) {
        throw StateError('this item was deleted on another device');
      }
      final observed = _asNum(row['quantity']);
      if (delta.effect < 0 && observed + delta.effect < -0.0001) {
        throw StateError(
          'only $observed left, and this change needs ${delta.amount}',
        );
      }
      final updated = await client
          .from(table)
          .update({'quantity': observed + delta.effect})
          .eq('id', itemId)
          .eq('quantity', observed)
          .select('id');
      if (updated.isNotEmpty) return;
    }
    throw StateError('still changing on another device; will try again');
  }

  static List<Map<String, dynamic>> _mapList(dynamic value) => (value as List)
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();

  static double _quantityAfter(
    double current,
    InventoryAction action,
    double amount,
  ) => switch (action) {
    InventoryAction.consume ||
    InventoryAction.breakage => (current - amount).clamp(0, double.infinity),
    InventoryAction.restock => current + amount,
  };

  static double _asNum(Object? value) => (value as num).toDouble();

  static bool _isMissingFunction(PostgrestException error) =>
      error.code == 'PGRST202' ||
      error.message.toLowerCase().contains('function');
}

class _OfflineException implements Exception {
  const _OfflineException();
}

