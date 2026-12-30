/// Basic auth and form validators used by presentation screens.
abstract final class AppValidators {
  AppValidators._();

  static final RegExp _emailPattern = RegExp(
    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
  );

  /// Returns an error message when [email] is invalid, otherwise null.
  static String? email(String? email) {
    final value = email?.trim() ?? '';
    if (value.isEmpty) {
      return 'Email is required.';
    }
    if (!_emailPattern.hasMatch(value)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  /// Returns an error message when [password] is too weak, otherwise null.
  static String? password(String? password, {bool forSignUp = false}) {
    final value = password ?? '';
    if (value.isEmpty) {
      return 'Password is required.';
    }
    if (forSignUp && value.length < 8) {
      return 'Password must be at least 8 characters.';
    }
    if (!forSignUp && value.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    return null;
  }

  /// Returns an error message when [name] is blank, otherwise null.
  static String? requiredName(String? name, {String label = 'Name'}) {
    final value = name?.trim() ?? '';
    if (value.isEmpty) {
      return '$label is required.';
    }
    if (value.length > 80) {
      return '$label is too long.';
    }
    return null;
  }
}
