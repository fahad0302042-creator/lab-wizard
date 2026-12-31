import 'dart:async';

import 'package:collection/collection.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../core/database/local_database.dart';
import '../core/error_text.dart';
import '../core/notifications/notification_service.dart';
import '../core/sound/sound_service.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/chalk_theme.dart';
import '../features/inventory/data/inventory_repository.dart';
import '../features/inventory/domain/item_view.dart';
import '../features/inventory/domain/models.dart';

final supabaseClientProvider = Provider<SupabaseClient?>((ref) {
  return AppConfig.hasSupabase ? Supabase.instance.client : null;
});

final soundServiceProvider = Provider<SoundService>((ref) {
  final service = SoundService();
  return service;
});

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  final database = LocalDatabase();
  ref.onDispose(() => unawaited(database.close()));
  return database;
});

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  return InventoryRepository(
    local: ref.watch(localDatabaseProvider),
    remote: ref.watch(supabaseClientProvider),
  );
});

enum AuthPhase {
  setupRequired,
  signedOut,
  signingIn,
  signedIn,
  awaitingVerification,
}

class AuthState {
  const AuthState({required this.phase, this.user, this.error});

  final AuthPhase phase;
  final User? user;
  final String? error;

  bool get isBusy => phase == AuthPhase.signingIn;

  AuthState copyWith({AuthPhase? phase, User? user, String? error}) =>
      AuthState(
        phase: phase ?? this.phase,
        user: user ?? this.user,
        error: error,
      );
}

final authProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

class AuthController extends Notifier<AuthState> {
  StreamSubscription<dynamic>? _subscription;

  @override
  AuthState build() {
    final client = ref.watch(supabaseClientProvider);
    if (client == null) {
      return const AuthState(phase: AuthPhase.setupRequired);
    }
    final user = client.auth.currentUser;
    _subscription = client.auth.onAuthStateChange.listen((change) {
      final nextUser = change.session?.user;
      if (nextUser == null) {
        state = const AuthState(phase: AuthPhase.signedOut);
        ref.read(inventoryProvider.notifier).clearMemory();
      } else {
        state = AuthState(phase: AuthPhase.signedIn, user: nextUser);
      }
    });
    ref.onDispose(() => unawaited(_subscription?.cancel()));
    return AuthState(
      phase: user == null ? AuthPhase.signedOut : AuthPhase.signedIn,
      user: user,
    );
  }

  Future<void> signIn(String email, String password) async {
    final client = ref.read(supabaseClientProvider);
    if (client == null) return;
    state = const AuthState(phase: AuthPhase.signingIn);
    try {
      final response = await client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      state = AuthState(phase: AuthPhase.signedIn, user: response.user);
    } on AuthException catch (error) {
      state = AuthState(phase: AuthPhase.signedOut, error: error.message);
    } catch (_) {
      state = const AuthState(
        phase: AuthPhase.signedOut,
        error: 'Could not connect. Check your internet and try again.',
      );
    }
  }

  Future<void> signUp(String name, String email, String password) async {
    final client = ref.read(supabaseClientProvider);
    if (client == null) return;
    state = const AuthState(phase: AuthPhase.signingIn);
    try {
      final response = await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'name': name.trim()},
      );
      if (response.session == null) {
        state = const AuthState(phase: AuthPhase.awaitingVerification);
      } else {
        state = AuthState(phase: AuthPhase.signedIn, user: response.user);
      }
    } on AuthException catch (error) {
      state = AuthState(phase: AuthPhase.signedOut, error: error.message);
    } catch (_) {
      state = const AuthState(
        phase: AuthPhase.signedOut,
        error: 'Could not create the account. Please try again.',
      );
    }
  }

  Future<void> signOut() async {
    final client = ref.read(supabaseClientProvider);
    final userId = state.user?.id;
    try {
      await client?.auth.signOut();
    } finally {
      if (userId != null) {
        // Keep the outbox: anything not yet uploaded is the user's work.
        await ref
            .read(localDatabaseProvider)
            .clearUser(userId, keepOutbox: true);
      }
      ref.read(inventoryProvider.notifier).clearMemory();
      state = const AuthState(phase: AuthPhase.signedOut);
    }
  }
}

