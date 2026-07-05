import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local/app_database.dart';
import '../local/database_provider.dart';
import '../remote/supabase_client.dart';

/// Pushes locally queued changes to Supabase when connectivity is available.
class SyncService {
  /// Creates a sync service.
  const SyncService(this._database, this._remote, [this._connectivity]);

  final AppDatabase _database;
  final AppSupabaseClient _remote;
  final Connectivity? _connectivity;

  /// Processes pending offline changes and returns the number of synced items.
  Future<int> processPendingQueue() async {
    if (!_remote.isConfigured) {
      return 0;
    }

    final connectivity = _connectivity ?? Connectivity();
    final results = await connectivity.checkConnectivity();
    if (results.contains(ConnectivityResult.none)) {
      return 0;
    }

    final pendingItems = await _database.getPendingSyncItems();
    var syncedCount = 0;
    for (final item in pendingItems) {
      try {
        await _remote.pushQueuePayload(
          tableName: item.remoteTableName,
          payloadJson: item.payloadJson,
        );
        await _database.markSyncItemCompleted(item.id, DateTime.now().toUtc());
        syncedCount++;
      } on Object catch (error, stackTrace) {
        debugPrint(
          'Sync failed for ${item.remoteTableName}/${item.recordId}: $error\n$stackTrace',
        );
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
