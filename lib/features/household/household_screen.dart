import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_scaffold.dart';
import '../../app/auth_providers.dart';
import '../../app/finance_providers.dart';
import '../../data/finance_repository.dart';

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
              error: (error, stackTrace) => Text('$error'),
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
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      return;
    }

    await ref
        .read(financeRepositoryProvider)
        .createHouseholdWithOwner(
          name: name,
          ownerId: ref.read(requiredUserIdProvider),
          ownerRole: 'owner',
        );
    ref.invalidate(activeHouseholdIdProvider);
    _nameController.clear();
  }
}
