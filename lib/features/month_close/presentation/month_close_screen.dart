import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/user_facing_error.dart';
import '../../../core/widgets/app_scaffold.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../../domain/money_formatter.dart';
import '../../auth/providers/auth_providers.dart';
import '../../session/providers/session_providers.dart';
import '../providers/month_close_providers.dart';

/// Screen for previewing and closing open months through a selected month.
class MonthCloseScreen extends ConsumerWidget {
  /// Creates the month close screen.
  const MonthCloseScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final throughMonth = ref.watch(monthCloseThroughMonthProvider);
    final previewValue = ref.watch(monthCloseRangePreviewProvider);
    final isOwnerValue = ref.watch(isHouseholdOwnerProvider);

    return FinanceAppScaffold(
      title: 'Month Close',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: isOwnerValue.maybeWhen(
          data: (isOwner) {
            if (!isOwner) {
              return const Center(
                child: Text('Only the household owner can close months.'),
              );
            }
            return ListView(
              children: [
                Text(
                  'Close Open Months',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                const Text(
                  'All open months from the last close through your selected month '
                  'will be recalculated and closed in one step.',
                ),
                const SizedBox(height: 24),
                previewValue.when(
                  data: (preview) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last closed: ${preview.lastClosedMonth ?? 'Never closed'}',
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => ref
                                .read(monthCloseThroughMonthProvider.notifier)
                                .shiftMonth(-1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Expanded(
                            child: Text(
                              'Close through: $throughMonth',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            onPressed: () => ref
                                .read(monthCloseThroughMonthProvider.notifier)
                                .shiftMonth(1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (preview.hasMonthsToClose)
                        Text(
                          'Will close: ${preview.startMonth} → ${preview.throughMonth} '
                          '(${preview.monthsToClose.length} month'
                          '${preview.monthsToClose.length == 1 ? '' : 's'})',
                        )
                      else
                        Text(
                          'Nothing to close through $throughMonth.',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      const SizedBox(height: 24),
                      if (preview.throughMonthBalances.isNotEmpty) ...[
                        Text(
                          'Closing balances for ${preview.throughMonth}',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        for (final balance in preview.throughMonthBalances)
                          ListTile(
                            title: Text(balance.accountId),
                            subtitle: Text(
                              'Opening ${formatMoney(balance.openingBalanceMinor)}',
                            ),
                            trailing: Text(
                              formatMoney(balance.closingBalanceMinor),
                            ),
                          ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        icon: const Icon(Icons.lock),
                        label: const Text('Close Open Months'),
                        onPressed: preview.hasMonthsToClose
                            ? () => _confirmAndClose(context, ref, preview)
                            : null,
                      ),
                    ],
                  ),
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (error, stackTrace) =>
                      Text(userFacingErrorMessage(error)),
                ),
              ],
            );
          },
          orElse: () => const Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }

  Future<void> _confirmAndClose(
    BuildContext context,
    WidgetRef ref,
    MonthCloseRangePreview preview,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Close open months?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This will close ${preview.monthsToClose.length} month'
              '${preview.monthsToClose.length == 1 ? '' : 's'}:',
            ),
            const SizedBox(height: 8),
            for (final month in preview.monthsToClose) Text('• $month'),
            const SizedBox(height: 12),
            const Text(
              'Closed months become read-only and balances carry forward.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Close'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      final throughMonth = ref.read(monthCloseThroughMonthProvider);
      final result = await ref
          .read(financeRepositoryProvider)
          .closeOpenMonthsThrough(
            householdId: householdId,
            throughMonth: throughMonth,
            userId: ref.read(requiredUserIdProvider),
          );
      if (!context.mounted) {
        return;
      }
      ref.invalidate(monthCloseRangePreviewProvider);
      ref.invalidate(lastClosedMonthProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.startMonth == result.throughMonth
                ? 'Closed ${result.throughMonth}. ${result.nextMonth} opening balances are ready.'
                : 'Closed ${result.startMonth} through ${result.throughMonth}. '
                      '${result.nextMonth} opening balances are ready.',
          ),
        ),
      );
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingErrorMessage(error))));
    }
  }
}
