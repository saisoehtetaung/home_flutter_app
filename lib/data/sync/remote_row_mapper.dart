import 'package:drift/drift.dart';

import '../local/app_database.dart';

/// Maps Supabase JSON rows into local Drift upserts.
class RemoteRowMapper {
  RemoteRowMapper._();

  /// Applies a remote household row to the local database.
  static Future<void> applyHousehold(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertHousehold(
      HouseholdsCompanion(
        id: Value(row['id'] as String),
        name: Value(row['name'] as String),
        ownerId: Value(row['owner_id'] as String),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
        deletedAt: Value(_parseNullableDateTime(row['deleted_at'])),
      ),
    );
  }

  /// Applies a remote household member row to the local database.
  static Future<void> applyHouseholdMember(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertHouseholdMember(
      HouseholdMembersCompanion(
        id: Value(row['id'] as String),
        householdId: Value(row['household_id'] as String),
        userId: Value(row['user_id'] as String),
        role: Value(row['role'] as String),
        displayName: Value(row['display_name'] as String?),
        email: Value(row['email'] as String?),
        invitedBy: Value(row['invited_by'] as String?),
        joinedAt: Value(_parseDateTime(row['joined_at'])),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
        deletedAt: Value(_parseNullableDateTime(row['deleted_at'])),
      ),
    );
  }

  /// Applies a remote account row to the local database.
  static Future<void> applyAccount(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertAccount(
      AccountsCompanion(
        id: Value(row['id'] as String),
        householdId: Value(row['household_id'] as String),
        name: Value(row['name'] as String),
        type: Value(row['type'] as String),
        isActive: Value(row['is_active'] as bool? ?? true),
        createdBy: Value(row['created_by'] as String),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
        deletedAt: Value(_parseNullableDateTime(row['deleted_at'])),
      ),
    );
  }

  /// Applies a remote category row to the local database.
  static Future<void> applyCategory(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertCategory(
      CategoriesCompanion(
        id: Value(row['id'] as String),
        householdId: Value(row['household_id'] as String),
        name: Value(row['name'] as String),
        type: Value(row['type'] as String),
        isActive: Value(row['is_active'] as bool? ?? true),
        createdBy: Value(row['created_by'] as String),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
        deletedAt: Value(_parseNullableDateTime(row['deleted_at'])),
      ),
    );
  }

  /// Applies a remote transaction row to the local database.
  static Future<void> applyTransaction(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertFinanceTransaction(
      FinanceTransactionsCompanion(
        id: Value(row['id'] as String),
        householdId: Value(row['household_id'] as String),
        type: Value(row['type'] as String),
        occurredOn: Value(_parseDate(row['occurred_on'])),
        month: Value(row['month'] as String),
        amountMinor: Value((row['amount_minor'] as num).toInt()),
        accountId: Value(row['account_id'] as String?),
        fromAccountId: Value(row['from_account_id'] as String?),
        toAccountId: Value(row['to_account_id'] as String?),
        categoryId: Value(row['category_id'] as String?),
        note: Value(row['note'] as String?),
        createdBy: Value(row['created_by'] as String),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
        deletedAt: Value(_parseNullableDateTime(row['deleted_at'])),
      ),
    );
  }

  /// Applies a remote monthly closure row to the local database.
  static Future<void> applyMonthlyClosure(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertMonthlyClosure(
      MonthlyClosuresCompanion(
        id: Value(row['id'] as String),
        householdId: Value(row['household_id'] as String),
        month: Value(row['month'] as String),
        isClosed: Value(row['is_closed'] as bool? ?? false),
        closedBy: Value(row['closed_by'] as String?),
        closedAt: Value(_parseNullableDateTime(row['closed_at'])),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
      ),
    );
  }

