/// Maps internal exceptions to safe, user-visible messages.
///
/// Never surfaces raw stack traces, SQL, or provider payloads in the UI.
String userFacingErrorMessage(Object error) {
  final text = error.toString().toLowerCase();

  if (error is ArgumentError || error is FormatException) {
    return error is ArgumentError
        ? (error.message?.toString() ?? 'Invalid input.')
        : 'Invalid input.';
  }

  if (error is StateError) {
    final message = error.message;
    if (message.isNotEmpty && !_looksTechnical(message)) {
      return message;
    }
  }

  if (text.contains('invalid login credentials') ||
      text.contains('invalid_credentials')) {
    return 'Incorrect email or password.';
  }
  if (text.contains('email not confirmed')) {
    return 'Confirm your email before signing in.';
  }
  if (text.contains('user already registered')) {
    return 'An account with this email already exists.';
  }
  if (text.contains('timed out') || text.contains('timeout')) {
    return 'The server took too long to respond. Try again, or check that '
        'SUPABASE_URL uses your custom domain / proxy if *.supabase.co is blocked.';
  }
  if (text.contains('network') ||
      text.contains('socket') ||
      text.contains('failed host lookup') ||
      text.contains('clientexception') ||
      text.contains('connection')) {
    return 'Network error. Check your connection and try again. '
        'If you are in Myanmar, use a custom domain or Cloudflare proxy '
        'instead of *.supabase.co (see docs/supabase-custom-domain.md).';
  }
  if (text.contains('not configured or initialized') ||
      text.contains('initialization failed') ||
      text.contains('initialization timed out')) {
    return 'Cloud sync is unavailable right now. You can keep using local data '
        'if you already signed in, or try again when the network is reachable.';
  }
  if (text.contains('sign in is required')) {
    return 'Sign in is required.';
  }
  if (text.contains('month is closed') || text.contains('closed month')) {
    return 'That month is closed and cannot be edited.';
  }
  if (text.contains('only the household owner')) {
    return 'Only the household owner can do that.';
  }
  if (text.contains('only change transactions you added')) {
    return 'You can only change transactions you added.';
  }
  if (text.contains('membership could not be restored')) {
    return 'Could not restore your household membership. Check the connection and try again.';
  }
  if (text.contains('already owns a household')) {
    return 'This account already owns a household.';
  }
  if (text.contains('already a member of this household')) {
    return 'This email is already a member of this household.';
  }
  if (text.contains('password of at least 8 characters is required')) {
    return 'A password of at least 8 characters is required for this email.';
  }
  if (text.contains('owner is already in this household')) {
    return 'The household owner is already in this household.';
  }

  return 'Something went wrong. Please try again.';
}

bool _looksTechnical(String message) {
  final lower = message.toLowerCase();
  return lower.contains('exception') ||
      lower.contains('error:') ||
      lower.contains('postgrest') ||
      lower.contains('supabase') ||
      lower.contains('drift') ||
      lower.contains('sql');
}
