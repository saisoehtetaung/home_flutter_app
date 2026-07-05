import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_scaffold.dart';
import '../../app/auth_providers.dart';
import '../../app/finance_providers.dart';
import '../../data/finance_repository.dart';
import '../../domain/finance_calculator.dart';

/// Screen for account setup and management.
class AccountsScreen extends ConsumerStatefulWidget {
  /// Creates the accounts screen.
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  final _nameController = TextEditingController();
  FinanceAccountType _type = FinanceAccountType.cash;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accountsValue = ref.watch(activeAccountsProvider);

    return FinanceAppScaffold(
      title: 'Accounts',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Account name'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<FinanceAccountType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Account type'),
              items: [
                for (final type in FinanceAccountType.values)
                  DropdownMenuItem(value: type, child: Text(type.name)),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _type = value);
                }
              },
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _addAccount,
              child: const Text('Add Account'),
            ),
            const Divider(height: 32),
            Expanded(
              child: accountsValue.when(
                data: (accounts) => ListView(
                  children: [
                    for (final account in accounts)
                      ListTile(
                        title: Text(account.name),
                        subtitle: Text(account.type),
                        trailing: account.isActive
                            ? const Text('Active')
                            : const Text('Inactive'),
                      ),
                  ],
                ),
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, stackTrace) => Center(child: Text('$error')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addAccount() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }

    final householdId = await ref.read(activeHouseholdIdProvider.future);
    await ref
        .read(financeRepositoryProvider)
        .addAccount(
          householdId: householdId,
          name: name,
          type: _type,
          userId: ref.read(requiredUserIdProvider),
        );
    _nameController.clear();
  }
}
