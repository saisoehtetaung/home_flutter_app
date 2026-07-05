import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_scaffold.dart';
import '../../app/finance_providers.dart';
import '../../domain/finance_calculator.dart';
import '../../domain/money_formatter.dart';

/// Dashboard showing realtime monthly totals.
class DashboardScreen extends ConsumerWidget {
  /// Creates the dashboard screen.
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(currentMonthProvider);
    final accountsValue = ref.watch(activeAccountsProvider);
    final categoriesValue = ref.watch(activeCategoriesProvider);
    final transactionsValue = ref.watch(activeTransactionsProvider);
    final balancesValue = ref.watch(activeMonthlyBalancesProvider);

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
                final summaries = calculateMonthlySummaries(
                  month: month,
                  accounts: [
                    for (final account in accounts)
                      FinanceAccountRef(
                        id: account.id,
                        name: account.name,
                        type: FinanceAccountType.values.byName(account.type),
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
                final categoryTotals = <String, int>{};
                for (final transaction in transactions) {
                  final categoryId = transaction.categoryId;
                  if (categoryId != null) {
                    categoryTotals.update(
                      categoryId,
                      (value) => value + transaction.amountMinor,
                      ifAbsent: () => transaction.amountMinor,
                    );
                  }
                }

                return ListView(
                  children: [
                    Text(
                      'Current Month: $month',
                      style: Theme.of(context).textTheme.titleLarge,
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
                    for (final category in categories)
                      if ((categoryTotals[category.id] ?? 0) > 0)
                        ListTile(
                          title: Text(category.name),
                          subtitle: Text(category.type),
                          trailing: Text(
                            formatMoney(categoryTotals[category.id] ?? 0),
                          ),
                        ),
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
              error: (error, stackTrace) => Center(child: Text('$error')),
            ),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stackTrace) => Center(child: Text('$error')),
          ),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => Center(child: Text('$error')),
        ),
        ),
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
