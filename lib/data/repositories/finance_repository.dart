import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../domain/finance_calculator.dart';
import '../local/app_database.dart';
import '../local/database_provider.dart';
import '../sync/sync_service.dart';

/// Default grocery shopping category name used by the shopping list flow.
const groceryShoppingCategoryName = 'Grocery Shopping';

/// Local-first repository for finance app use cases.
class FinanceRepository {
  /// Creates a finance repository.
  FinanceRepository(this._database, [this._syncService]);

  final AppDatabase _database;
  final SyncService? _syncService;
  final Uuid _uuid = const Uuid();
  Future<void>? _ensureHouseholdLock;

  /// Ensures a starter household exists for the signed-in user.
  ///
  /// Only households owned by or membership-linked to [userId] are considered,
  /// so a shared device cannot silently reuse another user's local household.
  /// A saved [preferredHouseholdId] is used when it still belongs to [userId].
  /// Otherwise the owned household is preferred, then the oldest membership.
  ///
  /// Callers must restore remote households first when local data is empty and
  /// Supabase is configured. Creating here before that pull finishes uploads a
  /// new empty household and makes the account look reset after reinstall.
  /// Members never create a new household; they must already belong to one.
  /// An account that already owns a household never gets a second owned one.
  Future<String> ensureLocalHousehold({
    required String userId,
    String? ownerEmail,
    String? preferredHouseholdId,
  }) async {
    while (_ensureHouseholdLock != null) {
      await _ensureHouseholdLock;
    }

    final gate = Completer<void>();
    _ensureHouseholdLock = gate.future;
    try {
      final households = await _database.getHouseholdsForUser(userId);
      if (households.isNotEmpty) {
        if (preferredHouseholdId != null &&
            households.any((row) => row.id == preferredHouseholdId)) {
          return preferredHouseholdId;
        }
        final owned = households.where((row) => row.ownerId == userId);
        return (owned.isNotEmpty ? owned.first : households.first).id;
      }

      final memberships = await _database.getHouseholds();
      for (final household in memberships) {
        final membership = await _database.getMembership(
          householdId: household.id,
          userId: userId,
        );
        if (membership != null && membership.role == 'member') {
          throw StateError(
            'Your household membership could not be restored. Check the connection and try again.',
          );
        }
      }

      return await createHouseholdWithOwner(
        name: 'My Household',
        ownerId: userId,
        ownerRole: 'owner',
        ownerEmail: ownerEmail,
      );
    } finally {
      _ensureHouseholdLock = null;
      gate.complete();
    }
  }

