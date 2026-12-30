import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/local/local_session_store.dart';
import '../../data/remote/supabase_client.dart';
import '../../data/sync/remote_sync_service.dart';
import '../../features/accounts/presentation/accounts_screen.dart';
import '../../features/auth/presentation/auth_screen.dart';
import '../../features/categories/presentation/categories_screen.dart';
import '../../features/dashboard/presentation/dashboard_screen.dart';
import '../../features/household/presentation/household_screen.dart';
import '../../features/month_close/presentation/month_close_screen.dart';
import '../../features/shopping/presentation/shopping_list_screen.dart';
import '../../features/transactions/presentation/create_transaction_screen.dart';
import '../../features/transactions/presentation/transactions_screen.dart';

bool _hasUsableIdentity() {
  if (LocalSessionStore.hasOfflineUser) {
    return true;
  }
  if (!isSupabaseInitialized) {
    // Debug/profile may run fully local-only without a prior sign-in, unless
    // the user explicitly signed out.
    return !kReleaseMode && !LocalSessionStore.signedOutThisSession;
  }
  try {
    return Supabase.instance.client.auth.currentSession != null ||
        Supabase.instance.client.auth.currentUser != null;
  } on Object {
    return false;
  }
}

/// App router for the Home app screens.
final appRouter = GoRouter(
  refreshListenable: authRefreshNotifier,
  redirect: (context, state) {
    final isAuthRoute = state.matchedLocation == '/auth';
    final signedIn = _hasUsableIdentity();

    if (!signedIn && !isAuthRoute) {
      return '/auth';
    }
    if (signedIn && isAuthRoute) {
      return '/';
    }
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const DashboardScreen()),
    GoRoute(path: '/auth', builder: (context, state) => const AuthScreen()),
    GoRoute(
      path: '/household',
      builder: (context, state) => const HouseholdScreen(),
    ),
    GoRoute(
      path: '/accounts',
      builder: (context, state) => const AccountsScreen(),
    ),
    GoRoute(
      path: '/categories',
      builder: (context, state) => const CategoriesScreen(),
    ),
    GoRoute(
      path: '/transactions',
      builder: (context, state) => const TransactionsScreen(),
      routes: [
        GoRoute(
          path: 'create',
          builder: (context, state) => const CreateTransactionScreen(),
        ),
      ],
    ),
    GoRoute(
      path: '/shopping',
      builder: (context, state) => const ShoppingListScreen(),
    ),
    GoRoute(
      path: '/month-close',
      builder: (context, state) => const MonthCloseScreen(),
    ),
  ],
);
