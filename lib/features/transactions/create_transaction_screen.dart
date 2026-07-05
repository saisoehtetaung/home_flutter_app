import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_scaffold.dart';
import '../../app/auth_providers.dart';
import '../../app/finance_providers.dart';
import '../../data/finance_repository.dart';
import '../../data/local/app_database.dart';
import '../../domain/finance_calculator.dart';
import '../shared/date_picker_field.dart';

/// Screen for creating a new transaction.
class CreateTransactionScreen extends ConsumerStatefulWidget {
  /// Creates the create transaction screen.
  const CreateTransactionScreen({super.key});

  @override
  ConsumerState<CreateTransactionScreen> createState() =>
      _CreateTransactionScreenState();
}

class _CreateTransactionScreenState extends ConsumerState<CreateTransactionScreen> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  FinanceTransactionType _type = FinanceTransactionType.expense;
  DateTime _occurredOn = DateTime.now();
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  String? _categoryId;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accountsValue = ref.watch(activeAccountsProvider);
    final categoriesValue = ref.watch(activeCategoriesProvider);

    return FinanceAppScaffold(
      title: 'New Transaction',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: accountsValue.when(
          data: (accounts) => categoriesValue.when(
            data: (categories) {
              final matchingCategories = categories
                  .where(
                    (category) =>
                        category.type ==
                        (_type == FinanceTransactionType.income
                            ? FinanceCategoryType.income.name
                            : FinanceCategoryType.expense.name),
                  )
                  .toList();
              _accountId ??= accounts.firstOrNull?.id;
              _fromAccountId ??= accounts.firstOrNull?.id;
              _toAccountId ??= accounts.skip(1).firstOrNull?.id;
              _categoryId ??= matchingCategories.firstOrNull?.id;

              return ListView(
                children: [
                  DatePickerField(
                    label: 'Transaction date',
                    selectedDate: _occurredOn,
                    onDateChanged: (date) => setState(() => _occurredOn = date),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<FinanceTransactionType>(
                    initialValue: _type,
                    decoration: const InputDecoration(
                      labelText: 'Transaction type',
                    ),
                    items: [
                      for (final type in FinanceTransactionType.values)
                        DropdownMenuItem(value: type, child: Text(type.name)),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _type = value;
                          _categoryId = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _amountController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Amount (MMK)'),
                  ),
                  const SizedBox(height: 8),
                  if (_type == FinanceTransactionType.transfer) ...[
                    _AccountDropdown(
                      label: 'From account',
                      value: _fromAccountId,
                      accounts: accounts,
                      onChanged: (value) => setState(() => _fromAccountId = value),
                    ),
                    _AccountDropdown(
                      label: 'To account',
                      value: _toAccountId,
                      accounts: accounts,
                      onChanged: (value) => setState(() => _toAccountId = value),
                    ),
                  ] else ...[
                    _AccountDropdown(
                      label: 'Account',
                      value: _accountId,
                      accounts: accounts,
                      onChanged: (value) => setState(() => _accountId = value),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: matchingCategories.any(
                        (category) => category.id == _categoryId,
                      )
                          ? _categoryId
                          : null,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: [
                        for (final category in matchingCategories)
                          DropdownMenuItem(
                            value: category.id,
                            child: Text(category.name),
                          ),
                      ],
                      onChanged: (value) => setState(() => _categoryId = value),
                    ),
                  ],
                  TextField(
                    controller: _noteController,
                    decoration: const InputDecoration(labelText: 'Note'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => _saveTransaction(context),
                    child: const Text('Save Transaction'),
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
      ),
    );
  }

  Future<void> _saveTransaction(BuildContext context) async {
    final amount = int.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      return;
    }

    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      final repository = ref.read(financeRepositoryProvider);
      if (_type == FinanceTransactionType.transfer) {
        await repository.addTransferTransaction(
          householdId: householdId,
          occurredOn: _occurredOn,
          amountMinor: amount,
          fromAccountId: _fromAccountId!,
          toAccountId: _toAccountId!,
          userId: ref.read(requiredUserIdProvider),
          note: _noteController.text.trim(),
        );
      } else {
        await repository.addIncomeOrExpenseTransaction(
          householdId: householdId,
          type: _type,
          occurredOn: _occurredOn,
          amountMinor: amount,
          accountId: _accountId!,
          categoryId: _categoryId!,
          userId: ref.read(requiredUserIdProvider),
          note: _noteController.text.trim(),
        );
      }
      if (!context.mounted) {
        return;
      }
      context.pop();
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }
}

class _AccountDropdown extends StatelessWidget {
  const _AccountDropdown({
    required this.label,
    required this.value,
    required this.accounts,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<Account> accounts;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: accounts.any((account) => account.id == value)
          ? value
          : null,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final account in accounts)
          DropdownMenuItem<String>(
            value: account.id,
            child: Text(account.name),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
