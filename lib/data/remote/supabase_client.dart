import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/supabase_config.dart';
import '../local/local_session_store.dart';
import 'resilient_http_client.dart';

/// Outcome of the last [initializeSupabaseIfConfigured] call.
enum SupabaseInitStatus {
  /// Credentials are missing (debug/profile may still run local-only).
  notConfigured,

  /// [Supabase.initialize] completed and the client is usable.
  ready,

  /// Initialization failed (timeout, network, invalid config).
  failed,
}

/// Whether [Supabase.initialize] completed successfully in this app session.
///
/// Do not use [Supabase.instance.isInitialized]; accessing [Supabase.instance]
/// throws before initialization.
bool isSupabaseInitialized = false;

/// Last initialization outcome for UI / routing decisions.
SupabaseInitStatus supabaseInitStatus = SupabaseInitStatus.notConfigured;

/// Last init failure message (safe for logs; UI should map via userFacingError).
String? supabaseInitError;

/// Supabase runtime configuration loaded from `--dart-define` values.
class AppSupabaseConfig {
  /// Creates Supabase configuration.
  const AppSupabaseConfig({required this.url, required this.publishableKey});

  /// Supabase project / custom-domain / reverse-proxy URL.
  final String url;

  /// Supabase publishable anon key.
  final String publishableKey;

  /// Returns true when both required config values are present.
  bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;

  /// True when [url] still points at the default Supabase host.
  ///
  /// Prefer a custom domain or Cloudflare Worker URL in regions that block
  /// `*.supabase.co` (see `docs/supabase-custom-domain.md`).
  bool get usesDefaultSupabaseHost {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host.endsWith('.supabase.co');
  }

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
///
/// Uses a resilient HTTP client (timeouts + limited retries) and a stable
/// SharedPreferences session key. Failures are captured in
/// [supabaseInitStatus] so the UI can show an offline / misconfig state
/// instead of hanging on a white screen.
Future<void> initializeSupabaseIfConfigured([AppSupabaseConfig? config]) async {
  final resolvedConfig = config ?? AppSupabaseConfig.resolved;
  supabaseInitError = null;

  if (!resolvedConfig.isConfigured) {
    supabaseInitStatus = SupabaseInitStatus.notConfigured;
    isSupabaseInitialized = false;
    if (kReleaseMode) {
      debugPrint(
        'Supabase is not configured. Release builds require '
        '--dart-define-from-file=config/supabase.env.json.',
      );
      return;
    }
    debugPrint('Supabase is not configured. Running local-only debug mode.');
    return;
  }

  if (resolvedConfig.usesDefaultSupabaseHost) {
    debugPrint(
      'WARNING: SUPABASE_URL uses *.supabase.co. In regions that block '
      'this host (e.g. Myanmar), set SUPABASE_URL to your custom domain or '
      'Cloudflare Worker proxy URL. See docs/supabase-custom-domain.md.',
    );
  }

  try {
    await Supabase.initialize(
      url: resolvedConfig.url,
      publishableKey: resolvedConfig.publishableKey,
      httpClient: ResilientHttpClient(
        timeout: AppSupabaseNetworkOptions.requestTimeout,
        maxRetries: AppSupabaseNetworkOptions.maxRetries,
      ),
      realtimeClientOptions: const RealtimeClientOptions(
        timeout: AppSupabaseNetworkOptions.realtimeTimeout,
      ),
      storageOptions: const StorageClientOptions(
        retryAttempts: AppSupabaseNetworkOptions.storageRetryAttempts,
      ),
      authOptions: FlutterAuthClientOptions(
        autoRefreshToken: true,
        localStorage: SharedPreferencesLocalStorage(
          persistSessionKey: AppSupabaseNetworkOptions.authPersistSessionKey,
        ),
      ),
    ).timeout(AppSupabaseNetworkOptions.initializeTimeout);

    isSupabaseInitialized = true;
    supabaseInitStatus = SupabaseInitStatus.ready;
  } on TimeoutException catch (error, stackTrace) {
    _markInitFailed('Supabase initialization timed out.', error, stackTrace);
  } on Object catch (error, stackTrace) {
    _markInitFailed(
      'Supabase initialization failed: ${error.runtimeType}',
      error,
      stackTrace,
    );
  }
}

void _markInitFailed(String message, Object error, StackTrace stackTrace) {
  isSupabaseInitialized = false;
  supabaseInitStatus = SupabaseInitStatus.failed;
  supabaseInitError = message;
  assert(() {
    debugPrint('$message ($error)\n$stackTrace');
    return true;
  }());
}

/// Thin wrapper around Supabase APIs used by repositories and sync logic.
class AppSupabaseClient {
  /// Creates a Supabase wrapper.
  const AppSupabaseClient(this.config);

  /// Supabase configuration.
  final AppSupabaseConfig config;

  /// Returns true when Supabase credentials are present at build time.
  bool get isConfigured => config.isConfigured;

  /// Returns true when Supabase was initialized and can be used.
  bool get isAvailable => config.isConfigured && isSupabaseInitialized;

  SupabaseClient get _client => Supabase.instance.client;

  /// Current authenticated user id, if signed in.
  String? get currentUserId {
    if (!isAvailable) {
      return null;
    }
    return _client.auth.currentUser?.id;
  }

  /// Current authenticated email, if signed in.
  String? get currentUserEmail {
    if (!isAvailable) {
      return null;
    }
    return _client.auth.currentUser?.email;
  }

  /// Current session from local storage / memory, if any.
  Session? get currentSession {
    if (!isAvailable) {
      return null;
    }
    return _client.auth.currentSession;
  }

  /// Watches auth state changes.
  Stream<AuthState> get authStateChanges {
    if (!isAvailable) {
      return const Stream<AuthState>.empty();
    }
    return _client.auth.onAuthStateChange;
  }

