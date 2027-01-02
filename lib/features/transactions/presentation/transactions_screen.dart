import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/local/app_database.dart';
import '../../../domain/finance_calculator.dart';
import '../../../domain/money_formatter.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';
import '../providers/transactions_providers.dart';
import 'transaction_edit_dialog.dart';

/// Screen for browsing and editing transactions.
class TransactionsScreen extends ConsumerWidget {
  /// Creates the transactions screen.
  const TransactionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountsValue = ref.watch(activeAccountsProvider);
    final categoriesValue = ref.watch(activeCategoriesProvider);
    final transactionsValue = ref.watch(viewMonthTransactionsProvider);
    final viewMonth = ref.watch(transactionsViewMonthProvider);
    final filter = ref.watch(transactionListFilterProvider);
    final isClosedValue = ref.watch(isViewMonthClosedProvider);
    final isOwner = ref
        .watch(isHouseholdOwnerProvider)
        .maybeWhen(data: (value) => value, orElse: () => false);
    final members = ref
        .watch(activeHouseholdMembersProvider)
        .maybeWhen(
          data: (value) => value,
          orElse: () => const <HouseholdMember>[],
        );
    final userId = ref.watch(currentUserIdProvider);

    return FinanceAppScaffold(
      title: 'Transactions',
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/transactions/create'),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: accountsValue.when(
          data: (accounts) => categoriesValue.when(
            data: (categories) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MonthHeader(
                  viewMonth: viewMonth,
                  isClosed: isClosedValue.maybeWhen(
                    data: (value) => value,
                    orElse: () => false,
                  ),
                  onPrevious: () => ref
                      .read(transactionsViewMonthProvider.notifier)
                      .shiftMonth(-1),
                  onNext: () => ref
                      .read(transactionsViewMonthProvider.notifier)
                      .shiftMonth(1),
                ),
                const SizedBox(height: 8),
                _FilterChips(
                  selected: filter,
                  onSelected: (value) => ref
                      .read(transactionListFilterProvider.notifier)
                      .setFilter(value),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: transactionsValue.when(
                    data: (transactions) {
                      final filtered = _filterTransactions(
                        transactions,
                        filter,
                      );
                      final totalIncome = filtered
                          .where(
                            (item) =>
                                item.type == FinanceTransactionType.income.name,
                          )
                          .fold<int>(0, (sum, item) => sum + item.amountMinor);
                      final totalExpense = filtered
                          .where(
                            (item) =>
                                item.type ==
                                FinanceTransactionType.expense.name,
                          )
                          .fold<int>(0, (sum, item) => sum + item.amountMinor);

                      if (filtered.isEmpty) {
                        return Center(
                          child: Text(
                            filter == TransactionListFilter.all
                                ? 'No transactions for $viewMonth'
                                : 'No ${filter.name} transactions for $viewMonth',
                          ),
                        );
                      }

                      return Column(
                        children: [
                          if (filter == TransactionListFilter.all ||
                              filter == TransactionListFilter.income ||
                              filter == TransactionListFilter.expense)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  if (filter == TransactionListFilter.all ||
                                      filter == TransactionListFilter.income)
                                    Expanded(
                                      child: _SummaryChip(
                                        label: 'Income',
                                        amount: totalIncome,
                                        color: Colors.green,
                                      ),
                                    ),
                                  if (filter == TransactionListFilter.all)
                                    const SizedBox(width: 8),
                                  if (filter == TransactionListFilter.all ||
                                      filter == TransactionListFilter.expense)
                                    Expanded(
                                      child: _SummaryChip(
                                        label: 'Expense',
                                        amount: totalExpense,
                                        color: Colors.red,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          Expanded(
                            child: ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (context, index) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final transaction = filtered[index];
                                final canEdit =
                                    isOwner || transaction.createdBy == userId;
                                return _TransactionTile(
                                  transaction: transaction,
                                  accounts: accounts,
                                  categories: categories,
                                  createdByLabel: isOwner
                                      ? _memberLabel(
                                          members,
                                          transaction.createdBy,
                                        )
                                      : null,
                                  isMonthClosed: isClosedValue.maybeWhen(
                                    data: (value) => value,
                                    orElse: () => false,
                                  ),
                                  canEdit: canEdit,
                                  onTap: () => showEditTransactionDialog(
                                    context: context,
                                    ref: ref,
                                    transaction: transaction,
                                    accounts: accounts,
                                    categories: categories,
                                    isMonthClosed: isClosedValue.maybeWhen(
                                      data: (value) => value,
                                      orElse: () => false,
                                    ),
                                    canEdit: canEdit,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, stackTrace) =>
                        Center(child: Text(userFacingErrorMessage(error))),
                  ),
                ),
              ],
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
    );
  }

  List<FinanceTransaction> _filterTransactions(
    List<FinanceTransaction> transactions,
    TransactionListFilter filter,
  ) {
    return switch (filter) {
      TransactionListFilter.all => transactions,
      TransactionListFilter.income =>
        transactions
            .where((item) => item.type == FinanceTransactionType.income.name)
            .toList(),
      TransactionListFilter.expense =>
        transactions
            .where((item) => item.type == FinanceTransactionType.expense.name)
            .toList(),
      TransactionListFilter.transfer =>
        transactions
            .where((item) => item.type == FinanceTransactionType.transfer.name)
            .toList(),
    };
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.viewMonth,
    required this.isClosed,
    required this.onPrevious,
    required this.onNext,
  });

  final String viewMonth;
  final bool isClosed;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(onPressed: onPrevious, icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: Column(
            children: [
              Text(
                viewMonth,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              if (isClosed)
                const Text(
                  'Closed month (read-only)',
                  style: TextStyle(color: Colors.orange, fontSize: 12),
                ),
            ],
          ),
        ),
        IconButton(onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      ],
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.onSelected});

  final TransactionListFilter selected;
  final ValueChanged<TransactionListFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final filter in TransactionListFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(filter.name),
                selected: selected == filter,
                onSelected: (_) => onSelected(filter),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryChip extends StatelessWidget {
  const _SummaryChip({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
          Text(
            formatMoney(amount),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}

String _memberLabel(List<HouseholdMember> members, String userId) {
  final member = members.where((row) => row.userId == userId).firstOrNull;
  return member?.displayName ?? member?.email ?? userId;
}

class _TransactionTile extends StatelessWidget {
  const _TransactionTile({
    required this.transaction,
    required this.accounts,
    required this.categories,
    required this.isMonthClosed,
    required this.canEdit,
    required this.onTap,
    this.createdByLabel,
  });

  final FinanceTransaction transaction;
  final List<Account> accounts;
  final List<Category> categories;
  final bool isMonthClosed;
  final bool canEdit;
  final VoidCallback onTap;
  final String? createdByLabel;

  @override
  Widget build(BuildContext context) {
    final type = FinanceTransactionType.values.byName(transaction.type);
    final amountColor = switch (type) {
      FinanceTransactionType.income => Colors.green,
      FinanceTransactionType.expense => Colors.red,
      FinanceTransactionType.transfer => Colors.blue,
    };
    final categoryName = categories
        .where((category) => category.id == transaction.categoryId)
        .map((category) => category.name)
        .firstOrNull;
    final accountLabel = _accountLabel(accounts, transaction);

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: amountColor.withValues(alpha: 0.12),
                child: Icon(
                  switch (type) {
                    FinanceTransactionType.income => Icons.arrow_downward,
                    FinanceTransactionType.expense => Icons.arrow_upward,
                    FinanceTransactionType.transfer => Icons.swap_horiz,
                  },
                  color: amountColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      type.name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(formatTransactionDate(transaction.occurredOn)),
                    if (categoryName != null) Text(categoryName),
                    if (accountLabel != null) Text(accountLabel),
                    if (createdByLabel != null)
                      Text('Added by $createdByLabel'),
                    if ((transaction.note ?? '').isNotEmpty)
                      Text(
                        transaction.note!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatMoney(transaction.amountMinor),
                    style: TextStyle(
                      color: amountColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    isMonthClosed || !canEdit ? 'View' : 'Edit',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _accountLabel(
    List<Account> accounts,
    FinanceTransaction transaction,
  ) {
    if (transaction.type == FinanceTransactionType.transfer.name) {
      final from = accounts
          .where((account) => account.id == transaction.fromAccountId)
          .map((account) => account.name)
          .firstOrNull;
      final to = accounts
          .where((account) => account.id == transaction.toAccountId)
          .map((account) => account.name)
          .firstOrNull;
      if (from != null && to != null) {
        return '$from → $to';
      }
    }
    return accounts
        .where((account) => account.id == transaction.accountId)
        .map((account) => account.name)
        .firstOrNull;
  }
}
