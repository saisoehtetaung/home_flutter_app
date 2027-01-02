import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/local/app_database.dart';
import '../../../data/repositories/household_member_admin.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';

/// Screen for owner-only household member administration.
class HouseholdScreen extends ConsumerStatefulWidget {
  /// Creates the household screen.
  const HouseholdScreen({super.key});

  @override
  ConsumerState<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends ConsumerState<HouseholdScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  var _isSubmitting = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOwnerValue = ref.watch(isHouseholdOwnerProvider);
    final membersValue = ref.watch(activeHouseholdMembersProvider);

    return FinanceAppScaffold(
      title: 'Household',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: isOwnerValue.when(
          data: (isOwner) {
            if (!isOwner) {
              return const Center(
                child: Text('Only the household owner can manage members.'),
              );
            }
            return ListView(
              children: [
                Text('Members', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Add a member by email. A new email needs a password. '
                  'If the email already has an account, that account is added '
                  'and its current password stays the same.',
                ),
                const SizedBox(height: 16),
                membersValue.when(
                  data: (members) {
                    if (members.isEmpty) {
                      return const Text('No members yet.');
                    }
                    return Column(
                      children: [
                        for (final member in members)
                          _MemberTile(
                            member: member,
                            onRename: member.role == 'member'
                                ? () => _renameMember(member)
                                : null,
                            onResetPassword: member.role == 'member'
                                ? () => _resetPassword(member)
                                : null,
                            onRemove: member.role == 'member'
                                ? () => _removeMember(member)
                                : null,
                          ),
                      ],
                    );
                  },
                  loading: () => const LinearProgressIndicator(),
                  error: (error, stackTrace) =>
                      Text(userFacingErrorMessage(error)),
                ),
                const SizedBox(height: 24),
                Text(
                  'Add member',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _nameController,
                  enabled: !_isSubmitting,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                TextField(
                  controller: _emailController,
                  enabled: !_isSubmitting,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                TextField(
                  controller: _passwordController,
                  enabled: !_isSubmitting,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    helperText:
                        'Required for a new email, or to restore a removed '
                        'member with no other household. Leave blank to keep '
                        'an existing account password.',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _isSubmitting ? null : _createMember,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Add member'),
                ),
              ],
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => Text(userFacingErrorMessage(error)),
        ),
      ),
    );
  }

  Future<void> _createMember() async {
    final nameError = AppValidators.requiredName(
      _nameController.text,
      label: 'Name',
    );
    final emailError = AppValidators.email(_emailController.text);
    final password = _passwordController.text;
    final passwordError = password.isEmpty
        ? null
        : AppValidators.password(password, forSignUp: true);
    final error = nameError ?? emailError ?? passwordError;
    if (error != null) {
      _showMessage(error);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      await ref
          .read(householdMemberAdminProvider)
          .createMember(
            householdId: householdId,
            displayName: _nameController.text.trim(),
            email: _emailController.text.trim(),
            password: _passwordController.text,
            ownerId: ref.read(requiredUserIdProvider),
          );
      _nameController.clear();
      _emailController.clear();
      _passwordController.clear();
      _showMessage('Member added.');
    } on Object catch (caught) {
      _showMessage(userFacingErrorMessage(caught));
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _renameMember(HouseholdMember member) async {
    final controller = TextEditingController(
      text: member.displayName ?? member.email ?? '',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename member'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) {
      return;
    }
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      await ref
          .read(householdMemberAdminProvider)
          .updateMemberName(
            householdId: householdId,
            memberId: member.id,
            displayName: name,
            ownerId: ref.read(requiredUserIdProvider),
          );
      _showMessage('Member updated.');
    } on Object catch (caught) {
      _showMessage(userFacingErrorMessage(caught));
    }
  }

  Future<void> _resetPassword(HouseholdMember member) async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset password'),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'New password'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    controller.dispose();
    final passwordError = AppValidators.password(password, forSignUp: true);
    if (password == null) {
      return;
    }
    if (passwordError != null) {
      _showMessage(passwordError);
      return;
    }
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      await ref
          .read(householdMemberAdminProvider)
          .resetMemberPassword(
            householdId: householdId,
            memberId: member.id,
            password: password,
            ownerId: ref.read(requiredUserIdProvider),
          );
      _showMessage('Password reset.');
    } on Object catch (caught) {
      _showMessage(userFacingErrorMessage(caught));
    }
  }

  Future<void> _removeMember(HouseholdMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove member?'),
        content: Text(
          '${member.displayName ?? member.email ?? 'This member'} will lose '
          'access to this household. Their past transactions stay visible '
          'to the owner.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      await ref
          .read(householdMemberAdminProvider)
          .removeMember(
            householdId: householdId,
            memberId: member.id,
            ownerId: ref.read(requiredUserIdProvider),
          );
      _showMessage('Member removed.');
    } on Object catch (caught) {
      _showMessage(userFacingErrorMessage(caught));
    }
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.onRename,
    this.onResetPassword,
    this.onRemove,
  });

  final HouseholdMember member;
  final VoidCallback? onRename;
  final VoidCallback? onResetPassword;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final title = member.displayName ?? member.email ?? member.userId;
    return Card(
      child: ListTile(
        title: Text(title),
        subtitle: Text(
          [
            member.role,
            if ((member.email ?? '').isNotEmpty) member.email!,
          ].join(' · '),
        ),
        trailing: Wrap(
          children: [
            if (onRename != null)
              IconButton(
                tooltip: 'Rename',
                onPressed: onRename,
                icon: const Icon(Icons.edit_outlined),
              ),
            if (onResetPassword != null)
              IconButton(
                tooltip: 'Reset password',
                onPressed: onResetPassword,
                icon: const Icon(Icons.lock_reset),
              ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove',
                onPressed: onRemove,
                icon: const Icon(Icons.person_remove_outlined),
              ),
          ],
        ),
      ),
    );
  }
}
