import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local/app_database.dart';
import '../local/database_provider.dart';
import '../remote/supabase_client.dart';

/// Upload order so household membership exists before dependent rows.
const _syncTablePriority = <String, int>{
  'households': 0,
  'household_members': 1,
  'accounts': 2,
  'categories': 2,
  'transactions': 3,
  'monthly_account_balances': 4,
  'monthly_closures': 4,
};

/// Pushes locally queued changes to Supabase when connectivity is available.
class SyncService {
  /// Creates a sync service.
  const SyncService(this._database, this._remote, [this._connectivity]);

  final AppDatabase _database;
  final AppSupabaseClient _remote;
  final Connectivity? _connectivity;

  /// Processes pending offline changes and returns the number of synced items.
  ///
  /// When [foundationOnly] is true, only households and household_members are
  /// uploaded. Dependent rows are skipped when foundation sync fails so the
  /// queue does not burn time on guaranteed RLS 403 responses.
  Future<int> processPendingQueue({bool foundationOnly = false}) async {
    if (!_remote.isAvailable) {
      return 0;
    }

    final connectivity = _connectivity ?? Connectivity();
    final results = await connectivity.checkConnectivity();
    if (results.contains(ConnectivityResult.none)) {
      return 0;
    }

    final pendingItems = await _database.getPendingSyncItems();
    pendingItems.sort((a, b) {
      final priorityA = _syncTablePriority[a.remoteTableName] ?? 99;
      final priorityB = _syncTablePriority[b.remoteTableName] ?? 99;
      final byTable = priorityA.compareTo(priorityB);
      if (byTable != 0) {
        return byTable;
      }
      return a.createdAt.compareTo(b.createdAt);
    });

    var syncedCount = 0;
    var foundationFailed = false;
    for (final item in pendingItems) {
      final priority = _syncTablePriority[item.remoteTableName] ?? 99;
      if (foundationOnly && priority > 1) {
        continue;
      }
      if (foundationFailed && priority > 1) {
        continue;
      }

      try {
        await _remote.pushQueuePayload(
          tableName: item.remoteTableName,
          payloadJson: item.payloadJson,
        );
        await _database.markSyncItemCompleted(item.id, DateTime.now().toUtc());
        syncedCount++;
      } on Object catch (error, stackTrace) {
        // Log table name only — never payload JSON or full exception text.
        assert(() {
          debugPrint(
            'Sync failed for ${item.remoteTableName} '
            '(priority=$priority): ${error.runtimeType}\n$stackTrace',
          );
          return true;
        }());
        if (priority <= 1) {
          foundationFailed = true;
        }
      }
    }
    return syncedCount;
  }
}

/// Provides the offline sync service.
final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    ref.watch(appDatabaseProvider),
    ref.watch(appSupabaseClientProvider),
  );
});