  /// Creates a household, owner membership, and default finance setup.
  Future<String> createHouseholdWithOwner({
    required String name,
    required String ownerId,
    required String ownerRole,
    String? ownerEmail,
  }) async {
    final existing = await _database.getHouseholdsForUser(ownerId);
    if (existing.any((household) => household.ownerId == ownerId)) {
      throw StateError('This account already owns a household.');
    }

    final now = DateTime.now().toUtc();
    final householdId = _uuid.v4();
    final memberId = _uuid.v4();

    await _database.transaction(() async {
      await _database.upsertHousehold(
        HouseholdsCompanion.insert(
          id: householdId,
          name: name,
          ownerId: ownerId,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _database.upsertHouseholdMember(
        HouseholdMembersCompanion.insert(
          id: memberId,
          householdId: householdId,
          userId: ownerId,
          role: ownerRole,
          displayName: const Value('Owner'),
          email: Value(ownerEmail),
          joinedAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      );
      // Queue only inside the transaction; upload after commit so dependents
      // never sync before the household row exists locally and remotely.
      await _enqueue('households', householdId, {
        'id': householdId,
        'name': name,
        'owner_id': ownerId,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      }, processImmediately: false);
      await _enqueue('household_members', memberId, {
        'id': memberId,
        'household_id': householdId,
        'user_id': ownerId,
        'role': ownerRole,
        'display_name': 'Owner',
        'email': ?ownerEmail,
        'joined_at': now.toIso8601String(),
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      }, processImmediately: false);
      await _seedDefaultAccountsAndCategories(
        householdId: householdId,
        userId: ownerId,
        now: now,
      );
    });

    await _syncService?.processPendingQueue();
    return householdId;
  }

  /// Adds a new account.
  Future<String> addAccount({
    required String householdId,
    required String name,
    required FinanceAccountType type,
    required String userId,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await _database.upsertAccount(
      AccountsCompanion.insert(
        id: id,
        householdId: householdId,
        name: name,
        type: type.name,
        isActive: true,
        createdBy: userId,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _enqueue('accounts', id, {
      'id': id,
      'household_id': householdId,
      'name': name,
      'type': type.name,
      'is_active': true,
      'created_by': userId,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  /// Adds a new income or expense category.
  Future<String> addCategory({
    required String householdId,
    required String name,
    required FinanceCategoryType type,
    required String userId,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await _database.upsertCategory(
      CategoriesCompanion.insert(
        id: id,
        householdId: householdId,
        name: name,
        type: type.name,
        isActive: true,
        createdBy: userId,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _enqueue('categories', id, {
      'id': id,
      'household_id': householdId,
      'name': name,
      'type': type.name,
      'is_active': true,
      'created_by': userId,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  /// Adds an income or expense transaction in an open month.
  Future<String> addIncomeOrExpenseTransaction({
    required String householdId,
    required FinanceTransactionType type,
    required DateTime occurredOn,
    required int amountMinor,
    required String accountId,
    required String categoryId,
    required String userId,
    String? note,
  }) async {
    if (type == FinanceTransactionType.transfer) {
      throw ArgumentError('Use addTransferTransaction for transfers.');
    }

    final month = monthKeyFromDate(occurredOn);
    await _throwIfMonthClosed(householdId: householdId, month: month);

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await _database.upsertFinanceTransaction(
      FinanceTransactionsCompanion.insert(
        id: id,
        householdId: householdId,
        type: type.name,
        occurredOn: occurredOn,
        month: month,
        amountMinor: amountMinor,
        accountId: Value(accountId),
        categoryId: Value(categoryId),
        note: Value(note),
        createdBy: userId,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _enqueue('transactions', id, {
      'id': id,
      'household_id': householdId,
      'type': type.name,
      'occurred_on': occurredOn.toIso8601String().split('T').first,
      'month': month,
      'amount_minor': amountMinor,
      'account_id': accountId,
      'category_id': categoryId,
      'note': note,
      'created_by': userId,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await _refreshAggregatesAfterWrite(
      householdId: householdId,
      userId: userId,
      next: await _database.getTransactionById(id),
    );
    return id;
  }

  /// Adds a transfer between two accounts in an open month.
  Future<String> addTransferTransaction({
    required String householdId,
    required DateTime occurredOn,
    required int amountMinor,
    required String fromAccountId,
    required String toAccountId,
    required String userId,
    String? note,
  }) async {
    if (fromAccountId == toAccountId) {
      throw ArgumentError('Transfer accounts must be different.');
    }

    final month = monthKeyFromDate(occurredOn);
    await _throwIfMonthClosed(householdId: householdId, month: month);

    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await _database.upsertFinanceTransaction(
      FinanceTransactionsCompanion.insert(
        id: id,
        householdId: householdId,
        type: FinanceTransactionType.transfer.name,
        occurredOn: occurredOn,
        month: month,
        amountMinor: amountMinor,
        fromAccountId: Value(fromAccountId),
        toAccountId: Value(toAccountId),
        note: Value(note),
        createdBy: userId,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await _enqueue('transactions', id, {
      'id': id,
      'household_id': householdId,
      'type': FinanceTransactionType.transfer.name,
      'occurred_on': occurredOn.toIso8601String().split('T').first,
      'month': month,
      'amount_minor': amountMinor,
      'from_account_id': fromAccountId,
      'to_account_id': toAccountId,
      'note': note,
      'created_by': userId,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await _refreshAggregatesAfterWrite(
      householdId: householdId,
      userId: userId,
      next: await _database.getTransactionById(id),
    );
    return id;
  }

  /// Ensures a category exists and returns its id.
  Future<String> ensureCategoryByName({
    required String householdId,
    required String name,
    required FinanceCategoryType type,
    required String userId,
  }) async {
    final categories = await _database.getCategories(householdId);
    for (final category in categories) {
      if (category.name == name && category.type == type.name) {
        return category.id;
      }
    }
    return addCategory(
      householdId: householdId,
      name: name,
      type: type,
      userId: userId,
    );
  }

  /// Updates an income or expense transaction in an open month.
  Future<void> updateIncomeOrExpenseTransaction({
    required String transactionId,
    required String householdId,
    required FinanceTransactionType type,
    required DateTime occurredOn,
    required int amountMinor,
    required String accountId,
    required String categoryId,
    required String userId,
    String? note,
  }) async {
    if (type == FinanceTransactionType.transfer) {
      throw ArgumentError('Use updateTransferTransaction for transfers.');
    }

    final existing = await _database.getTransactionById(transactionId);
    if (existing == null) {
      throw StateError('Transaction not found.');
    }
    await _throwIfCannotMutateTransaction(
      householdId: householdId,
      userId: userId,
      createdBy: existing.createdBy,
    );

    final month = monthKeyFromDate(occurredOn);
    await _throwIfMonthClosed(householdId: householdId, month: existing.month);
    if (month != existing.month) {
      await _throwIfMonthClosed(householdId: householdId, month: month);
    }

    final now = DateTime.now().toUtc();
    await _database.upsertFinanceTransaction(
      FinanceTransactionsCompanion(
        id: Value(transactionId),
        householdId: Value(householdId),
        type: Value(type.name),
        occurredOn: Value(occurredOn),
        month: Value(month),
        amountMinor: Value(amountMinor),
        accountId: Value(accountId),
        fromAccountId: const Value(null),
        toAccountId: const Value(null),
        categoryId: Value(categoryId),
        note: Value(note),
        createdBy: Value(existing.createdBy),
        createdAt: Value(existing.createdAt),
        updatedAt: Value(now),
      ),
    );
    await _enqueue('transactions', transactionId, {
      'id': transactionId,
      'household_id': householdId,
      'type': type.name,
      'occurred_on': occurredOn.toIso8601String().split('T').first,
      'month': month,
      'amount_minor': amountMinor,
      'account_id': accountId,
      'category_id': categoryId,
      'note': note,
      'created_by': existing.createdBy,
      'created_at': existing.createdAt.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await _refreshAggregatesAfterWrite(
      householdId: householdId,
      userId: userId,
      previous: existing,
      next: await _database.getTransactionById(transactionId),
    );
  }

  /// Updates a transfer transaction in an open month.
  Future<void> updateTransferTransaction({
    required String transactionId,
    required String householdId,
    required DateTime occurredOn,
    required int amountMinor,
    required String fromAccountId,
    required String toAccountId,
    required String userId,
    String? note,
  }) async {
    if (fromAccountId == toAccountId) {
      throw ArgumentError('Transfer accounts must be different.');
    }

    final existing = await _database.getTransactionById(transactionId);
    if (existing == null) {
      throw StateError('Transaction not found.');
    }
    await _throwIfCannotMutateTransaction(
      householdId: householdId,
      userId: userId,
      createdBy: existing.createdBy,
    );

    final month = monthKeyFromDate(occurredOn);
    await _throwIfMonthClosed(householdId: householdId, month: existing.month);
    if (month != existing.month) {
      await _throwIfMonthClosed(householdId: householdId, month: month);
    }

    final now = DateTime.now().toUtc();
    await _database.upsertFinanceTransaction(
      FinanceTransactionsCompanion(
        id: Value(transactionId),
        householdId: Value(householdId),
        type: Value(FinanceTransactionType.transfer.name),
        occurredOn: Value(occurredOn),
        month: Value(month),
        amountMinor: Value(amountMinor),
        accountId: const Value(null),
        fromAccountId: Value(fromAccountId),
        toAccountId: Value(toAccountId),
        categoryId: const Value(null),
        note: Value(note),
        createdBy: Value(existing.createdBy),
        createdAt: Value(existing.createdAt),
        updatedAt: Value(now),
      ),
    );
    await _enqueue('transactions', transactionId, {
      'id': transactionId,
      'household_id': householdId,
      'type': FinanceTransactionType.transfer.name,
      'occurred_on': occurredOn.toIso8601String().split('T').first,
      'month': month,
      'amount_minor': amountMinor,
      'from_account_id': fromAccountId,
      'to_account_id': toAccountId,
      'note': note,
      'created_by': existing.createdBy,
      'created_at': existing.createdAt.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
    await _refreshAggregatesAfterWrite(
      householdId: householdId,
      userId: userId,
      previous: existing,
      next: await _database.getTransactionById(transactionId),
    );
  }

  /// Soft-deletes a transaction in an open month.
  Future<void> deleteTransaction({
    required String transactionId,
    required String householdId,
    required String userId,
  }) async {
    final existing = await _database.getTransactionById(transactionId);
    if (existing == null) {
      throw StateError('Transaction not found.');
    }
    await _throwIfCannotMutateTransaction(
      householdId: householdId,
      userId: userId,
      createdBy: existing.createdBy,
    );
    await _throwIfMonthClosed(householdId: householdId, month: existing.month);

    final now = DateTime.now().toUtc();
    await _database.markTransactionDeleted(
      transactionId: transactionId,
      deletedAt: now,
    );
    await _enqueue('transactions', transactionId, {
      'id': transactionId,
      'household_id': householdId,
      'type': existing.type,
      'occurred_on': existing.occurredOn.toIso8601String().split('T').first,
      'month': existing.month,
      'amount_minor': existing.amountMinor,
      'account_id': existing.accountId,
      'from_account_id': existing.fromAccountId,
      'to_account_id': existing.toAccountId,
      'category_id': existing.categoryId,
      'note': existing.note,
      'created_by': existing.createdBy,
      'created_at': existing.createdAt.toIso8601String(),
      'updated_at': now.toIso8601String(),
      'deleted_at': now.toIso8601String(),
    });
    await _refreshAggregatesAfterWrite(
      householdId: householdId,
      userId: userId,
      previous: existing,
    );
  }

  /// Resolves the first open month that would be closed through [throughMonth].
  Future<String> resolveMonthCloseStartMonth({
    required String householdId,
    required String throughMonth,
  }) async {
    final lastClosed = await _database.getLastClosedMonth(householdId);
    if (lastClosed != null) {
      return getNextMonth(lastClosed);
    }
    return await _database.getEarliestTransactionMonth(householdId) ??
        throughMonth;
  }

  /// Returns the most recently closed month for a household, if any.
  Future<String?> getLastClosedMonth(String householdId) {
    return _database.getLastClosedMonth(householdId);
  }

  /// Closes every open month from the last close through [throughMonth].
  Future<BulkMonthCloseResult> closeOpenMonthsThrough({
    required String householdId,
    required String throughMonth,
    required String userId,
  }) async {
    await _throwIfNotHouseholdOwner(householdId: householdId, userId: userId);
    final startMonth = await resolveMonthCloseStartMonth(
      householdId: householdId,
      throughMonth: throughMonth,
    );

    if (throughMonth.compareTo(startMonth) < 0) {
      throw StateError('Select a month on or after $startMonth.');
    }

    final monthsToClose = listMonthsInclusive(startMonth, throughMonth);
    for (final month in monthsToClose) {
      await _throwIfMonthClosed(householdId: householdId, month: month);
    }

    final accounts = await _database.getAccounts(householdId);
    final transactions = await _database.getTransactionsInRange(
      householdId: householdId,
      startMonth: startMonth,
      endMonth: throughMonth,
    );
    final openingBalances = await _openingBalancesForMonth(
      householdId: householdId,
      month: startMonth,
      accounts: accounts,
    );

    final accountRefs = [
      for (final account in accounts)
        FinanceAccountRef(
          id: account.id,
          name: account.name,
          type: FinanceAccountType.values.byName(account.type),
        ),
    ];
    final transactionEntries = [
      for (final transaction in transactions)
        FinanceTransactionEntry(
          id: transaction.id,
          type: FinanceTransactionType.values.byName(transaction.type),
          month: transaction.month,
          amountMinor: transaction.amountMinor,
          accountId: transaction.accountId,
          fromAccountId: transaction.fromAccountId,
          toAccountId: transaction.toAccountId,
          categoryId: transaction.categoryId,
        ),
    ];

    final result = closeMonthsThrough(
      startMonth: startMonth,
      throughMonth: throughMonth,
      accounts: accountRefs,
      transactions: transactionEntries,
      openingBalances: openingBalances,
    );

    final now = DateTime.now().toUtc();
    await _database.transaction(() async {
      for (final monthResult in result.closedMonths) {
        final month = monthResult.closedMonth;
        for (final summary in monthResult.closedBalances) {
          await _persistMonthlyBalance(
            householdId: householdId,
            month: month,
            summary: summary,
            now: now,
          );
          await _persistMonthlyBalance(
            householdId: householdId,
            month: monthResult.nextMonth,
            summary: MonthlyAccountSummary(
              accountId: summary.accountId,
              month: monthResult.nextMonth,
              openingBalanceMinor: summary.closingBalanceMinor,
              totalIncomeMinor: 0,
              totalExpenseMinor: 0,
              transferInMinor: 0,
              transferOutMinor: 0,
            ),
            now: now,
          );
        }
        await _database.upsertMonthlyClosure(
          MonthlyClosuresCompanion.insert(
            id: _balanceId(householdId, month, 'closure'),
            householdId: householdId,
            month: month,
            isClosed: true,
            closedBy: Value(userId),
            closedAt: Value(now),
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    });

    for (final monthResult in result.closedMonths) {
      final month = monthResult.closedMonth;
      for (final summary in monthResult.closedBalances) {
        await _enqueueMonthlyBalance(
          householdId: householdId,
          month: month,
          summary: summary,
          now: now,
        );
        await _enqueueMonthlyBalance(
          householdId: householdId,
          month: monthResult.nextMonth,
          summary: MonthlyAccountSummary(
            accountId: summary.accountId,
            month: monthResult.nextMonth,
            openingBalanceMinor: summary.closingBalanceMinor,
            totalIncomeMinor: 0,
            totalExpenseMinor: 0,
            transferInMinor: 0,
            transferOutMinor: 0,
          ),
          now: now,
        );
      }
      await _enqueue(
        'monthly_closures',
        _balanceId(householdId, month, 'closure'),
        {
          'id': _balanceId(householdId, month, 'closure'),
          'household_id': householdId,
          'month': month,
          'is_closed': true,
          'closed_by': userId,
          'closed_at': now.toIso8601String(),
          'created_at': now.toIso8601String(),
          'updated_at': now.toIso8601String(),
        },
      );
    }

    return result;
  }

  /// Previews balances for closing open months through [throughMonth] without saving.
  Future<BulkMonthCloseResult?> previewOpenMonthsThrough({
    required String householdId,
    required String throughMonth,
  }) async {
    final startMonth = await resolveMonthCloseStartMonth(
      householdId: householdId,
      throughMonth: throughMonth,
    );

    if (throughMonth.compareTo(startMonth) < 0) {
      return null;
    }

    final accounts = await _database.getAccounts(householdId);
    final transactions = await _database.getTransactionsInRange(
      householdId: householdId,
      startMonth: startMonth,
      endMonth: throughMonth,
    );
    final openingBalances = await _openingBalancesForMonth(
      householdId: householdId,
      month: startMonth,
      accounts: accounts,
    );

    return closeMonthsThrough(
      startMonth: startMonth,
      throughMonth: throughMonth,
      accounts: [
        for (final account in accounts)
          FinanceAccountRef(
            id: account.id,
            name: account.name,
            type: FinanceAccountType.values.byName(account.type),
          ),
      ],
      transactions: [
        for (final transaction in transactions)
          FinanceTransactionEntry(
            id: transaction.id,
            type: FinanceTransactionType.values.byName(transaction.type),
            month: transaction.month,
            amountMinor: transaction.amountMinor,
            accountId: transaction.accountId,
            fromAccountId: transaction.fromAccountId,
            toAccountId: transaction.toAccountId,
            categoryId: transaction.categoryId,
          ),
      ],
      openingBalances: openingBalances,
    );
  }

  /// Closes a month and carries account closing balances into the next month.
  Future<MonthCloseResult> closeHouseholdMonth({
    required String householdId,
    required String month,
    required String userId,
  }) async {
    await _throwIfNotHouseholdOwner(householdId: householdId, userId: userId);
    await _throwIfMonthClosed(householdId: householdId, month: month);

    final accounts = await _database.getAccounts(householdId);
    final transactions = await _database.getTransactions(
      householdId: householdId,
      month: month,
    );
    final openingBalances = await _openingBalancesForMonth(
      householdId: householdId,
      month: month,
      accounts: accounts,
    );

    final result = closeMonth(
      month: month,
      accounts: [
        for (final account in accounts)
          FinanceAccountRef(
            id: account.id,
            name: account.name,
            type: FinanceAccountType.values.byName(account.type),
          ),
      ],
      transactions: [
        for (final transaction in transactions)
          FinanceTransactionEntry(
            id: transaction.id,
            type: FinanceTransactionType.values.byName(transaction.type),
            month: transaction.month,
            amountMinor: transaction.amountMinor,
            accountId: transaction.accountId,
            fromAccountId: transaction.fromAccountId,
            toAccountId: transaction.toAccountId,
            categoryId: transaction.categoryId,
          ),
      ],
      openingBalances: openingBalances,
    );

    final now = DateTime.now().toUtc();
    await _database.transaction(() async {
      for (final summary in result.closedBalances) {
        await _persistMonthlyBalance(
          householdId: householdId,
          month: month,
          summary: summary,
          now: now,
        );
        await _persistMonthlyBalance(
          householdId: householdId,
          month: result.nextMonth,
          summary: MonthlyAccountSummary(
            accountId: summary.accountId,
            month: result.nextMonth,
            openingBalanceMinor: summary.closingBalanceMinor,
            totalIncomeMinor: 0,
            totalExpenseMinor: 0,
            transferInMinor: 0,
            transferOutMinor: 0,
          ),
          now: now,
        );
      }
      await _database.upsertMonthlyClosure(
        MonthlyClosuresCompanion.insert(
          id: _balanceId(householdId, month, 'closure'),
          householdId: householdId,
          month: month,
          isClosed: true,
          closedBy: Value(userId),
          closedAt: Value(now),
          createdAt: now,
          updatedAt: now,
        ),
      );
    });

    for (final summary in result.closedBalances) {
      await _enqueueMonthlyBalance(
        householdId: householdId,
        month: month,
        summary: summary,
        now: now,
      );
      await _enqueueMonthlyBalance(
        householdId: householdId,
        month: result.nextMonth,
        summary: MonthlyAccountSummary(
          accountId: summary.accountId,
          month: result.nextMonth,
          openingBalanceMinor: summary.closingBalanceMinor,
          totalIncomeMinor: 0,
          totalExpenseMinor: 0,
          transferInMinor: 0,
          transferOutMinor: 0,
        ),
        now: now,
      );
    }
    await _enqueue(
      'monthly_closures',
      _balanceId(householdId, month, 'closure'),
      {
        'id': _balanceId(householdId, month, 'closure'),
        'household_id': householdId,
        'month': month,
        'is_closed': true,
        'closed_by': userId,
        'closed_at': now.toIso8601String(),
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      },
    );

    return result;
  }

  Future<void> _seedDefaultAccountsAndCategories({
    required String householdId,
    required String userId,
    required DateTime now,
  }) async {
    for (final account in [
      ('Cash', FinanceAccountType.cash),
      ('KPay', FinanceAccountType.kpay),
      ('Banking', FinanceAccountType.banking),
    ]) {
      final id = _uuid.v4();
      await _database.upsertAccount(
        AccountsCompanion.insert(
          id: id,
          householdId: householdId,
          name: account.$1,
          type: account.$2.name,
          isActive: true,
          createdBy: userId,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _enqueue('accounts', id, {
        'id': id,
        'household_id': householdId,
        'name': account.$1,
        'type': account.$2.name,
        'is_active': true,
        'created_by': userId,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      }, processImmediately: false);
    }

    for (final category in [
      ('Salary', FinanceCategoryType.income),
      ('Food', FinanceCategoryType.expense),
      ('Transport', FinanceCategoryType.expense),
      ('Bills', FinanceCategoryType.expense),
      (groceryShoppingCategoryName, FinanceCategoryType.expense),
    ]) {
      final id = _uuid.v4();
      await _database.upsertCategory(
        CategoriesCompanion.insert(
          id: id,
          householdId: householdId,
          name: category.$1,
          type: category.$2.name,
          isActive: true,
          createdBy: userId,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _enqueue('categories', id, {
        'id': id,
        'household_id': householdId,
        'name': category.$1,
        'type': category.$2.name,
        'is_active': true,
        'created_by': userId,
        'created_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      }, processImmediately: false);
    }
  }

  /// Re-queues all local rows for [householdId] so they can be uploaded again.
  Future<void> requeueHouseholdForSync(
    String householdId, {
    bool processImmediately = true,
  }) async {
    final households = await _database.getHouseholds();
    final household = households
        .where((row) => row.id == householdId)
        .firstOrNull;
    if (household == null) {
      return;
    }

    final members = await _database.getHouseholdMembers(householdId);
    final accounts = await _database.getAccounts(householdId);
    final categories = await _database.getCategories(householdId);
    final transactions = await _database.getAllTransactions(householdId);
    final closures = await _database.getMonthlyClosures(householdId);
    final balances = await _database.getAllMonthlyBalances(householdId);

    await _enqueue('households', household.id, {
      'id': household.id,
      'name': household.name,
      'owner_id': household.ownerId,
      'created_at': household.createdAt.toIso8601String(),
      'updated_at': household.updatedAt.toIso8601String(),
      if (household.deletedAt != null)
        'deleted_at': household.deletedAt!.toIso8601String(),
    }, processImmediately: false);

    for (final member in members) {
      await _enqueue('household_members', member.id, {
        'id': member.id,
        'household_id': member.householdId,
        'user_id': member.userId,
        'role': member.role,
        if (member.displayName != null) 'display_name': member.displayName,
        if (member.email != null) 'email': member.email,
        'joined_at': member.joinedAt.toIso8601String(),
        'created_at': member.createdAt.toIso8601String(),
        'updated_at': member.updatedAt.toIso8601String(),
        if (member.invitedBy != null) 'invited_by': member.invitedBy,
        if (member.deletedAt != null)
          'deleted_at': member.deletedAt!.toIso8601String(),
      }, processImmediately: false);
    }

    for (final account in accounts) {
      await _enqueue('accounts', account.id, {
        'id': account.id,
        'household_id': account.householdId,
        'name': account.name,
        'type': account.type,
        'is_active': account.isActive,
        'created_by': account.createdBy,
        'created_at': account.createdAt.toIso8601String(),
        'updated_at': account.updatedAt.toIso8601String(),
        if (account.deletedAt != null)
          'deleted_at': account.deletedAt!.toIso8601String(),
      }, processImmediately: false);
    }

    for (final category in categories) {
      await _enqueue('categories', category.id, {
        'id': category.id,
        'household_id': category.householdId,
        'name': category.name,
        'type': category.type,
        'is_active': category.isActive,
        'created_by': category.createdBy,
        'created_at': category.createdAt.toIso8601String(),
        'updated_at': category.updatedAt.toIso8601String(),
        if (category.deletedAt != null)
          'deleted_at': category.deletedAt!.toIso8601String(),
      }, processImmediately: false);
    }

    for (final transaction in transactions) {
      await _enqueue('transactions', transaction.id, {
        'id': transaction.id,
        'household_id': transaction.householdId,
        'type': transaction.type,
        'occurred_on': transaction.occurredOn
            .toIso8601String()
            .split('T')
            .first,
        'month': transaction.month,
        'amount_minor': transaction.amountMinor,
        'account_id': transaction.accountId,
        'from_account_id': transaction.fromAccountId,
        'to_account_id': transaction.toAccountId,
        'category_id': transaction.categoryId,
        'note': transaction.note,
        'created_by': transaction.createdBy,
        'created_at': transaction.createdAt.toIso8601String(),
        'updated_at': transaction.updatedAt.toIso8601String(),
        if (transaction.deletedAt != null)
          'deleted_at': transaction.deletedAt!.toIso8601String(),
      }, processImmediately: false);
    }

    for (final balance in balances) {
      final remoteId = _balanceId(
        balance.householdId,
        balance.month,
        balance.accountId,
      );
      await _enqueue('monthly_account_balances', remoteId, {
        'id': remoteId,
        'household_id': balance.householdId,
        'account_id': balance.accountId,
        'month': balance.month,
        'opening_balance_minor': balance.openingBalanceMinor,
        'total_income_minor': balance.totalIncomeMinor,
        'total_expense_minor': balance.totalExpenseMinor,
        'transfer_in_minor': balance.transferInMinor,
        'transfer_out_minor': balance.transferOutMinor,
        'closing_balance_minor': balance.closingBalanceMinor,
        'created_at': balance.createdAt.toIso8601String(),
        'updated_at': balance.updatedAt.toIso8601String(),
      }, processImmediately: false);
    }

    for (final closure in closures) {
      final remoteId = _balanceId(
        closure.householdId,
        closure.month,
        'closure',
      );
      await _enqueue('monthly_closures', remoteId, {
        'id': remoteId,
        'household_id': closure.householdId,
        'month': closure.month,
        'is_closed': closure.isClosed,
        'closed_by': closure.closedBy,
        'closed_at': closure.closedAt?.toIso8601String(),
        'created_at': closure.createdAt.toIso8601String(),
        'updated_at': closure.updatedAt.toIso8601String(),
      }, processImmediately: false);
    }

    if (processImmediately) {
      await _syncService?.processPendingQueue();
    }
  }

  Future<Map<String, int>> _openingBalancesForMonth({
    required String householdId,
    required String month,
    required List<Account> accounts,
  }) async {
    final balances = await _database.getMonthlyBalances(
      householdId: householdId,
      month: month,
    );
    return {
      for (final account in accounts) account.id: 0,
      for (final balance in balances)
        balance.accountId: balance.openingBalanceMinor,
    };
  }

  Future<void> _persistMonthlyBalance({
    required String householdId,
    required String month,
    required MonthlyAccountSummary summary,
    required DateTime now,
  }) async {
    final id = _balanceId(householdId, month, summary.accountId);
    await _database.upsertMonthlyAccountBalance(
      MonthlyAccountBalancesCompanion.insert(
        id: id,
        householdId: householdId,
        accountId: summary.accountId,
        month: month,
        openingBalanceMinor: summary.openingBalanceMinor,
        totalIncomeMinor: summary.totalIncomeMinor,
        totalExpenseMinor: summary.totalExpenseMinor,
        transferInMinor: summary.transferInMinor,
        transferOutMinor: summary.transferOutMinor,
        closingBalanceMinor: summary.closingBalanceMinor,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> _enqueueMonthlyBalance({
    required String householdId,
    required String month,
    required MonthlyAccountSummary summary,
    required DateTime now,
  }) async {
    final id = _balanceId(householdId, month, summary.accountId);
    await _enqueue('monthly_account_balances', id, {
      'id': id,
      'household_id': householdId,
      'account_id': summary.accountId,
      'month': month,
      'opening_balance_minor': summary.openingBalanceMinor,
      'total_income_minor': summary.totalIncomeMinor,
      'total_expense_minor': summary.totalExpenseMinor,
      'transfer_in_minor': summary.transferInMinor,
      'transfer_out_minor': summary.transferOutMinor,
      'closing_balance_minor': summary.closingBalanceMinor,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
    });
  }

  Future<void> _throwIfMonthClosed({
    required String householdId,
    required String month,
  }) async {
    final isClosed = await _database.isMonthClosed(
      householdId: householdId,
      month: month,
    );
    throwIfMonthClosed(isClosed: isClosed);
  }

  Future<void> _throwIfNotHouseholdOwner({
    required String householdId,
    required String userId,
  }) async {
    final isOwner = await _database.isHouseholdOwner(
      householdId: householdId,
      userId: userId,
    );
    if (!isOwner) {
      throw StateError('Only the household owner can do that.');
    }
  }

  Future<void> _throwIfCannotMutateTransaction({
    required String householdId,
    required String userId,
    required String createdBy,
  }) async {
    final isOwner = await _database.isHouseholdOwner(
      householdId: householdId,
      userId: userId,
    );
    if (!isOwner && createdBy != userId) {
      throw StateError('You can only change transactions you added.');
    }
  }

  /// Recomputes owner aggregates from local transactions, or applies a member
  /// delta so household dashboard totals stay current offline.
  Future<void> _refreshAggregatesAfterWrite({
    required String householdId,
    required String userId,
    FinanceTransaction? previous,
    FinanceTransaction? next,
  }) async {
    final months = <String>{
      if (previous != null) previous.month,
      if (next != null) next.month,
    };
    final isOwner = await _database.isHouseholdOwner(
      householdId: householdId,
      userId: userId,
    );
    if (isOwner) {
      for (final month in months) {
        await recomputeMonthAggregatesFromLocalTransactions(
          householdId: householdId,
          month: month,
        );
      }
      return;
    }

    if (previous != null) {
      await _applyMemberAggregateDelta(previous, sign: -1);
    }
    if (next != null) {
      await _applyMemberAggregateDelta(next, sign: 1);
    }
  }

  /// Rebuilds local month aggregates from every local household transaction.
  Future<void> recomputeMonthAggregatesFromLocalTransactions({
    required String householdId,
    required String month,
  }) async {
    final now = DateTime.now().toUtc();
    final accounts = await _database.getAccounts(householdId);
    final transactions = await _database.getTransactions(
      householdId: householdId,
      month: month,
    );

    final accountTotals = <String, _MutableAggregateAccount>{
      for (final account in accounts) account.id: _MutableAggregateAccount(),
    };
    final categoryTotals = <String, int>{};
    final memberTotals = <String, _MutableAggregateMember>{};

    for (final transaction in transactions) {
      final member = memberTotals.putIfAbsent(
        transaction.createdBy,
        _MutableAggregateMember.new,
      );
      switch (FinanceTransactionType.values.byName(transaction.type)) {
        case FinanceTransactionType.income:
          final accountId = transaction.accountId;
          if (accountId != null) {
            accountTotals[accountId]?.income += transaction.amountMinor;
          }
          member.income += transaction.amountMinor;
          final categoryId = transaction.categoryId;
          if (categoryId != null) {
            categoryTotals.update(
              categoryId,
              (value) => value + transaction.amountMinor,
              ifAbsent: () => transaction.amountMinor,
            );
          }
        case FinanceTransactionType.expense:
          final accountId = transaction.accountId;
          if (accountId != null) {
            accountTotals[accountId]?.expense += transaction.amountMinor;
          }
          member.expense += transaction.amountMinor;
          final categoryId = transaction.categoryId;
          if (categoryId != null) {
            categoryTotals.update(
              categoryId,
              (value) => value + transaction.amountMinor,
              ifAbsent: () => transaction.amountMinor,
            );
          }
        case FinanceTransactionType.transfer:
          final fromAccountId = transaction.fromAccountId;
          final toAccountId = transaction.toAccountId;
          if (fromAccountId != null) {
            accountTotals[fromAccountId]?.transferOut +=
                transaction.amountMinor;
          }
          if (toAccountId != null) {
            accountTotals[toAccountId]?.transferIn += transaction.amountMinor;
          }
      }
    }

    await _database.replaceMonthAggregates(
      householdId: householdId,
      month: month,
      accountTotals: [
        for (final account in accounts)
          HouseholdMonthAccountTotalsCompanion.insert(
            id: _aggregateId(householdId, month, 'account:${account.id}'),
            householdId: householdId,
            accountId: account.id,
            month: month,
            totalIncomeMinor: accountTotals[account.id]!.income,
            totalExpenseMinor: accountTotals[account.id]!.expense,
            transferInMinor: accountTotals[account.id]!.transferIn,
            transferOutMinor: accountTotals[account.id]!.transferOut,
            createdAt: now,
            updatedAt: now,
          ),
      ],
      categoryTotals: [
        for (final entry in categoryTotals.entries)
          HouseholdMonthCategoryTotalsCompanion.insert(
            id: _aggregateId(householdId, month, 'category:${entry.key}'),
            householdId: householdId,
            categoryId: entry.key,
            month: month,
            amountMinor: entry.value,
            createdAt: now,
            updatedAt: now,
          ),
      ],
      memberTotals: [
        for (final entry in memberTotals.entries)
          HouseholdMonthMemberTotalsCompanion.insert(
            id: _aggregateId(householdId, month, 'member:${entry.key}'),
            householdId: householdId,
            userId: entry.key,
            month: month,
            totalIncomeMinor: entry.value.income,
            totalExpenseMinor: entry.value.expense,
            createdAt: now,
            updatedAt: now,
          ),
      ],
    );
  }

  Future<void> _applyMemberAggregateDelta(
    FinanceTransaction transaction, {
    required int sign,
  }) async {
    final now = DateTime.now().toUtc();
    final householdId = transaction.householdId;
    final month = transaction.month;
    final amount = transaction.amountMinor * sign;
    final type = FinanceTransactionType.values.byName(transaction.type);

    Future<void> bumpAccount({
      required String accountId,
      int income = 0,
      int expense = 0,
      int transferIn = 0,
      int transferOut = 0,
    }) async {
      final existing = (await _database.getMonthAccountTotals(
        householdId: householdId,
        month: month,
      )).where((row) => row.accountId == accountId).firstOrNull;
      await _database.upsertMonthAccountTotal(
        HouseholdMonthAccountTotalsCompanion.insert(
          id:
              existing?.id ??
              _aggregateId(householdId, month, 'account:$accountId'),
          householdId: householdId,
          accountId: accountId,
          month: month,
          totalIncomeMinor: (existing?.totalIncomeMinor ?? 0) + income,
          totalExpenseMinor: (existing?.totalExpenseMinor ?? 0) + expense,
          transferInMinor: (existing?.transferInMinor ?? 0) + transferIn,
          transferOutMinor: (existing?.transferOutMinor ?? 0) + transferOut,
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        ),
      );
    }

    switch (type) {
      case FinanceTransactionType.income:
        if (transaction.accountId != null) {
          await bumpAccount(accountId: transaction.accountId!, income: amount);
        }
      case FinanceTransactionType.expense:
        if (transaction.accountId != null) {
          await bumpAccount(accountId: transaction.accountId!, expense: amount);
        }
      case FinanceTransactionType.transfer:
        if (transaction.fromAccountId != null) {
          await bumpAccount(
            accountId: transaction.fromAccountId!,
            transferOut: amount,
          );
        }
        if (transaction.toAccountId != null) {
          await bumpAccount(
            accountId: transaction.toAccountId!,
            transferIn: amount,
          );
        }
    }

    if (transaction.categoryId != null &&
        (type == FinanceTransactionType.income ||
            type == FinanceTransactionType.expense)) {
      final existing = (await _database.getMonthCategoryTotals(
        householdId: householdId,
        month: month,
      )).where((row) => row.categoryId == transaction.categoryId).firstOrNull;
      await _database.upsertMonthCategoryTotal(
        HouseholdMonthCategoryTotalsCompanion.insert(
          id:
              existing?.id ??
              _aggregateId(
                householdId,
                month,
                'category:${transaction.categoryId}',
              ),
          householdId: householdId,
          categoryId: transaction.categoryId!,
          month: month,
          amountMinor: (existing?.amountMinor ?? 0) + amount,
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        ),
      );
    }
  }

  String _aggregateId(String householdId, String month, String key) {
    return _uuid.v5(Namespace.url.value, '$householdId/$month/$key');
  }

  Future<void> _enqueue(
    String tableName,
    String recordId,
    Map<String, Object?> payload, {
    bool processImmediately = true,
  }) async {
    final now = DateTime.now().toUtc();
    await _database.enqueueSyncItem(
      SyncQueueItemsCompanion.insert(
        id: _uuid.v4(),
        remoteTableName: tableName,
        recordId: recordId,
        operation: 'upsert',
        payloadJson: jsonEncode(payload),
        createdAt: now,
      ),
    );
    if (processImmediately && _syncService != null) {
      await _syncService.processPendingQueue();
    }
  }

  /// Deterministic UUID for monthly balance/closure rows (Supabase `id` is uuid).
  String _balanceId(String householdId, String month, String accountId) {
    return _uuid.v5(Namespace.url.value, '$householdId/$month/$accountId');
  }
}

class _MutableAggregateAccount {
  int income = 0;
  int expense = 0;
  int transferIn = 0;
  int transferOut = 0;
}

class _MutableAggregateMember {
  int income = 0;
  int expense = 0;
}

/// Provides the finance repository.
final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  return FinanceRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(syncServiceProvider),
  );
});
