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
    SyncQueueItems,
  ],
)
class AppDatabase extends _$AppDatabase {
  /// Creates the app database.
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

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
              (table) =>
                  table.userId.equals(userId) & table.deletedAt.isNull(),
            ))
            .get();
    final memberHouseholdIds = memberRows.map((row) => row.householdId).toSet();

    final rows =
        await (select(households)..where(
              (table) => table.deletedAt.isNull(),
            ))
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
  Stream<List<FinanceTransaction>> watchTransactions({
    required String householdId,
    required String month,
  }) {
    return (select(financeTransactions)
          ..where(
            (table) =>
                table.householdId.equals(householdId) &
                table.month.equals(month) &
                table.deletedAt.isNull(),
          )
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
    return (select(financeTransactions)..where(
          (table) => table.id.equals(id) & table.deletedAt.isNull(),
        ))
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
