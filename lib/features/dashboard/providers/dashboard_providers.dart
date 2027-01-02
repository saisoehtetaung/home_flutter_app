import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/month_navigation.dart';
import '../../../data/local/app_database.dart';
import '../../../data/local/database_provider.dart';
import '../../../domain/finance_calculator.dart';
import '../../session/providers/session_providers.dart';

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
  void shiftMonth(int delta) => state = shiftMonthKey(state, delta);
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

/// Watches saved balances for the active household and dashboard view month.
final activeMonthlyBalancesProvider =
    StreamProvider<List<MonthlyAccountBalance>>((ref) async* {
      final householdId = await ref.watch(activeHouseholdIdProvider.future);
      final month = ref.watch(dashboardViewMonthProvider);
      yield* ref
          .watch(appDatabaseProvider)
          .watchMonthlyBalances(householdId: householdId, month: month);
    });

/// Watches live household account totals for the dashboard month.
final activeMonthAccountTotalsProvider =
    StreamProvider<List<HouseholdMonthAccountTotal>>((ref) async* {
      final householdId = await ref.watch(activeHouseholdIdProvider.future);
      final month = ref.watch(dashboardViewMonthProvider);
      yield* ref
          .watch(appDatabaseProvider)
          .watchMonthAccountTotals(householdId: householdId, month: month);
    });

/// Watches live household category totals for the dashboard month.
final activeMonthCategoryTotalsProvider =
    StreamProvider<List<HouseholdMonthCategoryTotal>>((ref) async* {
      final householdId = await ref.watch(activeHouseholdIdProvider.future);
      final month = ref.watch(dashboardViewMonthProvider);
      yield* ref
          .watch(appDatabaseProvider)
          .watchMonthCategoryTotals(householdId: householdId, month: month);
    });

/// Watches live per-member totals for the owner dashboard month.
final activeMonthMemberTotalsProvider =
    StreamProvider<List<HouseholdMonthMemberTotal>>((ref) async* {
      final householdId = await ref.watch(activeHouseholdIdProvider.future);
      final month = ref.watch(dashboardViewMonthProvider);
      yield* ref
          .watch(appDatabaseProvider)
          .watchMonthMemberTotals(householdId: householdId, month: month);
    });
