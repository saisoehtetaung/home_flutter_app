import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/local/local_session_store.dart';
import '../../../data/remote/supabase_client.dart';

/// Synthetic local-only user id used in debug/profile when Supabase is unset.
const localDevUserId = 'local-user';

/// Watches Supabase auth state changes.
final authStateProvider = StreamProvider<AuthState>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  return remote.authStateChanges;
});

/// Returns the signed-in user id from Supabase, or the cached offline user id.
final currentUserIdProvider = Provider<String?>((ref) {
  final remote = ref.watch(appSupabaseClientProvider);
  ref.watch(authStateProvider);

  final liveId = remote.currentUserId;
  if (liveId != null) {
    return liveId;
  }

  if (LocalSessionStore.hasOfflineUser) {
    return LocalSessionStore.cachedUserId;
  }

  if (!remote.isConfigured &&
      !kReleaseMode &&
      !LocalSessionStore.signedOutThisSession) {
    return localDevUserId;
  }
  return null;
});

/// Returns true when the user may use the app (live session, offline cache,
/// or allowed local-dev).
final isAuthenticatedProvider = Provider<bool>((ref) {
  return ref.watch(currentUserIdProvider) != null;
});

/// Returns the active user id or throws when auth is required.
final requiredUserIdProvider = Provider<String>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId != null) {
    return userId;
  }
  throw StateError('Sign in is required.');
});
