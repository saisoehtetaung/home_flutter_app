import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/remote/supabase_client.dart';

/// Shared scaffold with Home app navigation.
class FinanceAppScaffold extends ConsumerWidget {
  /// Creates a shared app scaffold.
  const FinanceAppScaffold({
    required this.title,
    required this.child,
    this.floatingActionButton,
    super.key,
  });

  /// Page title.
  final String title;

  /// Page body.
  final Widget child;

  /// Optional floating action button.
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remote = ref.watch(appSupabaseClientProvider);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              const ListTile(
                title: Text('Home'),
                subtitle: Text('Shared household finance'),
              ),
              _NavTile(label: 'Dashboard', route: '/'),
              _NavTile(label: 'Transactions', route: '/transactions'),
              _NavTile(label: 'Shopping List', route: '/shopping'),
              _NavTile(label: 'Accounts', route: '/accounts'),
              _NavTile(label: 'Categories', route: '/categories'),
              _NavTile(label: 'Month Close', route: '/month-close'),
              _NavTile(label: 'Household', route: '/household'),
              if (remote.isConfigured)
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text('Sign Out'),
                  onTap: () async {
                    Navigator.of(context).pop();
                    await remote.signOut();
                    if (context.mounted) {
                      context.go('/auth');
                    }
                  },
                ),
            ],
          ),
        ),
      ),
      floatingActionButton: floatingActionButton,
      body: child,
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
