import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../repositories/finance_repository.dart';
import '../local/app_database.dart';
import '../local/database_provider.dart';
import '../local/local_session_store.dart';
import '../remote/supabase_client.dart';
import 'remote_row_mapper.dart';
import 'sync_service.dart';

/// Pulls remote Supabase data and keeps the local database updated in realtime.
class RemoteSyncService {
  /// Creates a remote sync service.
  RemoteSyncService(
    this._database,
    this._remote,
    this._syncService, [
    this._connectivity,
  ]);

  final AppDatabase _database;
  final AppSupabaseClient _remote;
  final SyncService _syncService;
  final Connectivity? _connectivity;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  String? _activeHouseholdId;
  String? _bootstrappedUserId;
  bool _lastRemotePullSucceeded = false;

  /// Returns true when realtime listeners are active.
  bool get isListening => _subscriptions.isNotEmpty;

  /// Household currently used for realtime listeners, if any.
  String? get listeningHouseholdId => _activeHouseholdId;

  /// True when the latest bootstrap pull from Supabase completed.
  ///
  /// A successful pull with no membership means the account is new. A failed
  /// pull must not be treated as "no household", or reinstall creates a blank
  /// workspace while the original data is still in the cloud.
  bool get lastRemotePullSucceeded => _lastRemotePullSucceeded;

  /// Ensures remote data is loaded and realtime listeners are running.
  ///
  /// When the device is offline (or Supabase is unreachable), this returns
  /// quickly so local Drift data can render without waiting on the network.
  Future<void> ensureBootstrap(String userId) async {
    if (!_remote.isConfigured) {
      return;
    }
    if (_bootstrappedUserId == userId && _activeHouseholdId != null) {
      return;
    }

    await reset();
    _bootstrappedUserId = userId;
    _startConnectivityListener();

    if (!_remote.isAvailable || !await _hasNetwork()) {
      // Stay on local data; connectivity listener will sync later.
      return;
    }

    var remoteReachable = true;
    try {
      await pullRemoteData(userId).timeout(const Duration(seconds: 20));
      _lastRemotePullSucceeded = true;
    } on Object catch (error, stackTrace) {
      remoteReachable = false;
      _lastRemotePullSucceeded = false;
      assert(() {
        debugPrint(
          'Remote bootstrap pull failed; continuing offline: '
          '${error.runtimeType}\n$stackTrace',
        );
        return true;
      }());
    }

    if (remoteReachable) {
      try {
        final remoteMembers = await _remote
            .fetchRows(
              tableName: 'household_members',
              filters: {'user_id': userId},
            )
            .timeout(const Duration(seconds: 12));
        if (remoteMembers.isEmpty) {
          final localHouseholds = await _database.getHouseholds();
          final repository = FinanceRepository(_database, _syncService);
          for (final household in localHouseholds) {
            await repository.requeueHouseholdForSync(
              household.id,
              processImmediately: false,
            );
          }
          await _syncService.processPendingQueue(foundationOnly: true);
        }
      } on Object catch (error, stackTrace) {
        remoteReachable = false;
        assert(() {
          debugPrint(
            'Remote membership check failed; continuing offline: '
            '${error.runtimeType}\n$stackTrace',
          );
          return true;
        }());
      }
    }

    final householdId = await _resolveActiveHouseholdId(userId);
    if (householdId != null && remoteReachable) {
      try {
        await startRealtime(householdId);
      } on Object catch (error, stackTrace) {
        assert(() {
          debugPrint(
            'Realtime start failed; local UI continues: '
            '${error.runtimeType}\n$stackTrace',
          );
          return true;
        }());
      }
    }

    if (remoteReachable) {
      unawaited(_syncService.processPendingQueue());
    }
  }

  Future<bool> _hasNetwork() async {
    final connectivity = _connectivity ?? Connectivity();
    final results = await connectivity.checkConnectivity();
    return results.isNotEmpty && !results.contains(ConnectivityResult.none);
  }

  /// Pulls all household-scoped rows visible to the signed-in user.
  Future<void> pullRemoteData(String userId) async {
    if (!_remote.isAvailable) {
      return;
    }

    final memberRows = await _remote.fetchRows(
      tableName: 'household_members',
      filters: {'user_id': userId},
    );
    final householdIds = memberRows
        .where((row) => row['deleted_at'] == null)
        .map((row) => row['household_id'] as String)
        .toSet();
    final ownedHouseholds = await _remote.fetchRows(
      tableName: 'households',
      filters: {'owner_id': userId},
    );
    for (final row in ownedHouseholds) {
      if (row['deleted_at'] == null) {
        householdIds.add(row['id'] as String);
      }
    }
    final householdIdList = householdIds.toList();

    if (householdIdList.isEmpty) {
      return;
    }

    final households = await _remote.fetchRowsIn(
      tableName: 'households',
      column: 'id',
      values: householdIdList,
    );
    for (final row in households) {
      await RemoteRowMapper.applyHousehold(_database, row);
    }

    final members = await _remote.fetchRowsIn(
      tableName: 'household_members',
      column: 'household_id',
      values: householdIdList,
    );
    for (final row in members) {
      await RemoteRowMapper.applyHouseholdMember(_database, row);
    }

    for (final householdId in householdIdList) {
      final isOwner = await _database.isHouseholdOwner(
        householdId: householdId,
        userId: userId,
      );
      await _pullHouseholdTables(
        householdId: householdId,
        userId: userId,
        isOwner: isOwner,
      );
    }
  }

