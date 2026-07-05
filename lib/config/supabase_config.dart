/// Default Supabase project configuration for the Home app.
///
/// Values can be overridden at build time with
/// `--dart-define-from-file=config/supabase.env.json`.
class AppSupabaseDefaults {
  AppSupabaseDefaults._();

  /// Supabase project URL. Leave empty and use [config/supabase.env.json] instead.
  static const url = '';

  /// Supabase publishable key. Leave empty and use [config/supabase.env.json].
  static const publishableKey = '';
}
