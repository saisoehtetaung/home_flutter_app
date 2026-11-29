import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/routing/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/local/local_session_store.dart';
import 'data/remote/supabase_client.dart';
import 'data/sync/remote_sync_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Restore offline unlock + migrate legacy auth keys before routing runs.
  await LocalSessionStore.hydrate();

  // Never block the first frame forever: init has its own timeout and catches
  // network failures so the app can still open with local / offline UI.
  await initializeSupabaseIfConfigured();
  authRefreshNotifier.attachIfReady();

  // Prefer live session user id when init restored one from SharedPreferences.
  if (isSupabaseInitialized) {
    final liveId = Supabase.instance.client.auth.currentUser?.id;
    if (liveId != null) {
      await LocalSessionStore.saveUserId(liveId);
    }
  }

  if (kDebugMode && supabaseInitStatus == SupabaseInitStatus.failed) {
    debugPrint(
      'Starting with Supabase unavailable (${supabaseInitError ?? 'unknown'}). '
      'Offline user=${LocalSessionStore.cachedUserId ?? 'none'}.',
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
