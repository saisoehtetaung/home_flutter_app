/// Default Supabase project configuration for the Home app.
///
/// Values can be overridden at build time with
/// `--dart-define-from-file=config/supabase.env.json`.
///
/// In regions where `*.supabase.co` is blocked (e.g. Myanmar), set
/// [url] to a custom domain or Cloudflare Worker reverse-proxy URL such as
/// `https://api.yourdomain.com` — not the default `*.supabase.co` host.
/// See `docs/supabase-custom-domain.md`.
class AppSupabaseDefaults {
  AppSupabaseDefaults._();

  /// Supabase API URL (project URL, custom domain, or reverse-proxy URL).
  /// Leave empty and use [config/supabase.env.json] instead.
  static const url = '';

  /// Supabase publishable key. Leave empty and use [config/supabase.env.json].
  static const publishableKey = '';
}

/// Network resilience knobs for Supabase HTTP / realtime traffic.
abstract final class AppSupabaseNetworkOptions {
  AppSupabaseNetworkOptions._();

  /// Per-request HTTP timeout for Auth / PostgREST / Storage / Functions.
  static const requestTimeout = Duration(seconds: 12);

  /// Extra GET/HEAD retries after a transient failure.
  static const maxRetries = 1;

  /// Hard ceiling for [Supabase.initialize] so startup never hangs.
  static const initializeTimeout = Duration(seconds: 20);

  /// Realtime push timeout.
  static const realtimeTimeout = Duration(seconds: 12);

  /// Storage upload retry attempts.
  static const storageRetryAttempts = 3;

  /// Stable SharedPreferences key so changing the API host (proxy URL) does
  /// not invalidate an existing local session.
  static const authPersistSessionKey = 'sb-home-auth-token';
}
