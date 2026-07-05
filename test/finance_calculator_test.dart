import 'package:finance_app/domain/finance_calculator.dart';
import 'package:test/test.dart';

void main() {
  group('calculateMonthlySummaries', () {
    test('separates income, expense, and transfer movement', () {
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

      final cash = summaries.singleWhere(
        (summary) => summary.accountId == 'cash',
      );
      final kpay = summaries.singleWhere(
        (summary) => summary.accountId == 'kpay',
      );

      expect(cash.totalIncomeMinor, 300000);
      expect(cash.totalExpenseMinor, 20000);
      expect(cash.transferOutMinor, 40000);
      expect(cash.closingBalanceMinor, 340000);
      expect(kpay.totalIncomeMinor, 0);
      expect(kpay.transferInMinor, 40000);
      expect(kpay.closingBalanceMinor, 90000);
    });
  });

  group('closeMonth', () {
    test('carries closing balances into the next month opening balances', () {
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

      expect(result.nextMonth, '2027-01');
      expect(result.nextOpeningBalances['banking'], 1500);
    });
  });

  group('throwIfMonthClosed', () {
    test('blocks edits for closed months', () {
      expect(() => throwIfMonthClosed(isClosed: true), throwsStateError);
      expect(() => throwIfMonthClosed(isClosed: false), returnsNormally);
    });
  });
}
