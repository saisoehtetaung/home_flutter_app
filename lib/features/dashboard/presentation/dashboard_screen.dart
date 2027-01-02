import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/local/app_database.dart';
import '../../../domain/finance_calculator.dart';
import '../../../domain/money_formatter.dart';
import '../providers/dashboard_providers.dart';
import '../../session/providers/session_providers.dart';

/// Dashboard showing realtime monthly totals.
class DashboardScreen extends ConsumerWidget {
  /// Creates the dashboard screen.
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(dashboardViewMonthProvider);
    final categoryFilterIds = ref.watch(dashboardCategoryFilterProvider);
    final accountsValue = ref.watch(activeAccountsProvider);
    final categoriesValue = ref.watch(activeCategoriesProvider);
    final transactionsValue = ref.watch(activeTransactionsProvider);
    final balancesValue = ref.watch(activeMonthlyBalancesProvider);
    final accountTotalsValue = ref.watch(activeMonthAccountTotalsProvider);
    final categoryTotalsValue = ref.watch(activeMonthCategoryTotalsProvider);
    final memberTotalsValue = ref.watch(activeMonthMemberTotalsProvider);
    final membersValue = ref.watch(activeHouseholdMembersProvider);
    final isOwner = ref
        .watch(isHouseholdOwnerProvider)
        .maybeWhen(data: (value) => value, orElse: () => false);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          return;
        }
        SystemNavigator.pop();
      },
      child: FinanceAppScaffold(
        title: 'Dashboard',
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: accountsValue.when(
            data: (accounts) => categoriesValue.when(
              data: (categories) => transactionsValue.when(
                data: (transactions) {
                  final openingBalances = balancesValue.maybeWhen(
                    data: (balances) => {
                      for (final balance in balances)
                        balance.accountId: balance.openingBalanceMinor,
                    },
                    orElse: () => <String, int>{},
                  );
                  final accountTotals = accountTotalsValue.maybeWhen(
                    data: (rows) => rows,
                    orElse: () => const <HouseholdMonthAccountTotal>[],
                  );
                  final summaries = accountTotals.isNotEmpty || !isOwner
                      ? [
                          for (final account in accounts)
                            _summaryFromAggregate(
                              account: account,
                              month: month,
                              openingBalanceMinor:
                                  openingBalances[account.id] ?? 0,
                              totals: accountTotals
                                  .where((row) => row.accountId == account.id)
                                  .firstOrNull,
                            ),
                        ]
                      : calculateMonthlySummaries(
                          month: month,
                          accounts: [
                            for (final account in accounts)
                              FinanceAccountRef(
                                id: account.id,
                                name: account.name,
                                type: FinanceAccountType.values.byName(
                                  account.type,
                                ),
                              ),
                          ],
                          transactions: [
                            for (final transaction in transactions)
                              FinanceTransactionEntry(
                                id: transaction.id,
                                type: FinanceTransactionType.values.byName(
                                  transaction.type,
                                ),
                                month: transaction.month,
                                amountMinor: transaction.amountMinor,
                                accountId: transaction.accountId,
                                fromAccountId: transaction.fromAccountId,
                                toAccountId: transaction.toAccountId,
                                categoryId: transaction.categoryId,
                              ),
                          ],
                          openingBalances: openingBalances,
                        );
                  final totalIncome = summaries.fold<int>(
                    0,
                    (sum, item) => sum + item.totalIncomeMinor,
                  );
                  final totalExpense = summaries.fold<int>(
                    0,
                    (sum, item) => sum + item.totalExpenseMinor,
                  );
                  final totalClosing = summaries.fold<int>(
                    0,
                    (sum, item) => sum + item.closingBalanceMinor,
                  );

                  final aggregateCategoryTotals = categoryTotalsValue.maybeWhen(
                    data: (rows) => rows,
                    orElse: () => const <HouseholdMonthCategoryTotal>[],
                  );
                  final categoryTotals =
                      aggregateCategoryTotals.isNotEmpty || !isOwner
                      ? _buildCategoryTotalsFromAggregates(
                          totals: aggregateCategoryTotals,
                          categories: categories,
                        )
                      : _buildCategoryTotals(
                          transactions: transactions,
                          categories: categories,
                        );
                  final memberTotals = memberTotalsValue.maybeWhen(
                    data: (rows) => rows,
                    orElse: () => const <HouseholdMonthMemberTotal>[],
                  );
                  final members = membersValue.maybeWhen(
                    data: (rows) => rows,
                    orElse: () => const <HouseholdMember>[],
                  );
                  final visibleCategories = categories.where((category) {
                    final total = categoryTotals[category.id];
                    if (total == null || total.amountMinor <= 0) {
                      return false;
                    }
                    if (categoryFilterIds.isEmpty) {
                      return true;
                    }
                    return categoryFilterIds.contains(category.id);
                  }).toList();

                  return ListView(
                    children: [
                      _MonthHeader(
                        viewMonth: month,
                        onPrevious: () {
                          ref
                              .read(dashboardViewMonthProvider.notifier)
                              .shiftMonth(-1);
                          ref
                              .read(dashboardCategoryFilterProvider.notifier)
                              .clear();
                        },
                        onNext: () {
                          ref
                              .read(dashboardViewMonthProvider.notifier)
                              .shiftMonth(1);
                          ref
                              .read(dashboardCategoryFilterProvider.notifier)
                              .clear();
                        },
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          _MetricCard(
                            title: 'Income',
                            value: formatMoney(totalIncome),
                          ),
                          _MetricCard(
                            title: 'Expense',
                            value: formatMoney(totalExpense),
                          ),
                          _MetricCard(
                            title: 'Closing Balance',
                            value: formatMoney(totalClosing),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'Accounts',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      for (final summary in summaries)
                        _AccountBalanceTile(
                          accountName: accounts
                              .firstWhere(
                                (account) => account.id == summary.accountId,
                              )
                              .name,
                          summary: summary,
                        ),
                      const SizedBox(height: 24),
                      Text(
                        'Category Totals',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      _CategoryFilterChips(
                        categories: categories
                            .where(
                              (category) =>
                                  (categoryTotals[category.id]?.amountMinor ??
                                      0) >
                                  0,
                            )
                            .toList(),
                        selectedIds: categoryFilterIds,
                        onClear: () => ref
                            .read(dashboardCategoryFilterProvider.notifier)
                            .clear(),
                        onToggle: (id) => ref
                            .read(dashboardCategoryFilterProvider.notifier)
                            .toggle(id),
                      ),
                      const SizedBox(height: 8),
                      if (visibleCategories.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('No category totals for this filter.'),
                          ),
                        )
                      else
                        for (final category in visibleCategories)
                          ListTile(
                            title: Text(category.name),
                            subtitle: Text(
                              categoryTotals[category.id]!.typeLabel,
                            ),
                            trailing: Text(
                              formatMoney(
                                categoryTotals[category.id]!.amountMinor,
                              ),
                            ),
                          ),
                      if (isOwner) ...[
                        const SizedBox(height: 24),
                        Text(
                          'Member spending',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        if (memberTotals.isEmpty)
                          const Card(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text('No member totals for this month.'),
                            ),
                          )
                        else
                          for (final total in memberTotals)
                            ListTile(
                              title: Text(_memberLabel(members, total.userId)),
                              subtitle: Text(
                                'Income ${formatMoney(total.totalIncomeMinor)}',
                              ),
                              trailing: Text(
                                formatMoney(total.totalExpenseMinor),
                              ),
                            ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: () => context.push('/transactions/create'),
                        icon: const Icon(Icons.add),
                        label: const Text('Add Transaction'),
                      ),
                    ],
                  );
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) =>
                    Center(child: Text(userFacingErrorMessage(error))),
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stackTrace) =>
                  Center(child: Text(userFacingErrorMessage(error))),
            ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stackTrace) =>
                Center(child: Text(userFacingErrorMessage(error))),
          ),
        ),
      ),
    );
  }
}

