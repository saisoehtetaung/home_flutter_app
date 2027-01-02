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

  group('listMonthsInclusive', () {
    test('lists months across a year boundary', () {
      expect(listMonthsInclusive('2026-11', '2027-01'), [
        '2026-11',
        '2026-12',
        '2027-01',
      ]);
    });

    test('returns a single month when start and end match', () {
      expect(listMonthsInclusive('2026-07', '2026-07'), ['2026-07']);
    });
  });

  group('closeMonthsThrough', () {
    const accounts = [
      FinanceAccountRef(
        id: 'cash',
        name: 'Cash',
        type: FinanceAccountType.cash,
      ),
    ];

    test('chains opening balances across multiple months', () {
      final result = closeMonthsThrough(
        startMonth: '2026-04',
        throughMonth: '2026-06',
        accounts: accounts,
        openingBalances: const {'cash': 1000},
        transactions: const [
          FinanceTransactionEntry(
            id: 'apr-income',
            type: FinanceTransactionType.income,
            month: '2026-04',
            amountMinor: 100,
            accountId: 'cash',
            categoryId: 'salary',
          ),
          FinanceTransactionEntry(
            id: 'may-expense',
            type: FinanceTransactionType.expense,
            month: '2026-05',
            amountMinor: 50,
            accountId: 'cash',
            categoryId: 'food',
          ),
          FinanceTransactionEntry(
            id: 'jun-income',
            type: FinanceTransactionType.income,
            month: '2026-06',
            amountMinor: 200,
            accountId: 'cash',
            categoryId: 'salary',
          ),
        ],
      );

      expect(result.closedMonths.length, 3);
      expect(result.closedMonths[0].closedMonth, '2026-04');
      expect(result.closedMonths[0].nextOpeningBalances['cash'], 1100);
      expect(
        result.closedMonths[1].closedBalances.first.closingBalanceMinor,
        1050,
      );
      expect(
        result.closedMonths[2].closedBalances.first.closingBalanceMinor,
        1250,
      );
      expect(result.nextMonth, '2026-07');
      expect(result.closedMonths.last.nextOpeningBalances['cash'], 1250);
    });

    test('closes a month with no transactions using zero movement', () {
      final result = closeMonthsThrough(
        startMonth: '2026-08',
        throughMonth: '2026-08',
        accounts: accounts,
        openingBalances: const {'cash': 500},
        transactions: const [],
      );

      expect(result.closedMonths.length, 1);
      expect(
        result.closedMonths.single.closedBalances.first.closingBalanceMinor,
        500,
      );
      expect(result.nextMonth, '2026-09');
    });
  });

  group('throwIfMonthClosed', () {
    test('blocks edits for closed months', () {
      expect(() => throwIfMonthClosed(isClosed: true), throwsStateError);
      expect(() => throwIfMonthClosed(isClosed: false), returnsNormally);
    });
  });
}
