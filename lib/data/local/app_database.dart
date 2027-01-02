import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

/// Local SQLite database used for offline-first finance data.
@DriftDatabase(
  tables: [
    Households,
    HouseholdMembers,
    Accounts,
    Categories,
    FinanceTransactions,
    MonthlyClosures,
    MonthlyAccountBalances,
    HouseholdMonthAccountTotals,
    HouseholdMonthCategoryTotals,
    HouseholdMonthMemberTotals,
    SyncQueueItems,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Creates the app database.
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        await migrator.addColumn(
          householdMembers,
          householdMembers.displayName,
        );
        await migrator.addColumn(householdMembers, householdMembers.email);
        await migrator.createTable(householdMonthAccountTotals);
        await migrator.createTable(householdMonthCategoryTotals);
        await migrator.createTable(householdMonthMemberTotals);
      }
    },
  );

  /// Watches all active households available on this device.
  Stream<List<Household>> watchHouseholds() {
    return (select(
      households,
    )..where((table) => table.deletedAt.isNull())).watch();
  }

  /// Returns all active households available on this device.
  Future<List<Household>> getHouseholds() {
    return (select(
      households,
    )..where((table) => table.deletedAt.isNull())).get();
  }

  /// Returns active households the [userId] owns or belongs to.
  Future<List<Household>> getHouseholdsForUser(String userId) async {
    final memberRows =
        await (select(householdMembers)..where(
              (table) => table.userId.equals(userId) & table.deletedAt.isNull(),
            ))
            .get();
    final memberHouseholdIds = memberRows.map((row) => row.householdId).toSet();

    final rows =
        await (select(households)
              ..where((table) => table.deletedAt.isNull())
              ..orderBy([(table) => OrderingTerm.asc(table.createdAt)]))
            .get();

    return rows
        .where(
          (household) =>
              household.ownerId == userId ||
              memberHouseholdIds.contains(household.id),
        )
        .toList();
  }

  /// Watches active accounts for a household.
  Stream<List<Account>> watchAccounts(String householdId) {
    return (select(accounts)
          ..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.deletedAt.isNull(),
          )
          ..orderBy([(table) => OrderingTerm.asc(table.name)]))
        .watch();
  }

  /// Watches active categories for a household.
  Stream<List<Category>> watchCategories(String householdId) {
    return (select(categories)
          ..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.deletedAt.isNull(),
          )
          ..orderBy([(table) => OrderingTerm.asc(table.name)]))
        .watch();
  }

  /// Watches active transactions for a household and month.
  ///
  /// When [createdBy] is set, only that author's transactions are returned.
  Stream<List<FinanceTransaction>> watchTransactions({
    required String householdId,
    required String month,
    String? createdBy,
  }) {
    return (select(financeTransactions)
          ..where((table) {
            var predicate =
                table.householdId.equals(householdId) &
                table.month.equals(month) &
                table.deletedAt.isNull();
            if (createdBy != null) {
              predicate = predicate & table.createdBy.equals(createdBy);
            }
            return predicate;
          })
          ..orderBy([(table) => OrderingTerm.desc(table.occurredOn)]))
        .watch();
  }

  /// Watches monthly account balances for a household and month.
  Stream<List<MonthlyAccountBalance>> watchMonthlyBalances({
    required String householdId,
    required String month,
  }) {
    return (select(monthlyAccountBalances)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .watch();
  }

  /// Returns active categories for a household.
  Future<List<Category>> getCategories(String householdId) {
    return (select(categories)..where(
          (table) =>
              table.householdId.equals(householdId) & table.deletedAt.isNull(),
        ))
        .get();
  }

  /// Returns a single transaction by id.
  Future<FinanceTransaction?> getTransactionById(String id) {
    return (select(financeTransactions)
          ..where((table) => table.id.equals(id) & table.deletedAt.isNull()))
        .getSingleOrNull();
  }

  /// Returns active household members for a household.
  Future<List<HouseholdMember>> getHouseholdMembers(String householdId) {
    return (select(householdMembers)..where(
          (table) =>
              table.householdId.equals(householdId) & table.deletedAt.isNull(),
        ))
        .get();
  }

  /// Watches active household members for a household.
  Stream<List<HouseholdMember>> watchHouseholdMembers(String householdId) {
    return (select(householdMembers)
          ..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.deletedAt.isNull(),
          )
          ..orderBy([(table) => OrderingTerm.asc(table.displayName)]))
        .watch();
  }

  /// Returns the active membership row for [userId] in [householdId].
  Future<HouseholdMember?> getMembership({
    required String householdId,
    required String userId,
  }) {
    return (select(householdMembers)..where(
          (table) =>
              table.householdId.equals(householdId) &
              table.userId.equals(userId) &
              table.deletedAt.isNull(),
        ))
        .getSingleOrNull();
  }

  /// Returns true when [userId] is the owner of [householdId].
  Future<bool> isHouseholdOwner({
    required String householdId,
    required String userId,
  }) async {
    final household =
        await (select(households)..where(
              (table) =>
                  table.id.equals(householdId) & table.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (household?.ownerId == userId) {
      return true;
    }
    final membership = await getMembership(
      householdId: householdId,
      userId: userId,
    );
    return membership?.role == 'owner';
  }

  /// Returns all active transactions for a household.
  Future<List<FinanceTransaction>> getAllTransactions(String householdId) {
    return (select(financeTransactions)..where(
          (table) =>
              table.householdId.equals(householdId) & table.deletedAt.isNull(),
        ))
        .get();
  }

  /// Returns all monthly closures for a household.
  Future<List<MonthlyClosure>> getMonthlyClosures(String householdId) {
    return (select(
      monthlyClosures,
    )..where((table) => table.householdId.equals(householdId))).get();
  }

  /// Returns all monthly account balances for a household.
  Future<List<MonthlyAccountBalance>> getAllMonthlyBalances(
    String householdId,
  ) {
    return (select(
      monthlyAccountBalances,
    )..where((table) => table.householdId.equals(householdId))).get();
  }

  /// Returns active accounts for balance calculations.
  Future<List<Account>> getAccounts(String householdId) {
    return (select(accounts)..where(
          (table) =>
              table.householdId.equals(householdId) & table.deletedAt.isNull(),
        ))
        .get();
  }

  /// Returns active transactions for a month.
  Future<List<FinanceTransaction>> getTransactions({
    required String householdId,
    required String month,
  }) {
    return (select(financeTransactions)..where(
          (table) =>
              table.householdId.equals(householdId) &
              table.month.equals(month) &
              table.deletedAt.isNull(),
        ))
        .get();
  }

  /// Watches live household account totals for a month.
  Stream<List<HouseholdMonthAccountTotal>> watchMonthAccountTotals({
    required String householdId,
    required String month,
  }) {
    return (select(householdMonthAccountTotals)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .watch();
  }

  /// Watches live household category totals for a month.
  Stream<List<HouseholdMonthCategoryTotal>> watchMonthCategoryTotals({
    required String householdId,
    required String month,
  }) {
    return (select(householdMonthCategoryTotals)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .watch();
  }

  /// Watches live per-member totals for a month.
  Stream<List<HouseholdMonthMemberTotal>> watchMonthMemberTotals({
    required String householdId,
    required String month,
  }) {
    return (select(householdMonthMemberTotals)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .watch();
  }

  /// Returns live household account totals for a month.
  Future<List<HouseholdMonthAccountTotal>> getMonthAccountTotals({
    required String householdId,
    required String month,
  }) {
    return (select(householdMonthAccountTotals)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .get();
  }

  /// Returns live household category totals for a month.
  Future<List<HouseholdMonthCategoryTotal>> getMonthCategoryTotals({
    required String householdId,
    required String month,
  }) {
    return (select(householdMonthCategoryTotals)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .get();
  }

  /// Returns live per-member totals for a month.
  Future<List<HouseholdMonthMemberTotal>> getMonthMemberTotals({
    required String householdId,
    required String month,
  }) {
    return (select(householdMonthMemberTotals)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .get();
  }

  /// Returns saved account balances for a month.
  Future<List<MonthlyAccountBalance>> getMonthlyBalances({
    required String householdId,
    required String month,
  }) {
    return (select(monthlyAccountBalances)..where(
          (table) =>
              table.householdId.equals(householdId) & table.month.equals(month),
        ))
        .get();
  }

  /// Returns the most recently closed month for a household, if any.
  Future<String?> getLastClosedMonth(String householdId) async {
    final closures =
        await (select(monthlyClosures)
              ..where(
                (table) =>
                    table.householdId.equals(householdId) &
                    table.isClosed.equals(true),
              )
              ..orderBy([(table) => OrderingTerm.desc(table.month)]))
            .get();
    return closures.isEmpty ? null : closures.first.month;
  }

  /// Returns the earliest transaction month for a household, if any.
  Future<String?> getEarliestTransactionMonth(String householdId) async {
    final transactions =
        await (select(financeTransactions)
              ..where(
                (table) =>
                    table.householdId.equals(householdId) &
                    table.deletedAt.isNull(),
              )
              ..orderBy([(table) => OrderingTerm.asc(table.month)])
              ..limit(1))
            .get();
    return transactions.isEmpty ? null : transactions.first.month;
  }

  /// Returns active transactions between two month buckets, inclusive.
  Future<List<FinanceTransaction>> getTransactionsInRange({
    required String householdId,
    required String startMonth,
    required String endMonth,
  }) {
    return (select(financeTransactions)..where(
          (table) =>
              table.householdId.equals(householdId) &
              table.month.isBiggerOrEqualValue(startMonth) &
              table.month.isSmallerOrEqualValue(endMonth) &
              table.deletedAt.isNull(),
        ))
        .get();
  }

  /// Returns true when a household month has already been closed.
  Future<bool> isMonthClosed({
    required String householdId,
    required String month,
  }) async {
    final closure =
        await (select(monthlyClosures)..where(
              (table) =>
                  table.householdId.equals(householdId) &
                  table.month.equals(month) &
                  table.isClosed.equals(true),
            ))
            .getSingleOrNull();
    return closure != null;
  }

  /// Inserts or updates a household.
  Future<void> upsertHousehold(HouseholdsCompanion row) {
    return into(households).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a household member.
  Future<void> upsertHouseholdMember(HouseholdMembersCompanion row) {
    return into(householdMembers).insertOnConflictUpdate(row);
  }

  /// Inserts or updates an account.
  Future<void> upsertAccount(AccountsCompanion row) {
    return into(accounts).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a category.
  Future<void> upsertCategory(CategoriesCompanion row) {
    return into(categories).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a finance transaction.
  Future<void> upsertFinanceTransaction(FinanceTransactionsCompanion row) {
    return into(financeTransactions).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a monthly closure.
  Future<void> upsertMonthlyClosure(MonthlyClosuresCompanion row) {
    return into(monthlyClosures).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a monthly account balance.
  Future<void> upsertMonthlyAccountBalance(
    MonthlyAccountBalancesCompanion row,
  ) {
    return into(monthlyAccountBalances).insertOnConflictUpdate(row);
  }

  /// Replaces local aggregate rows for one household month.
  Future<void> replaceMonthAggregates({
    required String householdId,
    required String month,
    required List<HouseholdMonthAccountTotalsCompanion> accountTotals,
    required List<HouseholdMonthCategoryTotalsCompanion> categoryTotals,
    required List<HouseholdMonthMemberTotalsCompanion> memberTotals,
  }) async {
    await transaction(() async {
      await (delete(householdMonthAccountTotals)..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.month.equals(month),
          ))
          .go();
      await (delete(householdMonthCategoryTotals)..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.month.equals(month),
          ))
          .go();
      await (delete(householdMonthMemberTotals)..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.month.equals(month),
          ))
          .go();
      for (final row in accountTotals) {
        await into(householdMonthAccountTotals).insertOnConflictUpdate(row);
      }
      for (final row in categoryTotals) {
        await into(householdMonthCategoryTotals).insertOnConflictUpdate(row);
      }
      for (final row in memberTotals) {
        await into(householdMonthMemberTotals).insertOnConflictUpdate(row);
      }
    });
  }

  /// Inserts or updates a household month account total.
  Future<void> upsertMonthAccountTotal(
    HouseholdMonthAccountTotalsCompanion row,
  ) {
    return into(householdMonthAccountTotals).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a household month category total.
  Future<void> upsertMonthCategoryTotal(
    HouseholdMonthCategoryTotalsCompanion row,
  ) {
    return into(householdMonthCategoryTotals).insertOnConflictUpdate(row);
  }

  /// Inserts or updates a household month member total.
  Future<void> upsertMonthMemberTotal(HouseholdMonthMemberTotalsCompanion row) {
    return into(householdMonthMemberTotals).insertOnConflictUpdate(row);
  }

  /// Removes local transactions that [userId] is not allowed to keep.
  Future<void> deleteTransactionsNotCreatedBy({
    required String householdId,
    required String userId,
  }) {
    return (delete(financeTransactions)..where(
          (table) =>
              table.householdId.equals(householdId) &
              table.createdBy.equals(userId).not(),
        ))
        .go();
  }

  /// Soft-deletes a local transaction.
  Future<void> markTransactionDeleted({
    required String transactionId,
    required DateTime deletedAt,
  }) {
    return (update(
      financeTransactions,
    )..where((table) => table.id.equals(transactionId))).write(
      FinanceTransactionsCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Soft-deletes a local household member.
  Future<void> markHouseholdMemberDeleted({
    required String memberId,
    required DateTime deletedAt,
  }) {
    return (update(
      householdMembers,
    )..where((table) => table.id.equals(memberId))).write(
      HouseholdMembersCompanion(
        deletedAt: Value(deletedAt),
        updatedAt: Value(deletedAt),
      ),
    );
  }

  /// Adds a pending sync queue item.
  Future<void> enqueueSyncItem(SyncQueueItemsCompanion row) {
    return into(syncQueueItems).insert(row);
  }

  /// Returns pending sync queue items in creation order.
  Future<List<SyncQueueItem>> getPendingSyncItems() {
    return (select(syncQueueItems)
          ..where((table) => table.syncedAt.isNull())
          ..orderBy([(table) => OrderingTerm.asc(table.createdAt)]))
        .get();
  }

  /// Marks a sync queue item as uploaded.
  Future<void> markSyncItemCompleted(String id, DateTime syncedAt) {
    return (update(syncQueueItems)..where((table) => table.id.equals(id)))
        .write(SyncQueueItemsCompanion(syncedAt: Value(syncedAt)));
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'finance_app',
      native: DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    );
  }
}

/// Shared finance workspace.
class Households extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get ownerId => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Household membership and role.
class HouseholdMembers extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get userId => text()();
  TextColumn get role => text()();
  TextColumn get displayName => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get invitedBy => text().nullable()();
  DateTimeColumn get joinedAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cash, KPay, or banking account.
class Accounts extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  BoolColumn get isActive => boolean()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Income or expense category.
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get name => text()();
  TextColumn get type => text()();
  BoolColumn get isActive => boolean()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Local transaction table.
@DataClassName('FinanceTransaction')
class FinanceTransactions extends Table {
  @override
  String get tableName => 'transactions';

  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get type => text()();
  DateTimeColumn get occurredOn => dateTime()();
  TextColumn get month => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get accountId => text().nullable()();
  TextColumn get fromAccountId => text().nullable()();
  TextColumn get toAccountId => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get note => text().nullable()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Month close status for a household.
class MonthlyClosures extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get month => text()();
  BoolColumn get isClosed => boolean()();
  TextColumn get closedBy => text().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Persisted account balance summary for a month.
class MonthlyAccountBalances extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get accountId => text()();
  TextColumn get month => text()();
  IntColumn get openingBalanceMinor => integer()();
  IntColumn get totalIncomeMinor => integer()();
  IntColumn get totalExpenseMinor => integer()();
  IntColumn get transferInMinor => integer()();
  IntColumn get transferOutMinor => integer()();
  IntColumn get closingBalanceMinor => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Live household account totals used by dashboards without line items.
class HouseholdMonthAccountTotals extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get accountId => text()();
  TextColumn get month => text()();
  IntColumn get totalIncomeMinor => integer()();
  IntColumn get totalExpenseMinor => integer()();
  IntColumn get transferInMinor => integer()();
  IntColumn get transferOutMinor => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Live household category totals used by dashboards without line items.
class HouseholdMonthCategoryTotals extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get categoryId => text()();
  TextColumn get month => text()();
  IntColumn get amountMinor => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Live per-member income and expense totals for the owner dashboard.
class HouseholdMonthMemberTotals extends Table {
  TextColumn get id => text()();
  TextColumn get householdId => text()();
  TextColumn get userId => text()();
  TextColumn get month => text()();
  IntColumn get totalIncomeMinor => integer()();
  IntColumn get totalExpenseMinor => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Local queue item for offline writes that still need to sync to Supabase.
class SyncQueueItems extends Table {
  TextColumn get id => text()();
  TextColumn get remoteTableName => text().named('table_name')();
  TextColumn get recordId => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