MonthlyAccountSummary _summaryFromAggregate({
  required Account account,
  required String month,
  required int openingBalanceMinor,
  HouseholdMonthAccountTotal? totals,
}) {
  return MonthlyAccountSummary(
    accountId: account.id,
    month: month,
    openingBalanceMinor: openingBalanceMinor,
    totalIncomeMinor: totals?.totalIncomeMinor ?? 0,
    totalExpenseMinor: totals?.totalExpenseMinor ?? 0,
    transferInMinor: totals?.transferInMinor ?? 0,
    transferOutMinor: totals?.transferOutMinor ?? 0,
  );
}

Map<String, _CategoryTotal> _buildCategoryTotalsFromAggregates({
  required List<HouseholdMonthCategoryTotal> totals,
  required List<Category> categories,
}) {
  final categoryById = {
    for (final category in categories) category.id: category,
  };
  return {
    for (final total in totals)
      if (categoryById[total.categoryId] != null)
        total.categoryId: _CategoryTotal(
          amountMinor: total.amountMinor,
          typeLabel: categoryById[total.categoryId]!.type,
        ),
  };
}

String _memberLabel(List<HouseholdMember> members, String userId) {
  final member = members.where((row) => row.userId == userId).firstOrNull;
  return member?.displayName ?? member?.email ?? userId;
}