  /// Applies a remote monthly balance row to the local database.
  static Future<void> applyMonthlyBalance(
    AppDatabase database,
    Map<String, dynamic> row,
  ) {
    return database.upsertMonthlyAccountBalance(
      MonthlyAccountBalancesCompanion(
        id: Value(row['id'] as String),
        householdId: Value(row['household_id'] as String),
        accountId: Value(row['account_id'] as String),
        month: Value(row['month'] as String),
        openingBalanceMinor: Value(
          (row['opening_balance_minor'] as num).toInt(),
        ),
        totalIncomeMinor: Value((row['total_income_minor'] as num).toInt()),
        totalExpenseMinor: Value((row['total_expense_minor'] as num).toInt()),
        transferInMinor: Value((row['transfer_in_minor'] as num).toInt()),
        transferOutMinor: Value((row['transfer_out_minor'] as num).toInt()),
        closingBalanceMinor: Value(
          (row['closing_balance_minor'] as num).toInt(),
        ),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
      ),
    );
  }

  /// Applies a remote household month account total row.
  static Future<void> applyMonthAccountTotal(
    AppDatabase database,
    Map<String, dynamic> row,
  ) async {
    final householdId = row['household_id'] as String;
    final accountId = row['account_id'] as String;
    final month = row['month'] as String;
    final existing = (await database.getMonthAccountTotals(
      householdId: householdId,
      month: month,
    )).where((item) => item.accountId == accountId).firstOrNull;
    await database.upsertMonthAccountTotal(
      HouseholdMonthAccountTotalsCompanion(
        id: Value(existing?.id ?? row['id'] as String),
        householdId: Value(householdId),
        accountId: Value(accountId),
        month: Value(month),
        totalIncomeMinor: Value((row['total_income_minor'] as num).toInt()),
        totalExpenseMinor: Value((row['total_expense_minor'] as num).toInt()),
        transferInMinor: Value((row['transfer_in_minor'] as num).toInt()),
        transferOutMinor: Value((row['transfer_out_minor'] as num).toInt()),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
      ),
    );
  }

  /// Applies a remote household month category total row.
  static Future<void> applyMonthCategoryTotal(
    AppDatabase database,
    Map<String, dynamic> row,
  ) async {
    final householdId = row['household_id'] as String;
    final categoryId = row['category_id'] as String;
    final month = row['month'] as String;
    final existing = (await database.getMonthCategoryTotals(
      householdId: householdId,
      month: month,
    )).where((item) => item.categoryId == categoryId).firstOrNull;
    await database.upsertMonthCategoryTotal(
      HouseholdMonthCategoryTotalsCompanion(
        id: Value(existing?.id ?? row['id'] as String),
        householdId: Value(householdId),
        categoryId: Value(categoryId),
        month: Value(month),
        amountMinor: Value((row['amount_minor'] as num).toInt()),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
      ),
    );
  }

  /// Applies a remote household month member total row.
  static Future<void> applyMonthMemberTotal(
    AppDatabase database,
    Map<String, dynamic> row,
  ) async {
    final householdId = row['household_id'] as String;
    final userId = row['user_id'] as String;
    final month = row['month'] as String;
    final existing = (await database.getMonthMemberTotals(
      householdId: householdId,
      month: month,
    )).where((item) => item.userId == userId).firstOrNull;
    await database.upsertMonthMemberTotal(
      HouseholdMonthMemberTotalsCompanion(
        id: Value(existing?.id ?? row['id'] as String),
        householdId: Value(householdId),
        userId: Value(userId),
        month: Value(month),
        totalIncomeMinor: Value((row['total_income_minor'] as num).toInt()),
        totalExpenseMinor: Value((row['total_expense_minor'] as num).toInt()),
        createdAt: Value(_parseDateTime(row['created_at'])),
        updatedAt: Value(_parseDateTime(row['updated_at'])),
      ),
    );
  }

  static DateTime _parseDateTime(Object? value) {
    if (value == null) {
      return DateTime.now().toUtc();
    }
    return DateTime.parse(value.toString()).toUtc();
  }

  static DateTime? _parseNullableDateTime(Object? value) {
    if (value == null) {
      return null;
    }
    return DateTime.parse(value.toString()).toUtc();
  }

  static DateTime _parseDate(Object? value) {
    final text = value.toString();
    if (text.contains('T')) {
      return DateTime.parse(text);
    }
    return DateTime.parse('${text}T00:00:00');
  }
}
