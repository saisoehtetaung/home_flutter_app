import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/remote/supabase_client.dart';

/// Watches Supabase auth state changes.
final authStateProvider = StreamProvider<AuthState>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  return remote.authStateChanges;
});

/// Returns the signed-in Supabase user id when available.
final currentUserIdProvider = Provider<String?>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  ref.watch(authStateProvider);
  return remote.currentUserId;
});

/// Returns true when Supabase auth has an active session.
final isAuthenticatedProvider = Provider<bool>((ref) {
  if (!ref.watch(appSupabaseClientProvider).isConfigured) {
    return true;
  }
  final authState = ref.watch(authStateProvider);
  return authState.maybeWhen(
    data: (state) => state.session != null,
    orElse: () {
      if (!Supabase.instance.isInitialized) {
        return false;
      }
      return Supabase.instance.client.auth.currentSession != null;
    },
  );
});

/// Returns the active user id or throws when auth is required.
final requiredUserIdProvider = Provider<String>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  if (!remote.isConfigured) {
    return 'local-user';
  }
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) {
    throw StateError('Sign in is required.');
  }
  return userId;
});