  /// Signs in with email and password.
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    if (!isAvailable) {
      throw StateError('Supabase is not configured or initialized.');
    }
    final response = await _withRetry(
      () => _client.auth.signInWithPassword(email: email, password: password),
    );
    final userId = response.user?.id ?? response.session?.user.id;
    if (userId != null) {
      await LocalSessionStore.saveUserId(userId);
    }
    return response;
  }

  /// Creates a new Supabase account.
  Future<AuthResponse> signUp({
    required String email,
    required String password,
  }) async {
    if (!isAvailable) {
      throw StateError('Supabase is not configured or initialized.');
    }
    final response = await _withRetry(
      () => _client.auth.signUp(email: email, password: password),
    );
    if (response.session != null) {
      final userId = response.user?.id ?? response.session?.user.id;
      if (userId != null) {
        await LocalSessionStore.saveUserId(userId);
      }
      return response;
    }
    // Confirm email may leave sign-up without a session. Sign in immediately
    // so the owner lands in the app when the project allows it.
    return signIn(email: email, password: password);
  }

  /// Signs out the current user and clears offline unlock.
  Future<void> signOut() async {
    await LocalSessionStore.clear();
    if (!isAvailable) {
      return;
    }
    try {
      // Local scope clears the stored session without needing the network.
      await _client.auth.signOut(scope: SignOutScope.local);
    } on Object catch (error) {
      assert(() {
        debugPrint('Sign out error ignored: $error');
        return true;
      }());
    }
  }

  /// Retries [Supabase.initialize] when credentials exist but init failed.
  Future<void> retryInitialize() async {
    if (!config.isConfigured || isSupabaseInitialized) {
      return;
    }
    await initializeSupabaseIfConfigured(config);
  }

  /// Invokes an owner-only household member admin action.
  Future<Map<String, dynamic>> invokeHouseholdMemberAdmin(
    Map<String, dynamic> body,
  ) async {
    if (!isAvailable) {
      throw StateError('Supabase is not configured or initialized.');
    }

    late final FunctionResponse response;
    try {
      response = await _withRetry(
        () => _client.functions.invoke('household-member-admin', body: body),
      );
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map && details['error'] is String) {
        throw StateError(details['error'] as String);
      }
      throw StateError('Unable to manage household members.');
    }
    final data = response.data;
    if (data is Map<String, dynamic>) {
      if (data['error'] is String) {
        throw StateError(data['error'] as String);
      }
      return data;
    }
    if (data is Map) {
      final mapped = data.cast<String, dynamic>();
      if (mapped['error'] is String) {
        throw StateError(mapped['error'] as String);
      }
      return mapped;
    }
    throw StateError('Unable to manage household members.');
  }

  /// Pushes a local sync payload to Supabase using upsert.
  Future<void> pushQueuePayload({
    required String tableName,
    required String payloadJson,
  }) async {
    if (!isAvailable) {
      throw StateError('Supabase is not configured or initialized.');
    }

    final payload = jsonDecode(payloadJson);
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('Sync payload must be a JSON object.');
    }

    await _withRetry(() => _client.from(tableName).upsert(payload));
  }

  /// Fetches rows from a table using equality filters.
  Future<List<Map<String, dynamic>>> fetchRows({
    required String tableName,
    required Map<String, Object?> filters,
  }) async {
    if (!isAvailable) {
      return const [];
    }

    return _withRetry(() async {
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
    });
  }

  /// Fetches rows where [column] is in [values].
  Future<List<Map<String, dynamic>>> fetchRowsIn({
    required String tableName,
    required String column,
    required List<String> values,
  }) async {
    if (!isAvailable || values.isEmpty) {
      return const [];
    }

    return _withRetry(() async {
      final rows = await _client
          .from(tableName)
          .select()
          .inFilter(column, values);
      return rows.cast<Map<String, dynamic>>();
    });
  }

  /// Streams a single row by id.
  Stream<List<Map<String, dynamic>>> streamById({
    required String tableName,
    required String id,
  }) {
    if (!isAvailable) {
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
    if (!isAvailable) {
      return const Stream<List<Map<String, dynamic>>>.empty();
    }

    return _client
        .from(tableName)
        .stream(primaryKey: ['id'])
        .eq('household_id', householdId)
        .map((rows) => rows.cast<Map<String, dynamic>>());
  }

  Future<T> _withRetry<T>(Future<T> Function() action) async {
    // Keep attempts low so offline / blocked hosts fail fast.
    const maxAttempts = 2;
    Object? lastError;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        return await action();
      } on Object catch (error) {
        lastError = error;
        if (attempt == maxAttempts - 1 || !_isTransientNetworkError(error)) {
          rethrow;
        }
        await Future<void>.delayed(
          Duration(milliseconds: 250 * (1 << attempt)),
        );
      }
    }
    throw lastError!;
  }
}

bool _isTransientNetworkError(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('timeout') ||
      text.contains('timed out') ||
      text.contains('socket') ||
      text.contains('network') ||
      text.contains('connection') ||
      text.contains('failed host lookup') ||
      text.contains('clientexception');
}

/// Provides Supabase configuration.
final supabaseConfigProvider = Provider<AppSupabaseConfig>((ref) {
  return AppSupabaseConfig.resolved;
});

/// Provides the app Supabase wrapper.
final appSupabaseClientProvider = Provider<AppSupabaseClient>((ref) {
  return AppSupabaseClient(ref.watch(supabaseConfigProvider));
});

/// Exposes whether Supabase init succeeded for UI banners / auth messaging.
final supabaseInitStatusProvider = Provider<SupabaseInitStatus>((ref) {
  return supabaseInitStatus;
});
