/// Supported account types in the finance app.
enum FinanceAccountType { cash, kpay, banking }

/// Supported category types.
enum FinanceCategoryType { income, expense }

/// Supported transaction types.
enum FinanceTransactionType { income, expense, transfer }

/// A lightweight account reference used by balance calculations.
class FinanceAccountRef {
  /// Creates an account reference.
  const FinanceAccountRef({
    required this.id,
    required this.name,
    required this.type,
  });

  /// Stable account id.
  final String id;

  /// Human-readable account name.
  final String name;

  /// Account type.
  final FinanceAccountType type;
}

/// A transaction shape used by balance calculations and tests.
class FinanceTransactionEntry {
  /// Creates a finance transaction entry.
  const FinanceTransactionEntry({
    required this.id,
    required this.type,
    required this.month,
    required this.amountMinor,
    this.accountId,
    this.fromAccountId,
    this.toAccountId,
    this.categoryId,
  });

  /// Stable transaction id.
  final String id;

  /// Transaction type.
  final FinanceTransactionType type;

  /// Month bucket in `yyyy-MM` format.
  final String month;

  /// Amount stored in minor units to avoid floating point rounding errors.
  final int amountMinor;

  /// Account used by income or expense transactions.
  final String? accountId;

  /// Source account used by transfer transactions.
  final String? fromAccountId;

  /// Destination account used by transfer transactions.
  final String? toAccountId;

  /// Category used by income or expense transactions.
  final String? categoryId;
}

/// Monthly balance summary for one account.
class MonthlyAccountSummary {
  /// Creates a monthly account summary.
  const MonthlyAccountSummary({
    required this.accountId,
    required this.month,
    required this.openingBalanceMinor,
    required this.totalIncomeMinor,
    required this.totalExpenseMinor,
    required this.transferInMinor,
    required this.transferOutMinor,
  });

  /// Account id for this summary.
  final String accountId;

  /// Month bucket in `yyyy-MM` format.
  final String month;

  /// Opening balance in minor units.
  final int openingBalanceMinor;

  /// Income total in minor units.
  final int totalIncomeMinor;

  /// Expense total in minor units.
  final int totalExpenseMinor;

  /// Transfer-in total in minor units.
  final int transferInMinor;

  /// Transfer-out total in minor units.
  final int transferOutMinor;

  /// Closing balance in minor units.
  int get closingBalanceMinor =>
      openingBalanceMinor +
      totalIncomeMinor -
      totalExpenseMinor +
      transferInMinor -
      transferOutMinor;
}

/// Result of closing a month.
class MonthCloseResult {
  /// Creates a month close result.
  const MonthCloseResult({
    required this.closedMonth,
    required this.nextMonth,
    required this.closedBalances,
    required this.nextOpeningBalances,
  });

  /// Month that was closed.
  final String closedMonth;

  /// Next month that receives opening balances.
  final String nextMonth;

  /// Final summaries for the closed month.
  final List<MonthlyAccountSummary> closedBalances;

  /// Opening balances for the next month, keyed by account id.
  final Map<String, int> nextOpeningBalances;
}

/// Calculates account summaries for a month.
///
/// Transfers are intentionally tracked outside income and expense totals so
/// reports do not inflate real income or spending when money moves between
/// accounts.
List<MonthlyAccountSummary> calculateMonthlySummaries({
  required String month,
  required List<FinanceAccountRef> accounts,
  required List<FinanceTransactionEntry> transactions,
  required Map<String, int> openingBalances,
}) {
  final totals = <String, _MutableAccountTotals>{
    for (final account in accounts)
      account.id: _MutableAccountTotals(
        openingBalanceMinor: openingBalances[account.id] ?? 0,
      ),
  };

  for (final transaction in transactions.where(
    (entry) => entry.month == month,
  )) {
    switch (transaction.type) {
      case FinanceTransactionType.income:
        final accountId = transaction.accountId;
        if (accountId != null) {
          totals[accountId]?.totalIncomeMinor += transaction.amountMinor;
        }
      case FinanceTransactionType.expense:
        final accountId = transaction.accountId;
        if (accountId != null) {
          totals[accountId]?.totalExpenseMinor += transaction.amountMinor;
        }
      case FinanceTransactionType.transfer:
        final fromAccountId = transaction.fromAccountId;
        final toAccountId = transaction.toAccountId;
        // Transfers affect account balances, but not income or expense reports.
        if (fromAccountId != null) {
          totals[fromAccountId]?.transferOutMinor += transaction.amountMinor;
        }
        if (toAccountId != null) {
          totals[toAccountId]?.transferInMinor += transaction.amountMinor;
        }
    }
  }

  return [
    for (final account in accounts)
      MonthlyAccountSummary(
        accountId: account.id,
        month: month,
        openingBalanceMinor: totals[account.id]!.openingBalanceMinor,
        totalIncomeMinor: totals[account.id]!.totalIncomeMinor,
        totalExpenseMinor: totals[account.id]!.totalExpenseMinor,
        transferInMinor: totals[account.id]!.transferInMinor,
        transferOutMinor: totals[account.id]!.transferOutMinor,
      ),
  ];
}

/// Closes a month and carries account closing balances into the next month.
MonthCloseResult closeMonth({
  required String month,
  required List<FinanceAccountRef> accounts,
  required List<FinanceTransactionEntry> transactions,
  required Map<String, int> openingBalances,
}) {
  final closedBalances = calculateMonthlySummaries(
    month: month,
    accounts: accounts,
    transactions: transactions,
    openingBalances: openingBalances,
  );
  final nextMonth = getNextMonth(month);

  return MonthCloseResult(
    closedMonth: month,
    nextMonth: nextMonth,
    closedBalances: closedBalances,
    nextOpeningBalances: {
      for (final summary in closedBalances)
        summary.accountId: summary.closingBalanceMinor,
    },
  );
}

/// Returns the next month for a `yyyy-MM` month string.
String getNextMonth(String month) {
  final parts = month.split('-');
  if (parts.length != 2) {
    throw FormatException('Month must use yyyy-MM format.', month);
  }

  final year = int.parse(parts[0]);
  final monthNumber = int.parse(parts[1]);
  if (monthNumber < 1 || monthNumber > 12) {
    throw FormatException('Month number must be between 01 and 12.', month);
  }

  final nextYear = monthNumber == 12 ? year + 1 : year;
  final nextMonth = monthNumber == 12 ? 1 : monthNumber + 1;
  return '$nextYear-${nextMonth.toString().padLeft(2, '0')}';
}

/// Returns the month bucket for a date in `yyyy-MM` format.
String monthKeyFromDate(DateTime date) {
  return '${date.year}-${date.month.toString().padLeft(2, '0')}';
}

/// Throws when a transaction tries to modify a closed month.
void throwIfMonthClosed({required bool isClosed}) {
  if (isClosed) {
    throw StateError('This month is already closed and cannot be edited.');
  }
}

class _MutableAccountTotals {
  _MutableAccountTotals({required this.openingBalanceMinor});

  final int openingBalanceMinor;
  int totalIncomeMinor = 0;
  int totalExpenseMinor = 0;
  int transferInMinor = 0;
  int transferOutMinor = 0;
}