class AppPreferences {
  const AppPreferences({
    this.themeMode = ThemeMode.system,
    this.reduceMotion = false,
    this.lowStockAlerts = false,
    this.compactRows = false,
    this.dailyCheck = false,
    this.dailyCheckHour = 9,
    this.quickLogIds = const [],
    this.quickLogPieces = 1,
    this.soundEffects = true,
    this.boardSkin = ChalkBoard.green,
    this.markerMode = false,
  });

  final ThemeMode themeMode;
  final bool reduceMotion;

  /// Which apparatus pieces sit on the Quick log bench, in card order. Empty
  /// means "not chosen yet" and the bench falls back to the first six pieces
  /// of apparatus (lowest stock first). Stored in SharedPreferences, changed
  /// from Settings or by holding a card on the Quick log screen.
  final List<String> quickLogIds;

  /// How many pieces one Quick log swipe records (1 by default). A breakage
  /// of one test tube is the common case; a whole rack at once is a
  /// deliberate choice made in Settings.
  final int quickLogPieces;

  /// Short feedback sounds on actions (swipes, saves, refusals). On by
  /// default; the phone's own silent mode is honoured on top of this.
  final bool soundEffects;

  /// Drops subtitles and jar ticks so a long shelf fits more per screen.
  final bool compactRows;

  /// One scheduled reminder a day, so an untouched shelf still gets noticed.
  final bool dailyCheck;

  /// Local hour for that reminder, 0–23.
  final int dailyCheckHour;

  /// Off until the user says yes, and off again if they switch it off. The
  /// phone's own permission is the second gate, checked before every send.
  final bool lowStockAlerts;

  /// Which board the app is drawn on: green, slate or night.
  ///
  /// Not a cosmetic toggle. Green is the classroom board, slate reads as a
  /// planning wall, and night is the one to pick for a dark storeroom or for
  /// anyone who finds a bright field uncomfortable — the three skins differ in
  /// luminance by over 4:1, so this changes what the app feels like to look at
  /// for an hour. Chosen per person because chalk is a surface, and people own
  /// different surfaces.
  final ChalkBoard boardSkin;

  /// Dry-erase mode: one stroke pass, no dust, heavier text floors.
  ///
  /// The handwritten marks depend on texture to read as drawn. On a projector,
  /// on a screen-share, or for anyone who finds the wobble hard to parse, this
  /// trades the chalk for a marker and keeps the geometry. It also lifts the
  /// minimum text size, because the reason the small sizes work at all on a
  /// board is the weight of the stroke.
  final bool markerMode;

  AppPreferences copyWith({
    ThemeMode? themeMode,
    bool? reduceMotion,
    bool? lowStockAlerts,
    bool? compactRows,
    bool? dailyCheck,
    int? dailyCheckHour,
    List<String>? quickLogIds,
    int? quickLogPieces,
    bool? soundEffects,
    ChalkBoard? boardSkin,
    bool? markerMode,
  }) => AppPreferences(
    themeMode: themeMode ?? this.themeMode,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    lowStockAlerts: lowStockAlerts ?? this.lowStockAlerts,
    compactRows: compactRows ?? this.compactRows,
    dailyCheck: dailyCheck ?? this.dailyCheck,
    dailyCheckHour: dailyCheckHour ?? this.dailyCheckHour,
    quickLogIds: quickLogIds ?? this.quickLogIds,
    quickLogPieces: quickLogPieces ?? this.quickLogPieces,
    soundEffects: soundEffects ?? this.soundEffects,
    boardSkin: boardSkin ?? this.boardSkin,
    markerMode: markerMode ?? this.markerMode,
  );
}

final preferencesProvider =
    NotifierProvider<PreferencesController, AppPreferences>(
      PreferencesController.new,
    );

class PreferencesController extends Notifier<AppPreferences> {
  @override
  AppPreferences build() {
    unawaited(_restore());
    return const AppPreferences();
  }

