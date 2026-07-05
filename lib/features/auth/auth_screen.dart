import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_scaffold.dart';
import '../../data/remote/supabase_client.dart';

/// Screen for Supabase email/password authentication.
class AuthScreen extends ConsumerStatefulWidget {
  /// Creates the auth screen.
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(appSupabaseClientProvider);

    return FinanceAppScaffold(
      title: 'Sign In',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            Text(
              'Welcome to Home',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Sign in to sync your household finance data in realtime across devices.',
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              controller: _passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: remote.isConfigured ? () => _signIn(context) : null,
              child: const Text('Sign In'),
            ),
            OutlinedButton(
              onPressed: remote.isConfigured ? () => _signUp(context) : null,
              child: const Text('Sign Up'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _signIn(BuildContext context) async {
    await _runAuthAction(
      context,
      () => ref
          .read(appSupabaseClientProvider)
          .signIn(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          ),
      'Signed in.',
      navigateHome: true,
    );
  }

  Future<void> _signUp(BuildContext context) async {
    await _runAuthAction(
      context,
      () => ref
          .read(appSupabaseClientProvider)
          .signUp(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          ),
      'Account created. Check email confirmation if required.',
      navigateHome: true,
    );
  }

  Future<void> _runAuthAction(
    BuildContext context,
    Future<Object?> Function() action,
    String successMessage, {
    required bool navigateHome,
  }) async {
    try {
      await action();
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(successMessage)),
      );
      if (navigateHome) {
        context.go('/');
      }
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
