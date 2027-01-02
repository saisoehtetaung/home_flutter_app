import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/local/local_session_store.dart';
import '../../../data/remote/supabase_client.dart';
import '../../../data/sync/remote_sync_service.dart';
import '../providers/auth_providers.dart';

/// Screen for Supabase email/password authentication.
class AuthScreen extends ConsumerStatefulWidget {
  /// Creates the auth screen.
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  var _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(appSupabaseClientProvider);
    final initStatus = ref.watch(supabaseInitStatusProvider);
    final canAuth = remote.isAvailable;
    final statusMessage = _statusMessage(remote, initStatus);

    return FinanceAppScaffold(
      title: 'Sign In',
      showDrawer: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              Text(
                'Welcome to Home',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              Text(statusMessage),
              if (initStatus == SupabaseInitStatus.failed) ...[
                const SizedBox(height: 12),
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Cloud sync could not start (timeout or network). '
                      'If *.supabase.co is blocked on your ISP, set SUPABASE_URL '
                      'to your Cloudflare proxy / custom domain and rebuild. '
                      'See docs/supabase-custom-domain.md.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                enabled: !_isSubmitting,
                decoration: const InputDecoration(labelText: 'Email'),
                validator: AppValidators.email,
              ),
              TextFormField(
                controller: _passwordController,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                enabled: !_isSubmitting,
                decoration: const InputDecoration(labelText: 'Password'),
                validator: (value) => AppValidators.password(value),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _isSubmitting ? null : () => _signIn(context),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Sign In'),
              ),
              OutlinedButton(
                onPressed: _isSubmitting ? null : () => _signUp(context),
                child: const Text('Sign Up as household owner'),
              ),
              if (LocalSessionStore.hasOfflineUser) ...[
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: () {
                    LocalSessionStore.allowLocalOnly();
                    ref.invalidate(currentUserIdProvider);
                    authRefreshNotifier.refresh();
                    context.go('/');
                  },
                  child: const Text('Continue offline with local data'),
                ),
              ] else if (!canAuth && !kReleaseMode) ...[
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: () {
                    LocalSessionStore.allowLocalOnly();
                    ref.invalidate(currentUserIdProvider);
                    authRefreshNotifier.refresh();
                    context.go('/');
                  },
                  child: const Text('Continue in local-only mode'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _statusMessage(AppSupabaseClient remote, SupabaseInitStatus status) {
    if (remote.isAvailable) {
      return 'Sign in with the email and password for your household account. '
          'New household owners can create an account with Sign Up.';
    }
    switch (status) {
      case SupabaseInitStatus.failed:
        return 'Unable to reach the sync server. Check your connection or custom domain proxy, then restart the app.';
      case SupabaseInitStatus.notConfigured:
        return kReleaseMode
            ? 'This build is missing Supabase configuration. Rebuild with config/supabase.env.json.'
            : 'Supabase is not configured. Local-only debug mode is available without sign-in.';
      case SupabaseInitStatus.ready:
        return 'Sign in with the email and password for your household account. '
            'New household owners can create an account with Sign Up.';
    }
  }

  Future<void> _signIn(BuildContext context) async {
    await _runAuthAction(
      context,
      forSignUp: false,
      action: () => ref
          .read(appSupabaseClientProvider)
          .signIn(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          ),
      successMessage: 'Signed in.',
    );
  }

  Future<void> _signUp(BuildContext context) async {
    await _runAuthAction(
      context,
      forSignUp: true,
      action: () => ref
          .read(appSupabaseClientProvider)
          .signUp(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          ),
      successMessage: 'Signed in.',
    );
  }

  Future<void> _runAuthAction(
    BuildContext context, {
    required bool forSignUp,
    required Future<Object?> Function() action,
    required String successMessage,
  }) async {
    final passwordError = AppValidators.password(
      _passwordController.text,
      forSignUp: forSignUp,
    );
    if (!_formKey.currentState!.validate() || passwordError != null) {
      if (passwordError != null && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(passwordError)));
      }
      return;
    }

    final remote = ref.read(appSupabaseClientProvider);
    if (!remote.isConfigured) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Supabase is not configured. Create config/supabase.env.json '
              'and run with --dart-define-from-file=config/supabase.env.json.',
            ),
          ),
        );
      }
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      if (!remote.isAvailable) {
        await remote.retryInitialize();
        authRefreshNotifier.attachIfReady();
        if (!remote.isAvailable) {
          throw StateError('Unable to reach the sync server.');
        }
      }
      await action();
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
      context.go('/');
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