/// Totals one category's income or expense amounts for the selected month.
Map<String, _CategoryTotal> _buildCategoryTotals({
  required List<FinanceTransaction> transactions,
  required List<Category> categories,
}) {
  final categoryById = {
    for (final category in categories) category.id: category,
  };
  final totals = <String, _CategoryTotal>{};

  for (final transaction in transactions) {
    final categoryId = transaction.categoryId;
    if (categoryId == null) {
      continue;
    }
    final category = categoryById[categoryId];
    if (category == null) {
      continue;
    }

    // Keep income and expense separate so "spent" is not mixed with earned.
    final type = FinanceTransactionType.values.byName(transaction.type);
    if (type != FinanceTransactionType.income &&
        type != FinanceTransactionType.expense) {
      continue;
    }

    totals.update(
      categoryId,
      (value) => _CategoryTotal(
        amountMinor: value.amountMinor + transaction.amountMinor,
        typeLabel: category.type,
      ),
      ifAbsent: () => _CategoryTotal(
        amountMinor: transaction.amountMinor,
        typeLabel: category.type,
      ),
    );
  }

  return totals;
}

class _CategoryTotal {
  const _CategoryTotal({required this.amountMinor, required this.typeLabel});

  final int amountMinor;
  final String typeLabel;
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.viewMonth,
    required this.onPrevious,
    required this.onNext,
  });

  final String viewMonth;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(onPressed: onPrevious, icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: Text(
            'Month: $viewMonth',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      ],
    );
  }
}

class _CategoryFilterChips extends StatelessWidget {
  const _CategoryFilterChips({
    required this.categories,
    required this.selectedIds,
    required this.onClear,
    required this.onToggle,
  });

  final List<Category> categories;
  final Set<String> selectedIds;
  final VoidCallback onClear;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: const Text('All'),
              selected: selectedIds.isEmpty,
              onSelected: (_) => onClear(),
            ),
          ),
          for (final category in categories)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(category.name),
                selected: selectedIds.contains(category.id),
                onSelected: (_) => onToggle(category.id),
              ),
            ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 180,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              const SizedBox(height: 8),
              Text(value, style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountBalanceTile extends StatelessWidget {
  const _AccountBalanceTile({required this.accountName, required this.summary});

  final String accountName;
  final MonthlyAccountSummary summary;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        title: Text(accountName),
        subtitle: Text(
          'Income ${formatMoney(summary.totalIncomeMinor)} | '
          'Expense ${formatMoney(summary.totalExpenseMinor)} | '
          'Transfer ${formatMoney(summary.transferInMinor - summary.transferOutMinor)}',
        ),
        trailing: Text(formatMoney(summary.closingBalanceMinor)),
      ),
    );
  }
}
