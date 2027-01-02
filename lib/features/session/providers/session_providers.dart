import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/local/app_database.dart';
import '../../../data/local/database_provider.dart';
import '../../../data/local/local_session_store.dart';
import '../../../data/remote/supabase_client.dart';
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
/// When local household data already exists, this can run in the background.
/// After reinstall the local database is empty, so household resolution waits
/// for this pull before creating a starter household.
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

/// Selected household id for the signed-in user.
final selectedHouseholdIdProvider =
    NotifierProvider<SelectedHouseholdIdNotifier, String?>(
      SelectedHouseholdIdNotifier.new,
    );

/// Notifier for the household currently opened in the app.
class SelectedHouseholdIdNotifier extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(currentUserIdProvider);
    return null;
  }

  /// Selects [householdId] for the current session.
  void select(String householdId) => state = householdId;
}

/// Households the signed-in user owns or belongs to.
final userHouseholdsProvider = FutureProvider<List<Household>>((ref) async {
  final userId = ref.watch(requiredUserIdProvider);
  ref.watch(activeHouseholdIdProvider);
  return ref.watch(appDatabaseProvider).getHouseholdsForUser(userId);
});

/// Provides the active household id for the authenticated (or local-dev) user.
///
/// Existing local households still resolve immediately so offline launches are
/// not blocked. An empty local database waits for the remote pull first, then
/// creates a starter household only when the account truly has none.
final activeHouseholdIdProvider = FutureProvider<String>((ref) async {
  final userId = ref.watch(requiredUserIdProvider);
  final database = ref.watch(appDatabaseProvider);
  final remote = ref.watch(appSupabaseClientProvider);
  final remoteSync = ref.read(remoteSyncServiceProvider);
  final repository = ref.read(financeRepositoryProvider);

  // Rebuild after bootstrap so a restored original household can replace a
  // reinstall duplicate that was created on an earlier broken launch.
  ref.watch(remoteSyncBootstrapProvider);
  final selectedHouseholdId = ref.watch(selectedHouseholdIdProvider);

  final localHouseholds = await database.getHouseholdsForUser(userId);
  final hadLocalHousehold = localHouseholds.isNotEmpty;

  if (!hadLocalHousehold && remote.isConfigured) {
    await ref.read(remoteSyncBootstrapProvider.future);
    final restoredHouseholds = await database.getHouseholdsForUser(userId);
    if (restoredHouseholds.isEmpty && !remoteSync.lastRemotePullSucceeded) {
      throw StateError(
        'Could not restore your household data. Check the connection and try again.',
      );
    }
  }

  final preferredHouseholdId =
      selectedHouseholdId ??
      await LocalSessionStore.readActiveHouseholdId(userId);
  final householdId = await repository.ensureLocalHousehold(
    userId: userId,
    ownerEmail: remote.currentUserEmail,
    preferredHouseholdId: preferredHouseholdId,
  );
  await LocalSessionStore.saveActiveHouseholdId(
    userId: userId,
    householdId: householdId,
  );

  // First bootstrap may have finished before the starter household existed.
  final bootstrapState = ref.read(remoteSyncBootstrapProvider);
  if (remote.isAvailable &&
      !bootstrapState.isLoading &&
      !remoteSync.isListening) {
    await remoteSync.ensureBootstrap(userId);
  }
  if (remote.isAvailable &&
      remoteSync.listeningHouseholdId != null &&
      remoteSync.listeningHouseholdId != householdId) {
    await remoteSync.switchHousehold(userId: userId, householdId: householdId);
  }

  return householdId;
});

/// Switches the active household and reloads household-scoped data.
Future<void> switchActiveHousehold(WidgetRef ref, String householdId) async {
  final userId = ref.read(requiredUserIdProvider);
  ref.read(selectedHouseholdIdProvider.notifier).select(householdId);
  await LocalSessionStore.saveActiveHouseholdId(
    userId: userId,
    householdId: householdId,
  );
  await ref
      .read(remoteSyncServiceProvider)
      .switchHousehold(userId: userId, householdId: householdId);
}

/// Returns the signed-in user's role in the active household.
final activeHouseholdRoleProvider = FutureProvider<String>((ref) async {
  final userId = ref.watch(requiredUserIdProvider);
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final database = ref.watch(appDatabaseProvider);
  final isOwner = await database.isHouseholdOwner(
    householdId: householdId,
    userId: userId,
  );
  return isOwner ? 'owner' : 'member';
});

/// Returns true when the signed-in user owns the active household.
final isHouseholdOwnerProvider = FutureProvider<bool>((ref) async {
  return await ref.watch(activeHouseholdRoleProvider.future) == 'owner';
});

/// Watches members for the active household.
final activeHouseholdMembersProvider = StreamProvider<List<HouseholdMember>>((
  ref,
) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  yield* ref.watch(appDatabaseProvider).watchHouseholdMembers(householdId);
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
