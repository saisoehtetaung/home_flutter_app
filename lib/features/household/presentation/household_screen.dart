import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';

/// Screen for managing the active household workspace.
class HouseholdScreen extends ConsumerStatefulWidget {
  /// Creates the household screen.
  const HouseholdScreen({super.key});

  @override
  ConsumerState<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends ConsumerState<HouseholdScreen> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final householdId = ref.watch(activeHouseholdIdProvider);

    return FinanceAppScaffold(
      title: 'Household',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            householdId.when(
              data: (id) => Text('Active household: $id'),
              loading: () => const LinearProgressIndicator(),
              error: (error, stackTrace) => Text(userFacingErrorMessage(error)),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'New household name',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _createHousehold,
              child: const Text('Create Household'),
            ),
            const SizedBox(height: 24),
            const Text(
              'Member invite UI is prepared at schema level. In the first app '
              'version, owner and member access is enforced by Supabase RLS.',
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createHousehold() async {
    final nameError = AppValidators.requiredName(
      _nameController.text,
      label: 'Household name',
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
      await ref
          .read(financeRepositoryProvider)
          .createHouseholdWithOwner(
            name: _nameController.text.trim(),
            ownerId: ref.read(requiredUserIdProvider),
            ownerRole: 'owner',
          );
      ref.invalidate(activeHouseholdIdProvider);
      _nameController.clear();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Household created.')),
      );
    } on Object catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userFacingErrorMessage(error))),
      );
    }
  }
}
