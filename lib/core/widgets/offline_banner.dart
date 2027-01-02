import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/remote/supabase_client.dart';

/// Watches device connectivity for offline UI.
final connectivityResultsProvider = StreamProvider<List<ConnectivityResult>>((
  ref,
) async* {
  final connectivity = Connectivity();
  yield await connectivity.checkConnectivity();
  yield* connectivity.onConnectivityChanged;
});

/// Compact banner when the device is offline or Supabase init failed.
class OfflineBanner extends ConsumerWidget {
  /// Creates an offline / sync-unavailable banner.
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connectivity = ref.watch(connectivityResultsProvider);
    final initStatus = ref.watch(supabaseInitStatusProvider);
    final offline = connectivity.maybeWhen(
      data: (results) =>
          results.isEmpty || results.contains(ConnectivityResult.none),
      orElse: () => false,
    );

    String? message;
    if (offline) {
      message = 'You are offline. Showing local data; sync will resume later.';
    } else if (initStatus == SupabaseInitStatus.failed) {
      message =
          'Cloud sync unavailable. Local data still works. Check your proxy URL if *.supabase.co is blocked.';
    }

    if (message == null) {
      return const SizedBox.shrink();
    }

    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.cloud_off,
                size: 18,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
