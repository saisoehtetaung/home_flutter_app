import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../data/local/app_database.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';
import '../../shared/widgets/date_picker_field.dart';

/// Shows a dialog to edit an existing transaction.
Future<bool?> showEditTransactionDialog({
  required BuildContext context,
  required WidgetRef ref,
  required FinanceTransaction transaction,
  required List<Account> accounts,
  required List<Category> categories,
  required bool isMonthClosed,
  bool canEdit = true,
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) => _EditTransactionDialog(
      transaction: transaction,
      accounts: accounts,
      categories: categories,
      isMonthClosed: isMonthClosed,
      canEdit: canEdit,
    ),
  );
}

class _EditTransactionDialog extends ConsumerStatefulWidget {
  const _EditTransactionDialog({
    required this.transaction,
    required this.accounts,
    required this.categories,
    required this.isMonthClosed,
    required this.canEdit,
  });

  final FinanceTransaction transaction;
  final List<Account> accounts;
  final List<Category> categories;
  final bool isMonthClosed;
  final bool canEdit;

  bool get _readOnly => isMonthClosed || !canEdit;

  @override
  ConsumerState<_EditTransactionDialog> createState() =>
      _EditTransactionDialogState();
}

class _EditTransactionDialogState
    extends ConsumerState<_EditTransactionDialog> {
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late FinanceTransactionType _type;
  late DateTime _occurredOn;
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  String? _categoryId;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: widget.transaction.amountMinor.toString(),
    );
    _noteController = TextEditingController(
      text: widget.transaction.note ?? '',
    );
    _type = FinanceTransactionType.values.byName(widget.transaction.type);
    _occurredOn = widget.transaction.occurredOn;
    _accountId = widget.transaction.accountId;
    _fromAccountId = widget.transaction.fromAccountId;
    _toAccountId = widget.transaction.toAccountId;
    _categoryId = widget.transaction.categoryId;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matchingCategories = widget.categories
        .where(
          (category) =>
              category.type ==
              (_type == FinanceTransactionType.income
                  ? FinanceCategoryType.income.name
                  : FinanceCategoryType.expense.name),
        )
        .toList();

    return AlertDialog(
      title: Text(widget._readOnly ? 'View Transaction' : 'Edit Transaction'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.isMonthClosed)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'This month is closed. Transactions cannot be edited.',
                  style: TextStyle(color: Colors.orange),
                ),
              )
            else if (!widget.canEdit)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('You can only edit transactions you added.'),
              ),
            DatePickerField(
              label: 'Transaction date',
              selectedDate: _occurredOn,
              enabled: !widget._readOnly,
              onDateChanged: (date) => setState(() => _occurredOn = date),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<FinanceTransactionType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Transaction type'),
              items: [
                for (final type in FinanceTransactionType.values)
                  DropdownMenuItem(value: type, child: Text(type.name)),
              ],
              onChanged: widget._readOnly
                  ? null
                  : (value) {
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
              enabled: !widget._readOnly,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (MMK)'),
            ),
            const SizedBox(height: 8),
            if (_type == FinanceTransactionType.transfer) ...[
              _AccountDropdown(
                label: 'From account',
                value: _fromAccountId,
                accounts: widget.accounts,
                enabled: !widget._readOnly,
                onChanged: (value) => setState(() => _fromAccountId = value),
              ),
              _AccountDropdown(
                label: 'To account',
                value: _toAccountId,
                accounts: widget.accounts,
                enabled: !widget._readOnly,
                onChanged: (value) => setState(() => _toAccountId = value),
              ),
            ] else ...[
              _AccountDropdown(
                label: 'Account',
                value: _accountId,
                accounts: widget.accounts,
                enabled: !widget._readOnly,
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
                onChanged: widget._readOnly
                    ? null
                    : (value) => setState(() => _categoryId = value),
              ),
            ],
            TextField(
              controller: _noteController,
              enabled: !widget._readOnly,
              decoration: const InputDecoration(labelText: 'Note'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(widget._readOnly ? 'Close' : 'Cancel'),
        ),
        if (!widget._readOnly)
          TextButton(onPressed: _delete, child: const Text('Delete')),
        if (!widget._readOnly)
          FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  Future<void> _delete() async {
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      await ref
          .read(financeRepositoryProvider)
          .deleteTransaction(
            transactionId: widget.transaction.id,
            householdId: householdId,
            userId: ref.read(requiredUserIdProvider),
          );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
    }
  }

  Future<void> _save() async {
    final amount = int.tryParse(_amountController.text.trim());
    if (amount == null || amount <= 0) {
      return;
    }

    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      final repository = ref.read(financeRepositoryProvider);
      if (_type == FinanceTransactionType.transfer) {
        await repository.updateTransferTransaction(
          transactionId: widget.transaction.id,
          householdId: householdId,
          occurredOn: _occurredOn,
          amountMinor: amount,
          fromAccountId: _fromAccountId!,
          toAccountId: _toAccountId!,
          userId: ref.read(requiredUserIdProvider),
          note: _noteController.text.trim(),
        );
      } else {
        await repository.updateIncomeOrExpenseTransaction(
          transactionId: widget.transaction.id,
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
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
    }
  }
}

class _AccountDropdown extends StatelessWidget {
  const _AccountDropdown({
    required this.label,
    required this.value,
    required this.accounts,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final String? value;
  final List<Account> accounts;
  final ValueChanged<String?> onChanged;
  final bool enabled;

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
      onChanged: enabled ? onChanged : null,
    );
  }
}
