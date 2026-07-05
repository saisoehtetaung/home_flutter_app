import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/finance_repository.dart';
import '../data/local/app_database.dart';
import '../data/local/database_provider.dart';
import '../data/sync/remote_sync_service.dart';
import '../domain/finance_calculator.dart';
import 'auth_providers.dart';

/// Provides the current calendar month.
final currentMonthProvider = Provider<String>((ref) {
  return monthKeyFromDate(DateTime.now());
});

/// Selected month for browsing transactions in the transactions screen.
final transactionsViewMonthProvider = NotifierProvider<TransactionsViewMonthNotifier, String>(
  TransactionsViewMonthNotifier.new,
);

/// Notifier for the transactions list month selector.
class TransactionsViewMonthNotifier extends Notifier<String> {
  @override
  String build() => monthKeyFromDate(DateTime.now());

  /// Moves the view month forward or backward.
  void shiftMonth(int delta) {
    final parts = state.split('-');
    var year = int.parse(parts[0]);
    var month = int.parse(parts[1]) + delta;
    while (month > 12) {
      month -= 12;
      year += 1;
    }
    while (month < 1) {
      month += 12;
      year -= 1;
    }
    state = '$year-${month.toString().padLeft(2, '0')}';
  }
}

/// Transaction type filter for the transactions list.
enum TransactionListFilter { all, income, expense, transfer }

/// Selected filter for the transactions list.
final transactionListFilterProvider =
    NotifierProvider<TransactionListFilterNotifier, TransactionListFilter>(
      TransactionListFilterNotifier.new,
    );

/// Notifier for transaction list type filtering.
class TransactionListFilterNotifier extends Notifier<TransactionListFilter> {
  @override
  TransactionListFilter build() => TransactionListFilter.all;

  /// Updates the active list filter.
  void setFilter(TransactionListFilter filter) => state = filter;
}

/// Loads remote data and starts realtime listeners for the signed-in user.
final remoteSyncBootstrapProvider = FutureProvider<void>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  final remoteSync = ref.watch(remoteSyncServiceProvider);
  if (userId == null) {
    await remoteSync.reset();
    return;
  }
  await remoteSync.ensureBootstrap(userId);
});

/// Provides the active household id for this device.
final activeHouseholdIdProvider = FutureProvider<String>((ref) async {
  final userId = ref.watch(requiredUserIdProvider);
  await ref.watch(remoteSyncBootstrapProvider.future);
  final householdId = await ref
      .read(financeRepositoryProvider)
      .ensureLocalHousehold(userId: userId);
  final remoteSync = ref.read(remoteSyncServiceProvider);
  if (!remoteSync.isListening) {
    await remoteSync.startRealtime(householdId);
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

/// Watches transactions for the active household and current month.
final activeTransactionsProvider = StreamProvider<List<FinanceTransaction>>((
  ref,
) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final month = ref.watch(currentMonthProvider);
  yield* ref
      .watch(appDatabaseProvider)
      .watchTransactions(householdId: householdId, month: month);
});

/// Watches transactions for the selected view month on the transactions screen.
final viewMonthTransactionsProvider = StreamProvider<List<FinanceTransaction>>((
  ref,
) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final month = ref.watch(transactionsViewMonthProvider);
  yield* ref
      .watch(appDatabaseProvider)
      .watchTransactions(householdId: householdId, month: month);
});

/// Returns whether the selected transactions view month is closed.
final isViewMonthClosedProvider = FutureProvider<bool>((ref) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final month = ref.watch(transactionsViewMonthProvider);
  return ref.watch(appDatabaseProvider).isMonthClosed(
    householdId: householdId,
    month: month,
  );
});

/// Watches saved balances for the active household and month.
final activeMonthlyBalancesProvider =
    StreamProvider<List<MonthlyAccountBalance>>((ref) async* {
      final householdId = await ref.watch(activeHouseholdIdProvider.future);
      final month = ref.watch(currentMonthProvider);
      yield* ref
          .watch(appDatabaseProvider)
          .watchMonthlyBalances(householdId: householdId, month: month);
    });
