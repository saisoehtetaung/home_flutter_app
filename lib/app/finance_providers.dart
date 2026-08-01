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

/// Selected month for the dashboard summary view.
final dashboardViewMonthProvider =
    NotifierProvider<DashboardViewMonthNotifier, String>(
      DashboardViewMonthNotifier.new,
    );

/// Notifier for the dashboard month selector.
class DashboardViewMonthNotifier extends Notifier<String> {
  @override
  String build() => monthKeyFromDate(DateTime.now());

  /// Moves the dashboard month forward or backward.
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

/// Selected category ids for dashboard category totals (empty = all).
final dashboardCategoryFilterProvider =
    NotifierProvider<DashboardCategoryFilterNotifier, Set<String>>(
      DashboardCategoryFilterNotifier.new,
    );

/// Notifier for dashboard multi-select category filtering.
class DashboardCategoryFilterNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  /// Clears the filter so all categories are shown.
  void clear() => state = const {};

  /// Toggles [categoryId] in the multi-select filter.
  void toggle(String categoryId) {
    final next = Set<String>.from(state);
    if (!next.add(categoryId)) {
      next.remove(categoryId);
    }
    state = next;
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

/// Watches transactions for the active household and dashboard view month.
final activeTransactionsProvider = StreamProvider<List<FinanceTransaction>>((
  ref,
) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final month = ref.watch(dashboardViewMonthProvider);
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

/// Selected end month for the month close screen.
final monthCloseThroughMonthProvider =
    NotifierProvider<MonthCloseThroughMonthNotifier, String>(
      MonthCloseThroughMonthNotifier.new,
    );

/// Notifier for the month close through-month selector.
class MonthCloseThroughMonthNotifier extends Notifier<String> {
  @override
  String build() => monthKeyFromDate(DateTime.now());

  /// Moves the through month forward or backward.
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

/// Returns the most recently closed month for the active household.
final lastClosedMonthProvider = FutureProvider<String?>((ref) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  return ref.read(financeRepositoryProvider).getLastClosedMonth(householdId);
});

/// Returns the first open month that would be closed for the selected through month.
final monthCloseStartMonthProvider = FutureProvider<String>((ref) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final throughMonth = ref.watch(monthCloseThroughMonthProvider);
  return ref.read(financeRepositoryProvider).resolveMonthCloseStartMonth(
    householdId: householdId,
    throughMonth: throughMonth,
  );
});

/// Previews the catch-up close range and projected through-month balances.
final monthCloseRangePreviewProvider = FutureProvider<MonthCloseRangePreview>((
  ref,
) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final throughMonth = ref.watch(monthCloseThroughMonthProvider);
  final lastClosedMonth = await ref.watch(lastClosedMonthProvider.future);
  final startMonth = await ref.watch(monthCloseStartMonthProvider.future);
  final preview = await ref
      .read(financeRepositoryProvider)
      .previewOpenMonthsThrough(
        householdId: householdId,
        throughMonth: throughMonth,
      );

  if (preview == null) {
    return MonthCloseRangePreview(
      lastClosedMonth: lastClosedMonth,
      startMonth: startMonth,
      throughMonth: throughMonth,
      monthsToClose: const [],
      throughMonthBalances: const [],
    );
  }

  final throughResult = preview.closedMonths.last;
  return MonthCloseRangePreview(
    lastClosedMonth: lastClosedMonth,
    startMonth: preview.startMonth,
    throughMonth: preview.throughMonth,
    monthsToClose: listMonthsInclusive(preview.startMonth, preview.throughMonth),
    throughMonthBalances: throughResult.closedBalances,
  );
});

/// Watches saved balances for the active household and dashboard view month.
final activeMonthlyBalancesProvider =
    StreamProvider<List<MonthlyAccountBalance>>((ref) async* {
      final householdId = await ref.watch(activeHouseholdIdProvider.future);
      final month = ref.watch(dashboardViewMonthProvider);
      yield* ref
          .watch(appDatabaseProvider)
          .watchMonthlyBalances(householdId: householdId, month: month);
    });
