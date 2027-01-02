import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/local/app_database.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../../domain/money_formatter.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';
import '../../shared/widgets/date_picker_field.dart';

/// In-memory draft entry for batch transaction create.
class _BatchDraft {
  const _BatchDraft({
    required this.type,
    required this.amountMinor,
    this.accountId,
    this.fromAccountId,
    this.toAccountId,
    this.categoryId,
    this.note,
  });

  final FinanceTransactionType type;
  final int amountMinor;
  final String? accountId;
  final String? fromAccountId;
  final String? toAccountId;
  final String? categoryId;
  final String? note;
}

/// Screen for creating one or more transactions in a batch.
class CreateTransactionScreen extends ConsumerStatefulWidget {
  /// Creates the create transaction screen.
  const CreateTransactionScreen({super.key});

  @override
  ConsumerState<CreateTransactionScreen> createState() =>
      _CreateTransactionScreenState();
}

class _CreateTransactionScreenState
    extends ConsumerState<CreateTransactionScreen> {
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final List<_BatchDraft> _batch = [];
  FinanceTransactionType _type = FinanceTransactionType.expense;
  DateTime _occurredOn = DateTime.now();
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  String? _categoryId;
  bool _isSubmitting = false;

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
                    decoration: const InputDecoration(
                      labelText: 'Amount (MMK)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_type == FinanceTransactionType.transfer) ...[
                    _AccountDropdown(
                      label: 'From account',
                      value: _fromAccountId,
                      accounts: accounts,
                      onChanged: (value) =>
                          setState(() => _fromAccountId = value),
                    ),
                    _AccountDropdown(
                      label: 'To account',
                      value: _toAccountId,
                      accounts: accounts,
                      onChanged: (value) =>
                          setState(() => _toAccountId = value),
                    ),
                  ] else ...[
                    _AccountDropdown(
                      label: 'Account',
                      value: _accountId,
                      accounts: accounts,
                      onChanged: (value) => setState(() => _accountId = value),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue:
                          matchingCategories.any(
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
                  OutlinedButton.icon(
                    onPressed: _isSubmitting ? null : _addToBatch,
                    icon: const Icon(Icons.playlist_add),
                    label: const Text('Add to batch'),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Batch (${_batch.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (_batch.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'No drafts yet. Add transactions to the batch, then submit all.',
                        ),
                      ),
                    )
                  else
                    for (var index = 0; index < _batch.length; index++)
                      _BatchDraftTile(
                        draft: _batch[index],
                        accounts: accounts,
                        categories: categories,
                        onRemove: _isSubmitting
                            ? null
                            : () => setState(() => _batch.removeAt(index)),
                      ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _batch.isEmpty || _isSubmitting
                        ? null
                        : () => _submitAll(context),
                    child: Text(_isSubmitting ? 'Submitting…' : 'Submit all'),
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
      ),
    );
  }

  void _addToBatch() {
    final amount = int.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid amount greater than 0.')),
      );
      return;
    }

    if (_type == FinanceTransactionType.transfer) {
      if (_fromAccountId == null || _toAccountId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select from and to accounts.')),
        );
        return;
      }
      if (_fromAccountId == _toAccountId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('From and to accounts must differ.')),
        );
        return;
      }
    } else {
      if (_accountId == null || _categoryId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select an account and category.')),
        );
        return;
      }
    }

    final note = _noteController.text.trim();
    setState(() {
      _batch.add(
        _BatchDraft(
          type: _type,
          amountMinor: amount,
          accountId: _type == FinanceTransactionType.transfer
              ? null
              : _accountId,
          fromAccountId: _type == FinanceTransactionType.transfer
              ? _fromAccountId
              : null,
          toAccountId: _type == FinanceTransactionType.transfer
              ? _toAccountId
              : null,
          categoryId: _type == FinanceTransactionType.transfer
              ? null
              : _categoryId,
          note: note.isEmpty ? null : note,
        ),
      );
      _amountController.clear();
      _noteController.clear();
    });
  }

  Future<void> _submitAll(BuildContext context) async {
    if (_batch.isEmpty) {
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      final repository = ref.read(financeRepositoryProvider);
      final userId = ref.read(requiredUserIdProvider);

      while (_batch.isNotEmpty) {
        final draft = _batch.first;
        if (draft.type == FinanceTransactionType.transfer) {
          await repository.addTransferTransaction(
            householdId: householdId,
            occurredOn: _occurredOn,
            amountMinor: draft.amountMinor,
            fromAccountId: draft.fromAccountId!,
            toAccountId: draft.toAccountId!,
            userId: userId,
            note: draft.note,
          );
        } else {
          await repository.addIncomeOrExpenseTransaction(
            householdId: householdId,
            type: draft.type,
            occurredOn: _occurredOn,
            amountMinor: draft.amountMinor,
            accountId: draft.accountId!,
            categoryId: draft.categoryId!,
            userId: userId,
            note: draft.note,
          );
        }
        if (!mounted) {
          return;
        }
        setState(() => _batch.removeAt(0));
      }

      if (!context.mounted) {
        return;
      }
      context.pop();
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }
}

class _BatchDraftTile extends StatelessWidget {
  const _BatchDraftTile({
    required this.draft,
    required this.accounts,
    required this.categories,
    required this.onRemove,
  });

  final _BatchDraft draft;
  final List<Account> accounts;
  final List<Category> categories;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final subtitle = switch (draft.type) {
      FinanceTransactionType.transfer =>
        '${_accountName(draft.fromAccountId)} → ${_accountName(draft.toAccountId)}',
      _ =>
        '${_accountName(draft.accountId)} · ${_categoryName(draft.categoryId)}',
    };
    final note = draft.note;

    return Card(
      child: ListTile(
        title: Text('${draft.type.name} · ${formatMoney(draft.amountMinor)}'),
        subtitle: Text(
          note == null || note.isEmpty ? subtitle : '$subtitle\n$note',
        ),
        isThreeLine: note != null && note.isNotEmpty,
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline),
          onPressed: onRemove,
        ),
      ),
    );
  }

  String _accountName(String? id) {
    if (id == null) {
      return '—';
    }
    return accounts
            .where((account) => account.id == id)
            .map((account) => account.name)
            .firstOrNull ??
        '—';
  }

  String _categoryName(String? id) {
    if (id == null) {
      return '—';
    }
    return categories
            .where((category) => category.id == id)
            .map((category) => category.name)
            .firstOrNull ??
        '—';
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
