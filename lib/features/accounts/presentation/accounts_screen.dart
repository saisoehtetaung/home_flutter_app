import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';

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
                error: (error, stackTrace) =>
                    Center(child: Text(userFacingErrorMessage(error))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addAccount() async {
    final nameError = AppValidators.requiredName(
      _nameController.text,
      label: 'Account name',
    );
    if (nameError != null) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(nameError)));
      return;
    }

    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      await ref
          .read(financeRepositoryProvider)
          .addAccount(
            householdId: householdId,
            name: _nameController.text.trim(),
            type: _type,
            userId: ref.read(requiredUserIdProvider),
          );
      _nameController.clear();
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
