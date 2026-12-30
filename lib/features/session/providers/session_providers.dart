import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../data/local/database_provider.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../data/sync/remote_sync_service.dart';
import '../../../domain/finance_calculator.dart';
import '../../auth/providers/auth_providers.dart';

/// Provides the current calendar month.
final currentMonthProvider = Provider<String>((ref) {
  return monthKeyFromDate(DateTime.now());
});

/// Loads remote data and starts realtime listeners for the signed-in user.
///
/// Runs in the background; local household resolution does not wait on it.
final remoteSyncBootstrapProvider = FutureProvider<void>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  final remoteSync = ref.watch(remoteSyncServiceProvider);
  if (userId == null) {
    await remoteSync.reset();
    return;
  }
  try {
    await remoteSync.ensureBootstrap(userId);
  } on Object {
    // ensureBootstrap already guards network failures; keep UI unblocked.
  }
});

/// Provides the active household id for the authenticated (or local-dev) user.
///
/// Resolves from local Drift immediately so offline launches are not blocked
/// by remote bootstrap / realtime.
final activeHouseholdIdProvider = FutureProvider<String>((ref) async {
  final userId = ref.watch(requiredUserIdProvider);

  // Kick off remote sync without awaiting it for the first paint.
  ref.watch(remoteSyncBootstrapProvider);

  final householdId = await ref
      .read(financeRepositoryProvider)
      .ensureLocalHousehold(userId: userId);
  return householdId;
});

/// Watches accounts for the active household.
final activeAccountsProvider = StreamProvider<List<Account>>((ref) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  yield* ref.watch(appDatabaseProvider).watchAccounts(householdId);
});

/// Watches categories for the active household.
final activeCategoriesProvider = StreamProvider<List<Category>>((ref) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  yield* ref.watch(appDatabaseProvider).watchCategories(householdId);
});
