import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../features/inventory/domain/models.dart';
import '../../features/inventory/domain/outbox.dart';

class LocalDatabase {
  Database? _database;

  Future<Database> get database async => _database ??= await _open();

  Future<Database> _open() async {
    final root = await getDatabasesPath();
    return openDatabase(
      p.join(root, 'lab_wizard_v2_offline.db'),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE cache_records (
            user_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            record_id TEXT NOT NULL,
            body TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            PRIMARY KEY (user_id, kind, record_id)
          )
        ''');
        await db.execute('''
          CREATE TABLE outbox (
            id TEXT PRIMARY KEY,
            user_id TEXT NOT NULL,
            type TEXT NOT NULL,
            payload TEXT NOT NULL,
            created_at TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            last_error TEXT
          )
        ''');
        await db.execute(
          'CREATE INDEX outbox_user_created ON outbox(user_id, created_at)',
        );
      },
    );
  }

  Future<List<Map<String, dynamic>>> loadRecords(
    String userId,
    String kind,
  ) async {
    final db = await database;
    final rows = await db.query(
      'cache_records',
      columns: ['body'],
      where: 'user_id = ? AND kind = ?',
      whereArgs: [userId, kind],
    );
    return rows
        .map(
          (row) => jsonDecode(row['body']! as String) as Map<String, dynamic>,
        )
        .toList(growable: false);
  }

  Future<void> replaceRecords(
    String userId,
    String kind,
    Iterable<Map<String, dynamic>> records,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'cache_records',
        where: 'user_id = ? AND kind = ?',
        whereArgs: [userId, kind],
      );
      final batch = txn.batch();
      final now = DateTime.now().toIso8601String();
      for (final record in records) {
        batch.insert('cache_records', {
          'user_id': userId,
          'kind': kind,
          'record_id': record['id'] as String,
          'body': jsonEncode(record),
          'updated_at': now,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> upsertRecord(
    String userId,
    String kind,
    Map<String, dynamic> record,
  ) async {
    final db = await database;
    await db.insert('cache_records', {
      'user_id': userId,
      'kind': kind,
      'record_id': record['id'] as String,
      'body': jsonEncode(record),
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteRecord(String userId, String kind, String id) async {
    final db = await database;
    await db.delete(
      'cache_records',
      where: 'user_id = ? AND kind = ? AND record_id = ?',
      whereArgs: [userId, kind, id],
    );
  }

  Future<void> enqueue(PendingOperation operation) async {
    final db = await database;
    await db.insert(
      'outbox',
      operation.toDatabase(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Queued changes the app still intends to send.
  ///
  /// Operations past [maxAttempts] are deliberately excluded: they are no longer
  /// "about to sync", and counting them here was what made the badge a permanent
  /// lie. They stay in the table — [stuckOperations] reads them — because a row
  /// the user typed is never thrown away because the server disagreed with it.
  Future<List<PendingOperation>> pendingOperations(
    String userId, {
    int maxAttempts = outboxAttemptBudget,
  }) async {
    final db = await database;
    final rows = await db.query(
      'outbox',
      where: 'user_id = ? AND attempts < ?',
      whereArgs: [userId, maxAttempts],
      orderBy: 'created_at ASC',
    );
    return rows.map(PendingOperation.fromDatabase).toList(growable: false);
  }

  /// Queued changes that have stopped being retryable, oldest last.
  Future<List<PendingOperation>> stuckOperations(String userId) async {
    final db = await database;
    final rows = await db.query(
      'outbox',
      where: 'user_id = ? AND attempts >= ?',
      whereArgs: [userId, outboxAttemptBudget],
      orderBy: 'created_at ASC',
    );
    return rows.map(PendingOperation.fromDatabase).toList(growable: false);
  }

  Future<void> markAttempt(String id, Object error) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE outbox SET attempts = attempts + 1, last_error = ? WHERE id = ?',
      [error.toString(), id],
    );
  }

  /// Records how far a two-write change got before the connection dropped.
  ///
  /// Undo and correction each touch a log row and a quantity, and the server
  /// cannot commit both at once. Writing the progress into the queued operation
  /// is what lets a replay *finish* the change instead of repeating the half
  /// that already landed — without it, a dropped connection after the first
  /// write credits or debits the same amount twice, which is a ledger that no
  /// longer balances and nothing in the interface to show for it.
  Future<void> markProgress(String id, Map<String, dynamic> progress) async {
    final db = await database;
    final rows = await db.query(
      'outbox',
      columns: ['payload'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final payload =
        jsonDecode(rows.first['payload']! as String) as Map<String, dynamic>;
    await db.update(
      'outbox',
      {'payload': jsonEncode({...payload, ...progress})},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> completeOperation(String id) async {
    final db = await database;
    await db.delete('outbox', where: 'id = ?', whereArgs: [id]);
  }

  /// Changes still worth retrying. Pair with [stuckCount]; a row is in exactly
  /// one of the two, so the two numbers together are the size of the outbox.
  Future<int> pendingCount(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM outbox WHERE user_id = ? AND attempts < ?',
      [userId, outboxAttemptBudget],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Changes the server has rejected [outboxAttemptBudget] times.
  ///
  /// These are the ones the interface has to say something about. A failed
  /// upload that is invisible is a user who believes a number that was never
  /// saved, which is a worse outcome than an error message.
  Future<int> stuckCount(String userId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM outbox WHERE user_id = ? AND attempts >= ?',
      [userId, outboxAttemptBudget],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Puts a stuck change back in line, e.g. after the user has fixed the reason.
  Future<void> retryOperation(String id) async {
    final db = await database;
    await db.rawUpdate(
      'UPDATE outbox SET attempts = 0, last_error = NULL WHERE id = ?',
      [id],
    );
  }

  /// Removes this user's private data from the device.
  ///
  /// [keepOutbox] keeps queued operations, because those are the user's
  /// unsynced work — signing out should never silently destroy it. The outbox
  /// is keyed by user id, so it cannot leak into another account.
  Future<void> clearUser(String userId, {bool keepOutbox = false}) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'cache_records',
        where: 'user_id = ?',
        whereArgs: [userId],
      );
      if (!keepOutbox) {
        await txn.delete('outbox', where: 'user_id = ?', whereArgs: [userId]);
      }
    });
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
