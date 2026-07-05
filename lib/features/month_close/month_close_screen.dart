import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_scaffold.dart';
import '../../app/auth_providers.dart';
import '../../app/finance_providers.dart';
import '../../data/finance_repository.dart';
import '../../domain/money_formatter.dart';

/// Screen for previewing and closing a month.
class MonthCloseScreen extends ConsumerWidget {
  /// Creates the month close screen.
  const MonthCloseScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(currentMonthProvider);
    final balancesValue = ref.watch(activeMonthlyBalancesProvider);

    return FinanceAppScaffold(
      title: 'Month Close',
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            Text(
              'Close Month: $month',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            const Text(
              'After closing, this month becomes read-only and account closing '
              'balances become next month opening balances.',
            ),
            const SizedBox(height: 24),
            balancesValue.when(
              data: (balances) => Column(
                children: [
                  for (final balance in balances)
                    ListTile(
                      title: Text(balance.accountId),
                      subtitle: Text(
                        'Opening ${formatMoney(balance.openingBalanceMinor)}',
                      ),
                      trailing: Text(formatMoney(balance.closingBalanceMinor)),
                    ),
                ],
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stackTrace) => Text('$error'),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.lock),
              label: const Text('Close This Month'),
              onPressed: () => _closeMonth(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _closeMonth(BuildContext context, WidgetRef ref) async {
    try {
      final householdId = await ref.read(activeHouseholdIdProvider.future);
      final month = ref.read(currentMonthProvider);
      final result = await ref
          .read(financeRepositoryProvider)
          .closeHouseholdMonth(
            householdId: householdId,
            month: month,
            userId: ref.read(requiredUserIdProvider),
          );
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Closed $month. ${result.nextMonth} opening balances are ready.',
          ),
        ),
      );
    } on Object catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$error')));
    }
  }
}