  /// Starts realtime listeners for one household.
  Future<void> startRealtime(String householdId) async {
    if (!_remote.isAvailable || !await _hasNetwork()) {
      return;
    }

    await stopRealtime();
    _activeHouseholdId = householdId;

    _subscriptions.add(
      _remote
          .streamById(tableName: 'households', id: householdId)
          .listen(_applyHouseholdRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'household_members',
            householdId: householdId,
          )
          .listen(_applyHouseholdMemberRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(tableName: 'accounts', householdId: householdId)
          .listen(_applyAccountRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'categories',
            householdId: householdId,
          )
          .listen(_applyCategoryRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'transactions',
            householdId: householdId,
          )
          .listen(_applyTransactionRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'monthly_closures',
            householdId: householdId,
          )
          .listen(_applyMonthlyClosureRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'monthly_account_balances',
            householdId: householdId,
          )
          .listen(_applyMonthlyBalanceRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'household_month_account_totals',
            householdId: householdId,
          )
          .listen(_applyMonthAccountTotalRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'household_month_category_totals',
            householdId: householdId,
          )
          .listen(_applyMonthCategoryTotalRows),
    );
    _subscriptions.add(
      _remote
          .streamHouseholdTable(
            tableName: 'household_month_member_totals',
            householdId: householdId,
          )
          .listen(_applyMonthMemberTotalRows),
    );
  }

  /// Stops active realtime listeners.
  Future<void> reset() async {
    await stopRealtime();
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    _bootstrappedUserId = null;
    _activeHouseholdId = null;
    _lastRemotePullSucceeded = false;
  }

  Future<void> stopRealtime() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _activeHouseholdId = null;
  }

  Future<void> _pullHouseholdTables({
    required String householdId,
    required String userId,
    required bool isOwner,
  }) async {
    final accounts = await _remote.fetchRows(
      tableName: 'accounts',
      filters: {'household_id': householdId},
    );
    for (final row in accounts) {
      await RemoteRowMapper.applyAccount(_database, row);
    }

    final categories = await _remote.fetchRows(
      tableName: 'categories',
      filters: {'household_id': householdId},
    );
    for (final row in categories) {
      await RemoteRowMapper.applyCategory(_database, row);
    }

    final transactions = await _remote.fetchRows(
      tableName: 'transactions',
      filters: {
        'household_id': householdId,
        if (!isOwner) 'created_by': userId,
      },
    );
    if (!isOwner) {
      await _database.deleteTransactionsNotCreatedBy(
        householdId: householdId,
        userId: userId,
      );
    }
    for (final row in transactions) {
      await RemoteRowMapper.applyTransaction(_database, row);
    }

    final accountTotals = await _remote.fetchRows(
      tableName: 'household_month_account_totals',
      filters: {'household_id': householdId},
    );
    for (final row in accountTotals) {
      await RemoteRowMapper.applyMonthAccountTotal(_database, row);
    }

    final categoryTotals = await _remote.fetchRows(
      tableName: 'household_month_category_totals',
      filters: {'household_id': householdId},
    );
    for (final row in categoryTotals) {
      await RemoteRowMapper.applyMonthCategoryTotal(_database, row);
    }

    if (isOwner) {
      final memberTotals = await _remote.fetchRows(
        tableName: 'household_month_member_totals',
        filters: {'household_id': householdId},
      );
      for (final row in memberTotals) {
        await RemoteRowMapper.applyMonthMemberTotal(_database, row);
      }
      final months = {
        for (final row in transactions) row['month'] as String,
        for (final row in accountTotals) row['month'] as String,
      };
      final repository = FinanceRepository(_database, _syncService);
      for (final month in months) {
        await repository.recomputeMonthAggregatesFromLocalTransactions(
          householdId: householdId,
          month: month,
        );
      }
    }

    final closures = await _remote.fetchRows(
      tableName: 'monthly_closures',
      filters: {'household_id': householdId},
    );
    for (final row in closures) {
      await RemoteRowMapper.applyMonthlyClosure(_database, row);
    }

    final balances = await _remote.fetchRows(
      tableName: 'monthly_account_balances',
      filters: {'household_id': householdId},
    );
    for (final row in balances) {
      await RemoteRowMapper.applyMonthlyBalance(_database, row);
    }
  }

