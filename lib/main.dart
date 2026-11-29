import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/remote/supabase_client.dart';
import 'data/sync/remote_sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Never block the first frame forever: init has its own timeout and catches
  // network failures so the app can still open with local / offline UI.
  await initializeSupabaseIfConfigured();
  authRefreshNotifier.attachIfReady();

  if (kDebugMode && supabaseInitStatus == SupabaseInitStatus.failed) {
    debugPrint(
      'Starting with Supabase unavailable (${supabaseInitError ?? 'unknown'}). '
      'Local cached data remains usable when a session exists.',
    );
  }

  runApp(const ProviderScope(child: HomeApp()));
}

/// Root widget for the Home app.
class HomeApp extends StatelessWidget {
  /// Creates the root Home app widget.
  const HomeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Home',
      debugShowCheckedModeBanner: false,
      routerConfig: appRouter,
      theme: AppTheme.light,
    );
  }
}
