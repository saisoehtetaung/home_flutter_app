import 'package:flutter/material.dart';

/// Shared Material 3 theme for the Home app.
abstract final class AppTheme {
  AppTheme._();

  /// Default light theme.
  static ThemeData get light {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
      useMaterial3: true,
    );
  }
}
