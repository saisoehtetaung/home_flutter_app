import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../../domain/money_formatter.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';
import '../../shared/widgets/date_picker_field.dart';

/// In-memory shopping list item with name and price.
class ShoppingListItem {
  /// Creates a shopping list item.
  const ShoppingListItem({required this.name, required this.priceMinor});

  /// Item name.
  final String name;

  /// Item price in minor units.
  final int priceMinor;
}

/// Screen for building a shopping list and confirming it as an expense.
class ShoppingListScreen extends ConsumerStatefulWidget {
  /// Creates the shopping list screen.
  const ShoppingListScreen({super.key});

  @override
  ConsumerState<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends ConsumerState<ShoppingListScreen> {
  final _itemNameController = TextEditingController();
  final _itemPriceController = TextEditingController();
  final _paidAmountController = TextEditingController();
  final List<ShoppingListItem> _items = [];
  DateTime _occurredOn = DateTime.now();
  String? _accountId;

  int get _itemsTotal =>
      _items.fold<int>(0, (sum, item) => sum + item.priceMinor);

  @override
  void dispose() {
    _itemNameController.dispose();
    _itemPriceController.dispose();
    _paidAmountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accountsValue = ref.watch(activeAccountsProvider);

    return FinanceAppScaffold(
      title: 'Shopping List',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: accountsValue.when(
          data: (accounts) {
            _accountId ??= accounts.firstOrNull?.id;

            return ListView(
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Add Item',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _itemNameController,
                          decoration: const InputDecoration(
                            labelText: 'Item name',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _itemPriceController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Price (MMK)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _addItem,
                          icon: const Icon(Icons.add),
                          label: const Text('Add to list'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Items (${_items.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                _TotalRow(label: 'Items total', amount: _itemsTotal),
                const SizedBox(height: 8),
                if (_items.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No items yet. Add products as you shop.'),
                    ),
                  )
                else ...[
                  for (var index = 0; index < _items.length; index++)
                    Card(
                      child: ListTile(
                        title: Text(_items[index].name),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(formatMoney(_items[index].priceMinor)),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => setState(() {
                                _items.removeAt(index);
                              }),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                Card(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Confirm Payment',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Enter the actual amount you paid. It can differ from '
                          'the items total.',
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _paidAmountController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Paid amount (MMK)',
                            hintText: _itemsTotal > 0
                                ? 'Suggested: $_itemsTotal'
                                : null,
                          ),
                        ),
                        const SizedBox(height: 8),
                        DatePickerField(
                          label: 'Transaction date',
                          selectedDate: _occurredOn,
                          onDateChanged: (date) =>
                              setState(() => _occurredOn = date),
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue:
                              accounts.any(
                                (account) => account.id == _accountId,
                              )
                              ? _accountId
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Account',
                          ),
                          items: [
                            for (final account in accounts)
                              DropdownMenuItem(
                                value: account.id,
                                child: Text(account.name),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _accountId = value),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _items.isEmpty ? null : _confirmShopping,
                          icon: const Icon(Icons.check_circle_outline),
                          label: const Text('Confirm shopping expense'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) =>
              Center(child: Text(userFacingErrorMessage(error))),
        ),
      ),
    );
  }

  void _addItem() {
    final name = _itemNameController.text.trim();
    final price = int.tryParse(_itemPriceController.text.trim());
    if (name.isEmpty || price == null || price <= 0) {
      return;
    }
    setState(() {
      _items.add(ShoppingListItem(name: name, priceMinor: price));
      _itemNameController.clear();
      _itemPriceController.clear();
    });
  }

  Future<void> _confirmShopping() async {
    final paidAmount = int.tryParse(_paidAmountController.text.trim());
    if (paidAmount == null || paidAmount <= 0) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter the paid amount before confirming.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm shopping expense'),
        content: Text(
          'Create expense ${formatMoney(paidAmount)} under Grocery Shopping '
          'on ${formatTransactionDate(_occurredOn)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }

    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      final repository = ref.read(financeRepositoryProvider);
      final categoryId = await repository.ensureCategoryByName(
        householdId: householdId,
        name: groceryShoppingCategoryName,
        type: FinanceCategoryType.expense,
        userId: ref.read(requiredUserIdProvider),
      );
      final note = _items.isEmpty
          ? 'Grocery shopping'
          : 'Grocery shopping: ${_items.map((item) => item.name).join(', ')}';

      await repository.addIncomeOrExpenseTransaction(
        householdId: householdId,
        type: FinanceTransactionType.expense,
        occurredOn: _occurredOn,
        amountMinor: paidAmount,
        accountId: _accountId!,
        categoryId: categoryId,
        userId: ref.read(requiredUserIdProvider),
        note: note,
      );

      if (!mounted) {
        return;
      }
      setState(() {
        _items.clear();
        _paidAmountController.clear();
        _occurredOn = DateTime.now();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Expense ${formatMoney(paidAmount)} recorded as Grocery Shopping.',
          ),
        ),
      );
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

class _TotalRow extends StatelessWidget {
  const _TotalRow({required this.label, required this.amount});

  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        Text(
          formatMoney(amount),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ],
    );
  }
}