  Future<void> _restore() async {
    // Preferences are a convenience: if the platform store is unavailable
    // (a unit test, or a broken plugin registration) the app keeps its
    // defaults rather than crashing on the first frame.
    final SharedPreferences preferences;
    try {
      preferences = await SharedPreferences.getInstance();
    } catch (_) {
      return;
    }
    final savedTheme = preferences.getString('theme');
    state = AppPreferences(
      themeMode: switch (savedTheme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      reduceMotion: preferences.getBool('reduce_motion') ?? false,
      boardSkin: ChalkBoard.values.asNameMap()[
            preferences.getString('board_skin')] ??
        ChalkBoard.green,
      markerMode: preferences.getBool('marker_mode') ?? false,
      lowStockAlerts: preferences.getBool('low_stock_alerts') ?? false,
      compactRows: preferences.getBool('compact_rows') ?? false,
      dailyCheck: preferences.getBool('daily_check') ?? false,
      dailyCheckHour: preferences.getInt('daily_check_hour') ?? 9,
      quickLogIds: preferences.getStringList('quick_log_ids') ?? const [],
      quickLogPieces: (preferences.getInt('quick_log_pieces') ?? 1).clamp(1, 9),
      soundEffects: preferences.getBool('sound_effects') ?? true,
    );
    // Keep the sound service in step with the stored switch, so the first
    // action after launch already obeys it.
    ref.read(soundServiceProvider).setEnabled(state.soundEffects);
  }

  /// Refresh the zone and schedule when the app opens or returns to foreground.
  Future<void> refreshDailyReminder() async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool('daily_check') != true) return;
    await ref.read(notificationServiceProvider).scheduleDailyReminder(
      hour: preferences.getInt('daily_check_hour') ?? 9,
      title: 'Lab Wizard check',
      body: 'Open the app to see what needs ordering.',
    );
  }

  Future<void> setTheme(ThemeMode value) async {
    state = state.copyWith(themeMode: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('theme', value.name);
  }

  Future<void> setSoundEffects(bool value) async {
    state = state.copyWith(soundEffects: value);
    final service = ref.read(soundServiceProvider);
    service.setEnabled(value);
    if (value) {
      unawaited(service.init());
      service.play(LabSound.tick);
    }
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool('sound_effects', value);
    } catch (_) {
      // The in-memory switch still applies for this session.
    }
  }

  Future<void> setReduceMotion(bool value) async {
    state = state.copyWith(reduceMotion: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('reduce_motion', value);
  }

  Future<void> setBoardSkin(ChalkBoard value) async {
    state = state.copyWith(boardSkin: value);
    final preferences = await SharedPreferences.getInstance();
    // Stored by name, not index: an index silently reinterprets itself if
    // `ChalkBoard` is ever reordered or extended, and the user would wake up on
    // a different board with no way to tell that anything had changed.
    await preferences.setString('board_skin', value.name);
  }

  Future<void> setMarkerMode(bool value) async {
    state = state.copyWith(markerMode: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('marker_mode', value);
  }

  /// Turning the daily check on asks for notification permission and schedules
  /// the reminder in the same breath; leaving it to a separate step is how a
  /// switch ends up on with nothing behind it.
  Future<bool> setDailyCheck(bool value) async {
    final service = ref.read(notificationServiceProvider);
    if (value) {
      final granted = await service.requestPermission();
      if (!granted) return false;
      final scheduled = await service.scheduleDailyReminder(
        hour: state.dailyCheckHour,
        title: 'Lab Wizard check',
        body: 'Open the app to see what needs ordering.',
      );
      if (!scheduled) return false;
    } else {
      await service.cancelDailyReminder();
    }
    state = state.copyWith(dailyCheck: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('daily_check', value);
    return true;
  }

  Future<bool> setDailyCheckHour(int hour) async {
    if (state.dailyCheck) {
      final scheduled = await ref.read(notificationServiceProvider)
          .scheduleDailyReminder(
            hour: hour,
            title: 'Lab Wizard check',
            body: 'Open the app to see what needs ordering.',
          );
      if (!scheduled) return false;
    }
    state = state.copyWith(dailyCheckHour: hour);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt('daily_check_hour', hour);
    return true;
  }

  Future<void> setCompactRows(bool value) async {
    state = state.copyWith(compactRows: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('compact_rows', value);
  }

  /// Replaces the Quick log bench with [ids] (at most six, in card order).
  Future<void> setQuickLogIds(List<String> ids) async {
    final next = ids.take(6).toList();
    state = state.copyWith(quickLogIds: next);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList('quick_log_ids', next);
    } catch (_) {
      // The in-memory bench still applies for this session.
    }
  }

  /// How many pieces one Quick log swipe records.
  Future<void> setQuickLogPieces(int pieces) async {
    final next = pieces.clamp(1, 9);
    state = state.copyWith(quickLogPieces: next);
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setInt('quick_log_pieces', next);
    } catch (_) {
      // The in-memory setting still applies for this session.
    }
  }

  /// Turning alerts on asks the phone for permission first. If the user says no
  /// to the system dialog, the switch stays off rather than lying about it.
  Future<bool> setLowStockAlerts(bool value) async {
    if (value) {
      final service = ref.read(notificationServiceProvider);
      final granted = await service.requestPermission();
      if (!granted) return false;
    }
    state = state.copyWith(lowStockAlerts: value);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('low_stock_alerts', value);
    return true;
  }
}

class InventoryState {
  const InventoryState({
    this.chemicals = const [],
    this.apparatus = const [],
    this.logs = const [],
    this.loading = false,
    this.refreshing = false,
    this.fromCache = false,
    this.pendingCount = 0,
    this.stuckCount = 0,
    this.error,
    this.lastUpdated,
  });

  final List<Chemical> chemicals;
  final List<Apparatus> apparatus;
  final List<ConsumptionLog> logs;
  final bool loading;
  final bool refreshing;
  final bool fromCache;
  final int pendingCount;

  /// Changes the server has refused outright, so no amount of waiting will fix
  /// them. Kept separate from [pendingCount] because "still trying" and "this
  /// never saved" are different sentences to show a person.
  final int stuckCount;

  /// True when the server is missing something the user typed, whether the
  /// upload is still being retried or has stopped being retried.
  ///
  /// This is what [fromCache] has to be measured against. Counting only
  /// [pendingCount] there meant that once an operation exhausted its retries it
  /// left the pending set, and the interface would then describe a screen holding
  /// an unsaved change as freshly loaded from the server.
  bool get unsynced => pendingCount + stuckCount > 0;
  final String? error;
  final DateTime? lastUpdated;

  /// Everything at or below its order level, empties first, then
  /// alphabetically — the order someone would work down a list.
  List<ItemView> get needsOrdering {
    final views = <ItemView>[
      ...chemicals.map(ItemView.fromChemical),
      ...apparatus.map(ItemView.fromApparatus),
    ].where((item) => item.metrics.signal != StockSignal.fine).toList();
    views.sort((a, b) {
      final aEmpty = a.quantity <= 0;
      final bEmpty = b.quantity <= 0;
      if (aEmpty != bEmpty) return aEmpty ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return views;
  }

  int get attentionCount =>
      chemicals.where((item) => item.stockState != StockState.healthy).length +
      apparatus.where((item) => item.stockState != StockState.healthy).length;

  InventoryState copyWith({
    List<Chemical>? chemicals,
    List<Apparatus>? apparatus,
    List<ConsumptionLog>? logs,
    bool? loading,
    bool? refreshing,
    bool? fromCache,
    int? pendingCount,
    int? stuckCount,
    String? error,
    bool clearError = false,
    DateTime? lastUpdated,
  }) => InventoryState(
    chemicals: chemicals ?? this.chemicals,
    apparatus: apparatus ?? this.apparatus,
    logs: logs ?? this.logs,
    loading: loading ?? this.loading,
    refreshing: refreshing ?? this.refreshing,
    fromCache: fromCache ?? this.fromCache,
    pendingCount: pendingCount ?? this.pendingCount,
    stuckCount: stuckCount ?? this.stuckCount,
    // Errors persist until explicitly replaced or cleared, so an offline
    // notice doesn't vanish just because something else changed.
    error: clearError ? null : (error ?? this.error),
    lastUpdated: lastUpdated ?? this.lastUpdated,
  );
}

final inventoryProvider = NotifierProvider<InventoryController, InventoryState>(
  InventoryController.new,
);

class InventoryController extends Notifier<InventoryState> {
  String? _activeUserId;

  InventoryRepository get _repository => ref.read(inventoryRepositoryProvider);

  @override
  InventoryState build() => const InventoryState();

  Future<void> bootstrap(String userId) async {
    if (_activeUserId == userId &&
        (state.loading || state.lastUpdated != null)) {
      return;
    }
    _activeUserId = userId;
    state = state.copyWith(loading: true);
    try {
      final cached = await _repository.loadCached(userId);
      if (_activeUserId != userId) return;
      _applySnapshot(cached, loading: true);
      await _repository.syncPending(userId);
      final fresh = await _repository.refresh(userId);
      if (_activeUserId != userId) return;
      _applySnapshot(fresh);
    } catch (_) {
      state = state.copyWith(
        loading: false,
        refreshing: false,
        fromCache: true,
        error: 'Offline copy shown. Pull down to try syncing again.',
      );
    }
  }

  Future<void> refresh() async {
    final userId = _activeUserId;
    if (userId == null) return;
    state = state.copyWith(refreshing: true);
    try {
      await _repository.syncPending(userId);
      _applySnapshot(await _repository.refresh(userId));
    } catch (_) {
      state = state.copyWith(
        refreshing: false,
        fromCache: true,
        error: 'Still offline — your saved copy is available.',
      );
    }
  }

  void _applySnapshot(InventorySnapshot snapshot, {bool loading = false}) {
    state = InventoryState(
      chemicals: snapshot.chemicals,
      apparatus: snapshot.apparatus,
      logs: snapshot.logs,
      loading: loading,
      fromCache: snapshot.fromCache,
      pendingCount: snapshot.pendingCount,
      stuckCount: snapshot.stuckCount,
      lastUpdated: DateTime.now(),
    );
  }

  Future<void> addChemical({
    required String name,
    required String formula,
    required String unit,
    required double quantity,
    required double threshold,
    required String notes,
  }) async {
    final userId = _requireUser();
    final item = await _repository.addChemical(
      userId: userId,
      name: name,
      formula: formula,
      unit: unit,
      quantity: quantity,
      threshold: threshold,
      notes: notes,
    );
    final cached = await _repository.loadCached(userId);
    state = state.copyWith(
      chemicals: [
        item,
        ...state.chemicals.where((value) => value.id != item.id),
      ],
      pendingCount: cached.pendingCount,
      stuckCount: cached.stuckCount,
    );
  }

  Future<void> addApparatus({
    required String name,
    required String category,
    required double quantity,
    required double threshold,
    required String notes,
  }) async {
    final userId = _requireUser();
    final item = await _repository.addApparatus(
      userId: userId,
      name: name,
      category: category,
      quantity: quantity,
      threshold: threshold,
      notes: notes,
    );
    final cached = await _repository.loadCached(userId);
    state = state.copyWith(
      apparatus: [
        item,
        ...state.apparatus.where((value) => value.id != item.id),
      ],
      pendingCount: cached.pendingCount,
      stuckCount: cached.stuckCount,
    );
  }

  Future<void> updateItem({
    required ItemKind type,
    required String id,
    required Map<String, dynamic> changes,
  }) async {
    final userId = _requireUser();
    final saved = await _repository.updateItem(
      userId: userId,
      type: type,
      id: id,
      changes: changes,
    );
    final cached = await _repository.loadCached(userId);
    state = state.copyWith(
      chemicals: type == ItemKind.chemical
          ? state.chemicals
                .map((item) => item.id == id ? Chemical.fromMap(saved) : item)
                .toList()
          : state.chemicals,
      apparatus: type == ItemKind.apparatus
          ? state.apparatus
                .map((item) => item.id == id ? Apparatus.fromMap(saved) : item)
                .toList()
          : state.apparatus,
      pendingCount: cached.pendingCount,
      stuckCount: cached.stuckCount,
      fromCache: cached.unsyncedCount > 0,
    );
  }

  Future<ConsumptionLog> applyAction({
    required String itemId,
    required ItemKind itemType,
    required InventoryAction action,
    required double amount,
    required String note,
    required DateTime date,
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero.');
    final userId = _requireUser();
    final view = itemType == ItemKind.chemical
        ? ItemView.fromChemical(
            state.chemicals.firstWhere((item) => item.id == itemId),
          )
        : ItemView.fromApparatus(
            state.apparatus.firstWhere((item) => item.id == itemId),
          );
    final current = view.quantity;
    if (action != InventoryAction.restock && amount > current) {
      throw StateError('Only ${formatQuantity(current)} available.');
    }
    final log = await _repository.applyAction(
      userId: userId,
      itemId: itemId,
      itemType: itemType,
      action: action,
      amount: amount,
      previousQuantity: current,
      note: note,
      loggedAt: date,
    );
    final nextQuantity = switch (action) {
      InventoryAction.restock => current + amount,
      InventoryAction.consume || InventoryAction.breakage => current - amount,
    };
    final cached = await _repository.loadCached(userId);
    state = state.copyWith(
      chemicals: itemType == ItemKind.chemical
          ? state.chemicals
                .map(
                  (item) => item.id == itemId
                      ? item.copyWith(quantity: nextQuantity)
                      : item,
                )
                .toList()
          : state.chemicals,
      apparatus: itemType == ItemKind.apparatus
          ? state.apparatus
                .map(
                  (item) => item.id == itemId
                      ? item.copyWith(quantity: nextQuantity)
                      : item,
                )
                .toList()
          : state.apparatus,
      logs: [log, ...state.logs.where((value) => value.id != log.id)],
      pendingCount: cached.pendingCount,
      stuckCount: cached.stuckCount,
      fromCache: cached.unsyncedCount > 0,
    );
    await _warnIfNowLow(view, after: nextQuantity);
    return log;
  }

  /// Applies a whole Quick-log round in one go, in the order staged.
  ///
  /// Each entry still goes through the same repository write as [applyAction],
  /// so the offline outbox is identical. One entry failing (a stale quantity,
  /// say) does not abandon the rest: it is reported back in `failures` and the
  /// logs that did write are returned, so the caller can offer a single undo
  /// for exactly what landed.
  Future<({List<ConsumptionLog> logs, List<String> failures})> applyRound(
    List<({
      String itemId,
      ItemKind itemType,
      InventoryAction action,
      double amount,
      String note,
      DateTime date,
    })> entries,
  ) async {
    final logs = <ConsumptionLog>[];
    final failures = <String>[];
    for (final entry in entries) {
      try {
        logs.add(
          await applyAction(
            itemId: entry.itemId,
            itemType: entry.itemType,
            action: entry.action,
            amount: entry.amount,
            note: entry.note,
            date: entry.date,
          ),
        );
      } catch (error) {
        failures.add(friendlyError(error));
      }
    }
    return (logs: logs, failures: failures);
  }

  /// Sends a notification only when this action *crossed* the line.
  ///
  /// Crossing matters: a shelf that is already low must not re-notify on every
  /// later use, and an item with no order level never warns at all — no level
  /// means nobody has decided what low is yet. Running out always warns.
  Future<void> _warnIfNowLow(ItemView item, {required double after}) async {
    final preferences = ref.read(preferencesProvider);
    if (!preferences.lowStockAlerts) return;
    if (after < 0) return;

    final wasLow = item.quantity <= 0 ||
        (item.threshold > 0 && item.quantity <= item.threshold);
    final isLow = after <= 0 || (item.threshold > 0 && after <= item.threshold);
    if (!isLow || wasLow) return;

    final quantity = formatQuantity(after);
    final body = after <= 0
        ? 'Run out. Nothing left in the store room.'
        : 'Down to $quantity ${item.unit} — order level is '
              '${formatQuantity(item.threshold)} ${item.unit}.';
    final shown = await ref
        .read(notificationServiceProvider)
        .show(
          title: '${item.name} is running low',
          body: body,
          id: item.id.hashCode & 0x7fffffff,
        );
    if (!shown) debugPrint('low stock alert not shown for ${item.name}');
  }

  /// Fixes an entry that was logged wrong. The shelf quantity is recalculated
  /// from scratch, and the log keeps its id, so reports show the corrected
  /// figures rather than a correction entry nobody can read.
  Future<void> correctAction({
    required ConsumptionLog log,
    required InventoryAction action,
    required double amount,
    required String note,
    required DateTime loggedAt,
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero.');
    final userId = _requireUser();
    final current = log.itemType == ItemKind.chemical
        ? state.chemicals.firstWhere((item) => item.id == log.itemId).quantity
        : state.apparatus.firstWhere((item) => item.id == log.itemId).quantity;
    final corrected = await _repository.correctAction(
      userId: userId,
      log: log,
      action: action,
      amount: amount,
      note: note,
      loggedAt: loggedAt,
      currentQuantity: current,
    );
    final fixed = ConsumptionLog(
      id: log.id,
      itemId: log.itemId,
      itemType: log.itemType,
      action: action,
      amount: amount,
      note: note.trim(),
      loggedAt: localDayAtNoon(loggedAt),
      createdAt: log.createdAt,
      operationId: log.operationId,
    );
    final cached = await _repository.loadCached(userId);
    state = state.copyWith(
      chemicals: log.itemType == ItemKind.chemical
          ? state.chemicals
                .map(
                  (item) => item.id == log.itemId
                      ? item.copyWith(quantity: corrected)
                      : item,
                )
                .toList()
          : state.chemicals,
      apparatus: log.itemType == ItemKind.apparatus
          ? state.apparatus
                .map(
                  (item) => item.id == log.itemId
                      ? item.copyWith(quantity: corrected)
                      : item,
                )
                .toList()
          : state.apparatus,
      logs: state.logs
          .map((value) => value.id == log.id ? fixed : value)
          .toList(),
      pendingCount: cached.pendingCount,
      stuckCount: cached.stuckCount,
      fromCache: cached.unsyncedCount > 0,
    );
  }

  /// Removes a log and puts the quantity back, rather than recording a second
  /// entry. That keeps reports honest: an undone action leaves no trace.
  Future<void> undoAction(ConsumptionLog log) async {
    final userId = _requireUser();
    final current = log.itemType == ItemKind.chemical
        ? state.chemicals
              .where((item) => item.id == log.itemId)
              .firstOrNull
              ?.quantity
        : state.apparatus
              .where((item) => item.id == log.itemId)
              .firstOrNull
              ?.quantity;
    if (current == null) {
      throw StateError('That item is no longer on the shelf.');
    }
    final restored = await _repository.revertAction(
      userId: userId,
      log: log,
      currentQuantity: current,
    );
    state = state.copyWith(
      chemicals: log.itemType == ItemKind.chemical
          ? state.chemicals
                .map(
                  (item) => item.id == log.itemId
                      ? item.copyWith(quantity: restored)
                      : item,
                )
                .toList()
          : state.chemicals,
      apparatus: log.itemType == ItemKind.apparatus
          ? state.apparatus
                .map(
                  (item) => item.id == log.itemId
                      ? item.copyWith(quantity: restored)
                      : item,
                )
                .toList()
          : state.apparatus,
      logs: state.logs.where((value) => value.id != log.id).toList(),
    );
  }

  Future<void> deleteItem(ItemKind type, String id) async {
    final userId = _requireUser();
    await _repository.deleteItem(userId: userId, type: type, id: id);
    state = state.copyWith(
      chemicals: type == ItemKind.chemical
          ? state.chemicals.where((item) => item.id != id).toList()
          : state.chemicals,
      apparatus: type == ItemKind.apparatus
          ? state.apparatus.where((item) => item.id != id).toList()
          : state.apparatus,
      logs: state.logs.where((log) => log.itemId != id).toList(),
    );
  }

  void clearMemory() {
    _activeUserId = null;
    state = const InventoryState();
  }

  String _requireUser() {
    final userId = _activeUserId;
    if (userId == null) throw StateError('Please sign in first.');
    return userId;
  }
}