  /// Restarts realtime listeners for [householdId] after the user switches.
  Future<void> switchHousehold({
    required String userId,
    required String householdId,
  }) async {
    _bootstrappedUserId = userId;
    if (_activeHouseholdId == householdId && isListening) {
      return;
    }
    if (!_remote.isAvailable || !await _hasNetwork()) {
      _activeHouseholdId = householdId;
      return;
    }
    try {
      final isOwner = await _database.isHouseholdOwner(
        householdId: householdId,
        userId: userId,
      );
      await _pullHouseholdTables(
        householdId: householdId,
        userId: userId,
        isOwner: isOwner,
      );
      await startRealtime(householdId);
    } on Object catch (error, stackTrace) {
      assert(() {
        debugPrint(
          'Household switch sync failed; local UI continues: '
          '${error.runtimeType}\n$stackTrace',
        );
        return true;
      }());
      _activeHouseholdId = householdId;
    }
  }

  Future<String?> _resolveActiveHouseholdId(String userId) async {
    final households = await _database.getHouseholdsForUser(userId);
    final preferred = await LocalSessionStore.readActiveHouseholdId(userId);
    if (preferred != null && households.any((row) => row.id == preferred)) {
      return preferred;
    }
    final owned = households.where((row) => row.ownerId == userId);
    if (owned.isNotEmpty) {
      return owned.first.id;
    }
    return households.firstOrNull?.id;
  }

  void _startConnectivityListener() {
    final connectivity = _connectivity ?? Connectivity();
    _connectivitySubscription ??= connectivity.onConnectivityChanged.listen((
      results,
    ) async {
      if (results.contains(ConnectivityResult.none) || !_remote.isAvailable) {
        return;
      }
      try {
        final userId = _bootstrappedUserId;
        if (userId != null && !isListening) {
          // Re-run bootstrap when connectivity returns after an offline start.
          _bootstrappedUserId = null;
          await ensureBootstrap(userId);
          return;
        }
        await _syncService.processPendingQueue();
      } on Object catch (error, stackTrace) {
        assert(() {
          debugPrint('Sync retry failed: ${error.runtimeType}\n$stackTrace');
          return true;
        }());
      }
    });
  }

  Future<void> _applyHouseholdRows(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      await RemoteRowMapper.applyHousehold(_database, row);
    }
  }

  Future<void> _applyHouseholdMemberRows(
    List<Map<String, dynamic>> rows,
  ) async {
    for (final row in rows) {
      await RemoteRowMapper.applyHouseholdMember(_database, row);
    }
  }

  Future<void> _applyAccountRows(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      await RemoteRowMapper.applyAccount(_database, row);
    }
  }

  Future<void> _applyCategoryRows(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      await RemoteRowMapper.applyCategory(_database, row);
    }
  }

  Future<void> _applyTransactionRows(List<Map<String, dynamic>> rows) async {
    final userId = _bootstrappedUserId;
    final householdId = _activeHouseholdId;
    var isOwner = true;
    if (userId != null && householdId != null) {
      isOwner = await _database.isHouseholdOwner(
        householdId: householdId,
        userId: userId,
      );
    }
    for (final row in rows) {
      if (!isOwner && row['created_by'] != userId) {
        continue;
      }
      await RemoteRowMapper.applyTransaction(_database, row);
    }
  }

  Future<void> _applyMonthlyClosureRows(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      await RemoteRowMapper.applyMonthlyClosure(_database, row);
    }
  }

  Future<void> _applyMonthlyBalanceRows(List<Map<String, dynamic>> rows) async {
    for (final row in rows) {
      await RemoteRowMapper.applyMonthlyBalance(_database, row);
    }
  }

  Future<void> _applyMonthAccountTotalRows(
    List<Map<String, dynamic>> rows,
  ) async {
    for (final row in rows) {
      await RemoteRowMapper.applyMonthAccountTotal(_database, row);
    }
  }

  Future<void> _applyMonthCategoryTotalRows(
    List<Map<String, dynamic>> rows,
  ) async {
    for (final row in rows) {
      await RemoteRowMapper.applyMonthCategoryTotal(_database, row);
    }
  }

  Future<void> _applyMonthMemberTotalRows(
    List<Map<String, dynamic>> rows,
  ) async {
    for (final row in rows) {
      await RemoteRowMapper.applyMonthMemberTotal(_database, row);
    }
  }
}

/// Provides the remote sync service.
final remoteSyncServiceProvider = Provider<RemoteSyncService>((ref) {
  return RemoteSyncService(
    ref.watch(appDatabaseProvider),
    ref.watch(appSupabaseClientProvider),
    ref.watch(syncServiceProvider),
  );
});

/// Notifies [GoRouter] when auth / offline-unlock state changes.
class AuthRefreshNotifier extends ChangeNotifier {
  StreamSubscription<AuthState>? _subscription;

  /// Starts listening after [initializeSupabaseIfConfigured] completes.
  void attachIfReady() {
    if (!isSupabaseInitialized || _subscription != null) {
      return;
    }
    _subscription = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      notifyListeners();
    });
  }

  /// Forces a router refresh (e.g. after offline unlock or local sign-out).
  void refresh() => notifyListeners();

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}

/// Global auth refresh notifier used by the router.
final authRefreshNotifier = AuthRefreshNotifier();
