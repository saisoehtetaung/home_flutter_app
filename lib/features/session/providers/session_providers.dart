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
/// Errors are swallowed so screens can render local Drift data offline.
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
final activeHouseholdIdProvider = FutureProvider<String>((ref) async {
  final userId = ref.watch(requiredUserIdProvider);
  // Prefer local household ASAP; do not await a stuck remote bootstrap.
  try {
    await ref.watch(remoteSyncBootstrapProvider.future).timeout(
      const Duration(seconds: 35),
    );
  } on Object {
    // Continue with whatever is already in local storage.
  }
  final householdId = await ref
      .read(financeRepositoryProvider)
      .ensureLocalHousehold(userId: userId);
  final remoteSync = ref.read(remoteSyncServiceProvider);
  if (!remoteSync.isListening) {
    try {
      await remoteSync.startRealtime(householdId);
    } on Object {
      // Realtime is best-effort when the proxy / network is unavailable.
    }
  }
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
