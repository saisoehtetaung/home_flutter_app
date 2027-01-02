import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/month_navigation.dart';
import '../../../data/repositories/finance_repository.dart';
import '../../../domain/finance_calculator.dart';
import '../../session/providers/session_providers.dart';

/// Selected end month for the month close screen.
final monthCloseThroughMonthProvider =
    NotifierProvider<MonthCloseThroughMonthNotifier, String>(
      MonthCloseThroughMonthNotifier.new,
    );

/// Notifier for the month close through-month selector.
class MonthCloseThroughMonthNotifier extends Notifier<String> {
  @override
  String build() => monthKeyFromDate(DateTime.now());

  /// Moves the through month forward or backward.
  void shiftMonth(int delta) => state = shiftMonthKey(state, delta);
}

/// Returns the most recently closed month for the active household.
final lastClosedMonthProvider = FutureProvider<String?>((ref) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  return ref.read(financeRepositoryProvider).getLastClosedMonth(householdId);
});

/// Returns the first open month that would be closed for the selected through month.
final monthCloseStartMonthProvider = FutureProvider<String>((ref) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final throughMonth = ref.watch(monthCloseThroughMonthProvider);
  return ref
      .read(financeRepositoryProvider)
      .resolveMonthCloseStartMonth(
        householdId: householdId,
        throughMonth: throughMonth,
      );
});

/// Previews the catch-up close range and projected through-month balances.
final monthCloseRangePreviewProvider = FutureProvider<MonthCloseRangePreview>((
  ref,
) async {
  final householdId = await ref.watch(activeHouseholdIdProvider.future);
  final throughMonth = ref.watch(monthCloseThroughMonthProvider);
  final lastClosedMonth = await ref.watch(lastClosedMonthProvider.future);
  final startMonth = await ref.watch(monthCloseStartMonthProvider.future);
  final preview = await ref
      .read(financeRepositoryProvider)
      .previewOpenMonthsThrough(
        householdId: householdId,
        throughMonth: throughMonth,
      );

  if (preview == null) {
    return MonthCloseRangePreview(
      lastClosedMonth: lastClosedMonth,
      startMonth: startMonth,
      throughMonth: throughMonth,
      monthsToClose: const [],
      throughMonthBalances: const [],
    );
  }

  final throughResult = preview.closedMonths.last;
  return MonthCloseRangePreview(
    lastClosedMonth: lastClosedMonth,
    startMonth: preview.startMonth,
    throughMonth: preview.throughMonth,
    monthsToClose: listMonthsInclusive(
      preview.startMonth,
      preview.throughMonth,
    ),
    throughMonthBalances: throughResult.closedBalances,
  );
});
