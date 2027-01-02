import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/month_navigation.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/database_provider.dart';
import '../../../domain/finance_calculator.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';

/// Selected month for browsing transactions in the transactions screen.
final transactionsViewMonthProvider =
    NotifierProvider<TransactionsViewMonthNotifier, String>(
      TransactionsViewMonthNotifier.new,
    );

/// Notifier for the transactions list month selector.
class TransactionsViewMonthNotifier extends Notifier<String> {
  @override
  String build() => monthKeyFromDate(DateTime.now());

  /// Moves the view month forward or backward.
  void shiftMonth(int delta) => state = shiftMonthKey(state, delta);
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

/// Watches transactions for the selected view month on the transactions screen.
final viewMonthTransactionsProvider = StreamProvider<List<FinanceTransaction>>((
  ref,
) async* {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final month = ref.watch(transactionsViewMonthProvider);
  final isOwner = await ref.watch(isHouseholdOwnerProvider.future);
  final userId = ref.watch(requiredUserIdProvider);
  yield* ref
      .watch(appDatabaseProvider)
      .watchTransactions(
        householdId: householdId,
        month: month,
        createdBy: isOwner ? null : userId,
      );
});

/// Returns whether the selected transactions view month is closed.
final isViewMonthClosedProvider = FutureProvider<bool>((ref) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final month = ref.watch(transactionsViewMonthProvider);
  return ref
      .watch(appDatabaseProvider)
      .isMonthClosed(householdId: householdId, month: month);
});
