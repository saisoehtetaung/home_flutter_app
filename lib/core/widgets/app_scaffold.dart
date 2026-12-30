import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/remote/supabase_client.dart';
import '../../data/sync/remote_sync_service.dart';
import '../../features/auth/providers/auth_providers.dart';
import 'offline_banner.dart';

/// Shared scaffold with Home app navigation.
class FinanceAppScaffold extends ConsumerWidget {
  /// Creates a shared app scaffold.
  const FinanceAppScaffold({
    required this.title,
    required this.child,
    this.floatingActionButton,
    this.showDrawer = true,
    super.key,
  });

  /// Page title.
  final String title;

  /// Page body.
  final Widget child;

  /// Optional floating action button.
  final Widget? floatingActionButton;

  /// Whether to show the navigation drawer.
  final bool showDrawer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(appSupabaseClientProvider);
    final canSignOut = ref.watch(isAuthenticatedProvider);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      drawer: showDrawer
          ? Drawer(
              child: SafeArea(
                child: ListView(
                  children: [
                    const ListTile(
                      title: Text('Home'),
                      subtitle: Text('Shared household finance'),
                    ),
                    const _NavTile(label: 'Dashboard', route: '/'),
                    const _NavTile(label: 'Transactions', route: '/transactions'),
                    const _NavTile(label: 'Shopping List', route: '/shopping'),
                    const _NavTile(label: 'Accounts', route: '/accounts'),
                    const _NavTile(label: 'Categories', route: '/categories'),
                    const _NavTile(label: 'Month Close', route: '/month-close'),
                    const _NavTile(label: 'Household', route: '/household'),
                    if (canSignOut)
                      ListTile(
                        leading: const Icon(Icons.logout),
                        title: const Text('Sign Out'),
                        onTap: () async {
                          final router = GoRouter.of(context);
                          Navigator.of(context).pop();
                          try {
                            await remote.signOut();
                          } on Object {
                            // Local state is already cleared; still leave.
                          }
                          router.go('/auth');
                          authRefreshNotifier.refresh();
                        },
                      ),
                  ],
                ),
              ),
            )
          : null,
      floatingActionButton: floatingActionButton,
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({required this.label, required this.route});

  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      onTap: () {
        Navigator.of(context).pop();
        if (route == '/') {
          context.go('/');
          return;
        }
        context.push(route);
      },
    );
  }
}
