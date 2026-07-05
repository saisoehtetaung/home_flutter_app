import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/supabase_config.dart';

/// Supabase runtime configuration loaded from `--dart-define` values.
class AppSupabaseConfig {
  /// Creates Supabase configuration.
  const AppSupabaseConfig({required this.url, required this.publishableKey});

  /// Supabase project URL.
  final String url;

  /// Supabase publishable anon key.
  final String publishableKey;

  /// Returns true when both required config values are present.
  bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;

  /// Reads Supabase config from compile-time environment values.
  static const fromEnvironment = AppSupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  /// Resolves config from dart-define values or project defaults.
  static AppSupabaseConfig get resolved {
    if (fromEnvironment.isConfigured) {
      return fromEnvironment;
    }
    return const AppSupabaseConfig(
      url: AppSupabaseDefaults.url,
      publishableKey: AppSupabaseDefaults.publishableKey,
    );
  }
}

/// Initializes Supabase when the app has project credentials.
Future<void> initializeSupabaseIfConfigured([
  AppSupabaseConfig? config,
]) async {
  final resolvedConfig = config ?? AppSupabaseConfig.resolved;
  if (!resolvedConfig.isConfigured) {
    debugPrint('Supabase is not configured. Running local-only mode.');
    return;
  }

  await Supabase.initialize(
    url: resolvedConfig.url,
    publishableKey: resolvedConfig.publishableKey,
  );
}

/// Thin wrapper around Supabase APIs used by repositories and sync logic.
class AppSupabaseClient {
  /// Creates a Supabase wrapper.
  const AppSupabaseClient(this.config);

  /// Supabase configuration.
  final AppSupabaseConfig config;

  /// Returns true when Supabase can be used.
  bool get isConfigured => config.isConfigured;

  SupabaseClient get _client => Supabase.instance.client;

  /// Current authenticated user id, if signed in.
  String? get currentUserId {
    if (!isConfigured) {
      return null;
    }
    return _client.auth.currentUser?.id;
  }

  /// Watches auth state changes.
  Stream<AuthState> get authStateChanges {
    if (!isConfigured) {
      return const Stream<AuthState>.empty();
    }
    return _client.auth.onAuthStateChange;
  }

  /// Signs in with email and password.
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return _client.auth.signInWithPassword(email: email, password: password);
  }

  /// Creates a new Supabase account.
  Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) {
    return _client.auth.signUp(email: email, password: password);
  }

  /// Signs out the current user.
  Future<void> signOut() {
    return _client.auth.signOut();
  }

  /// Pushes a local sync payload to Supabase using upsert.
  Future<void> pushQueuePayload({
    required String tableName,
    required String payloadJson,
  }) async {
    if (!isConfigured) {
      return;
    }

    final payload = jsonDecode(payloadJson);
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('Sync payload must be a JSON object.');
    }

    await _client.from(tableName).upsert(payload);
  }

  /// Fetches rows from a table using equality filters.
  Future<List<Map<String, dynamic>>> fetchRows({
    required String tableName,
    required Map<String, Object?> filters,
  }) async {
    if (!isConfigured) {
      return const [];
    }

    var query = _client.from(tableName).select();
    for (final entry in filters.entries) {
      final value = entry.value;
      if (value == null) {
        continue;
      }
      query = query.eq(entry.key, value);
    }
    final rows = await query;
    return rows.cast<Map<String, dynamic>>();
  }

  /// Fetches rows where [column] is in [values].
  Future<List<Map<String, dynamic>>> fetchRowsIn({
    required String tableName,
    required String column,
    required List<String> values,
  }) async {
    if (!isConfigured || values.isEmpty) {
      return const [];
    }

    final rows = await _client.from(tableName).select().inFilter(column, values);
    return rows.cast<Map<String, dynamic>>();
  }

  /// Streams a single row by id.
  Stream<List<Map<String, dynamic>>> streamById({
    required String tableName,
    required String id,
  }) {
    if (!isConfigured) {
      return const Stream<List<Map<String, dynamic>>>.empty();
    }

    return _client
        .from(tableName)
        .stream(primaryKey: ['id'])
        .eq('id', id)
        .map((rows) => rows.cast<Map<String, dynamic>>());
  }

  /// Streams changes for a household-scoped table.
  Stream<List<Map<String, dynamic>>> streamHouseholdTable({
    required String tableName,
    required String householdId,
  }) {
    if (!isConfigured) {
      return const Stream<List<Map<String, dynamic>>>.empty();
    }

    return _client
        .from(tableName)
        .stream(primaryKey: ['id'])
        .eq('household_id', householdId)
        .map((rows) => rows.cast<Map<String, dynamic>>());
  }
}

/// Provides Supabase configuration.
final supabaseConfigProvider = Provider<AppSupabaseConfig>((ref) {
  return AppSupabaseConfig.resolved;
});

/// Provides the app Supabase wrapper.
final appSupabaseClientProvider = Provider<AppSupabaseClient>((ref) {
  return AppSupabaseClient(ref.watch(supabaseConfigProvider));
});
