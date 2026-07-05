import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/remote/supabase_client.dart';
import '../data/sync/remote_sync_service.dart';
import '../features/accounts/accounts_screen.dart';
import '../features/auth/auth_screen.dart';
import '../features/categories/categories_screen.dart';
import '../features/household/household_screen.dart';
import '../features/month_close/month_close_screen.dart';
import '../features/reports/dashboard_screen.dart';
import '../features/shopping/shopping_list_screen.dart';
import '../features/transactions/create_transaction_screen.dart';
import '../features/transactions/transactions_screen.dart';

/// App router for the Home app screens.
final appRouter = GoRouter(
  refreshListenable: authRefreshNotifier,
  redirect: (context, state) {
    if (!isSupabaseInitialized) {
      return null;
    }

    final session = Supabase.instance.client.auth.currentSession;
    final isAuthRoute = state.matchedLocation == '/auth';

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
