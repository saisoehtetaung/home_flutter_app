import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';

/// Screen for income and expense category management.
class CategoriesScreen extends ConsumerStatefulWidget {
  /// Creates the categories screen.
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  final _nameController = TextEditingController();
  FinanceCategoryType _type = FinanceCategoryType.expense;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categoriesValue = ref.watch(activeCategoriesProvider);

    return FinanceAppScaffold(
      title: 'Categories',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Category name'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<FinanceCategoryType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Category type'),
              items: [
                for (final type in FinanceCategoryType.values)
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
              onPressed: _addCategory,
              child: const Text('Add Category'),
            ),
            const Divider(height: 32),
            Expanded(
              child: categoriesValue.when(
                data: (categories) => ListView(
                  children: [
                    for (final category in categories)
                      ListTile(
                        title: Text(category.name),
                        subtitle: Text(category.type),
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

  Future<void> _addCategory() async {
    final nameError = AppValidators.requiredName(
      _nameController.text,
      label: 'Category name',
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
          .addCategory(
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
