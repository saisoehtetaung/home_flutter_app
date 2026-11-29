import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/remote/supabase_client.dart';

/// Synthetic local-only user id used in debug/profile when Supabase is unset.
const localDevUserId = 'local-user';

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

/// Returns true when the user may use the app (session or allowed local-dev).
final isAuthenticatedProvider = Provider<bool>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  if (!remote.isConfigured) {
    // Release builds require Supabase; local-only is debug/profile only.
    return !kReleaseMode;
  }
  if (!remote.isAvailable) {
    return false;
  }
  final authState = ref.watch(authStateProvider);
  return authState.maybeWhen(
    data: (state) => state.session != null,
    orElse: () => remote.currentUserId != null,
  );
});

/// Returns the active user id or throws when auth is required.
final requiredUserIdProvider = Provider<String>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  if (!remote.isConfigured) {
    if (kReleaseMode) {
      throw StateError('Sign in is required.');
    }
    return localDevUserId;
  }
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) {
    throw StateError('Sign in is required.');
  }
  return userId;
});
