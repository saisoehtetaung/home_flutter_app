import 'dart:io';

import 'package:finance_app/domain/finance_calculator.dart';

void main() {
  _testMonthlySummaries();
  _testMonthCarryForward();
  _testClosedMonthGuard();
  stdout.writeln('Domain tests passed.');
}

void _testMonthlySummaries() {
  final summaries = calculateMonthlySummaries(
    month: '2026-07',
    accounts: const [
      FinanceAccountRef(
        id: 'cash',
        name: 'Cash',
        type: FinanceAccountType.cash,
      ),
      FinanceAccountRef(
        id: 'kpay',
        name: 'KPay',
        type: FinanceAccountType.kpay,
      ),
    ],
    openingBalances: const {'cash': 100000, 'kpay': 50000},
    transactions: const [
      FinanceTransactionEntry(
        id: 'salary',
        type: FinanceTransactionType.income,
        month: '2026-07',
        amountMinor: 300000,
        accountId: 'cash',
        categoryId: 'salary',
      ),
      FinanceTransactionEntry(
        id: 'food',
        type: FinanceTransactionType.expense,
        month: '2026-07',
        amountMinor: 20000,
        accountId: 'cash',
        categoryId: 'food',
      ),
      FinanceTransactionEntry(
        id: 'top-up',
        type: FinanceTransactionType.transfer,
        month: '2026-07',
        amountMinor: 40000,
        fromAccountId: 'cash',
        toAccountId: 'kpay',
      ),
    ],
  );

  final cash = summaries.singleWhere((summary) => summary.accountId == 'cash');
  final kpay = summaries.singleWhere((summary) => summary.accountId == 'kpay');

  _expect(cash.closingBalanceMinor == 340000, 'Cash closing balance failed.');
  _expect(kpay.closingBalanceMinor == 90000, 'KPay closing balance failed.');
  _expect(cash.totalIncomeMinor == 300000, 'Income total failed.');
  _expect(cash.totalExpenseMinor == 20000, 'Expense total failed.');
}

void _testMonthCarryForward() {
  final result = closeMonth(
    month: '2026-12',
    accounts: const [
      FinanceAccountRef(
        id: 'banking',
        name: 'Banking',
        type: FinanceAccountType.banking,
      ),
    ],
    openingBalances: const {'banking': 1000},
    transactions: const [
      FinanceTransactionEntry(
        id: 'income',
        type: FinanceTransactionType.income,
        month: '2026-12',
        amountMinor: 500,
        accountId: 'banking',
        categoryId: 'salary',
      ),
    ],
  );

  _expect(result.nextMonth == '2027-01', 'Next month failed.');
  _expect(
    result.nextOpeningBalances['banking'] == 1500,
    'Carry-forward failed.',
  );
}

void _testClosedMonthGuard() {
  var threw = false;
  try {
    throwIfMonthClosed(isClosed: true);
  } on StateError {
    threw = true;
  }
  _expect(threw, 'Closed month guard failed.');
  throwIfMonthClosed(isClosed: false);
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError(message);
  }
}
