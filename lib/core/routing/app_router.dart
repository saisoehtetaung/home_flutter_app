import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

/// App router for the Home app screens.
final appRouter = GoRouter(
  refreshListenable: authRefreshNotifier,
  redirect: (context, state) {
    final isAuthRoute = state.matchedLocation == '/auth';

    // No live Supabase client: release stays on auth (shows offline / config UI).
    // Debug/profile may continue local-only without a session.
    if (!isSupabaseInitialized) {
      if (kReleaseMode) {
        return isAuthRoute ? null : '/auth';
      }
      return null;
    }

    Session? session;
    try {
      session = Supabase.instance.client.auth.currentSession;
    } on Object {
      // Client unexpectedly unusable after a failed recover — treat as signed out.
      session = null;
    }

    if (session == null && !isAuthRoute) {
      return '/auth';
    }
    if (session != null && isAuthRoute) {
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
