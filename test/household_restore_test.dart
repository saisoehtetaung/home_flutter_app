import 'package:drift/native.dart';
import 'package:finance_app/data/local/app_database.dart';
import 'package:finance_app/data/repositories/finance_repository.dart';
import 'package:finance_app/domain/finance_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late FinanceRepository repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = FinanceRepository(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('getHouseholdsForUser returns the oldest household first', () async {
    const userId = 'user-1';
    final older = DateTime.utc(2026, 1, 1);
    final newer = DateTime.utc(2026, 6, 1);

    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'newer-household',
        name: 'My Household',
        ownerId: userId,
        createdAt: newer,
        updatedAt: newer,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'newer-member',
        householdId: 'newer-household',
        userId: userId,
        role: 'owner',
        joinedAt: newer,
        createdAt: newer,
        updatedAt: newer,
      ),
    );
    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'older-household',
        name: 'Original',
        ownerId: userId,
        createdAt: older,
        updatedAt: older,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'older-member',
        householdId: 'older-household',
        userId: userId,
        role: 'owner',
        joinedAt: older,
        createdAt: older,
        updatedAt: older,
      ),
    );

    final households = await database.getHouseholdsForUser(userId);
    expect(households.map((row) => row.id), [
      'older-household',
      'newer-household',
    ]);
  });

  test('ensureLocalHousehold reuses a restored household', () async {
    const userId = 'user-1';
    final createdAt = DateTime.utc(2026, 1, 1);
    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'restored-household',
        name: 'Original',
        ownerId: userId,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'restored-member',
        householdId: 'restored-household',
        userId: userId,
        role: 'owner',
        joinedAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );

    final householdId = await repository.ensureLocalHousehold(userId: userId);
    expect(householdId, 'restored-household');
    expect(await database.getHouseholdsForUser(userId), hasLength(1));
  });

  test('members cannot change another user\'s transaction', () async {
    const ownerId = 'owner-1';
    const memberId = 'member-1';
    final createdAt = DateTime.utc(2026, 1, 1);
    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'household-1',
        name: 'Home',
        ownerId: ownerId,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'owner-member',
        householdId: 'household-1',
        userId: ownerId,
        role: 'owner',
        joinedAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'member-row',
        householdId: 'household-1',
        userId: memberId,
        role: 'member',
        joinedAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertAccount(
      AccountsCompanion.insert(
        id: 'cash',
        householdId: 'household-1',
        name: 'Cash',
        type: 'cash',
        isActive: true,
        createdBy: ownerId,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertCategory(
      CategoriesCompanion.insert(
        id: 'food',
        householdId: 'household-1',
        name: 'Food',
        type: 'expense',
        isActive: true,
        createdBy: ownerId,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    final transactionId = await repository.addIncomeOrExpenseTransaction(
      householdId: 'household-1',
      type: FinanceTransactionType.expense,
      occurredOn: DateTime.utc(2026, 1, 2),
      amountMinor: 1000,
      accountId: 'cash',
      categoryId: 'food',
      userId: ownerId,
    );

    await expectLater(
      repository.updateIncomeOrExpenseTransaction(
        transactionId: transactionId,
        householdId: 'household-1',
        type: FinanceTransactionType.expense,
        occurredOn: DateTime.utc(2026, 1, 2),
        amountMinor: 2000,
        accountId: 'cash',
        categoryId: 'food',
        userId: memberId,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('ensureLocalHousehold reuses the owned household', () async {
    const userId = 'user-1';
    const ownerId = 'owner-2';
    final older = DateTime.utc(2026, 1, 1);
    final newer = DateTime.utc(2026, 6, 1);

    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'member-household',
        name: 'Other Home',
        ownerId: ownerId,
        createdAt: older,
        updatedAt: older,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'member-row',
        householdId: 'member-household',
        userId: userId,
        role: 'member',
        joinedAt: older,
        createdAt: older,
        updatedAt: older,
      ),
    );
    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'owned-household',
        name: 'My Household',
        ownerId: userId,
        createdAt: newer,
        updatedAt: newer,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'owned-member',
        householdId: 'owned-household',
        userId: userId,
        role: 'owner',
        joinedAt: newer,
        createdAt: newer,
        updatedAt: newer,
      ),
    );

    final householdId = await repository.ensureLocalHousehold(userId: userId);
    expect(householdId, 'owned-household');
    expect(await database.getHouseholdsForUser(userId), hasLength(2));
  });

  test('ensureLocalHousehold uses the preferred household when valid', () async {
    const userId = 'user-1';
    const ownerId = 'owner-2';
    final createdAt = DateTime.utc(2026, 1, 1);

    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'owned-household',
        name: 'My Household',
        ownerId: userId,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'owned-member',
        householdId: 'owned-household',
        userId: userId,
        role: 'owner',
        joinedAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'member-household',
        name: 'Other Home',
        ownerId: ownerId,
        createdAt: createdAt.add(const Duration(days: 1)),
        updatedAt: createdAt.add(const Duration(days: 1)),
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'member-row',
        householdId: 'member-household',
        userId: userId,
        role: 'member',
        joinedAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );

    final householdId = await repository.ensureLocalHousehold(
      userId: userId,
      preferredHouseholdId: 'member-household',
    );
    expect(householdId, 'member-household');
  });

  test('members without an owned household do not create one', () async {
    const userId = 'member-1';
    const ownerId = 'owner-1';
    final createdAt = DateTime.utc(2026, 1, 1);
    await database.upsertHousehold(
      HouseholdsCompanion.insert(
        id: 'household-1',
        name: 'Home',
        ownerId: ownerId,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );
    await database.upsertHouseholdMember(
      HouseholdMembersCompanion.insert(
        id: 'member-row',
        householdId: 'household-1',
        userId: userId,
        role: 'member',
        joinedAt: createdAt,
        createdAt: createdAt,
        updatedAt: createdAt,
      ),
    );

    final householdId = await repository.ensureLocalHousehold(userId: userId);
    expect(householdId, 'household-1');
    expect(await database.getHouseholdsForUser(userId), hasLength(1));
  });

  test('createHouseholdWithOwner rejects a second owned household', () async {
    const userId = 'user-1';
    await repository.createHouseholdWithOwner(
      name: 'First',
      ownerId: userId,
      ownerRole: 'owner',
    );

    await expectLater(
      repository.createHouseholdWithOwner(
        name: 'Second',
        ownerId: userId,
        ownerRole: 'owner',
      ),
      throwsA(isA<StateError>()),
    );
    expect(await database.getHouseholdsForUser(userId), hasLength(1));
  });

  test('concurrent ensureLocalHousehold calls create one household', () async {
    const userId = 'user-1';
    final ids = await Future.wait([
      repository.ensureLocalHousehold(userId: userId),
      repository.ensureLocalHousehold(userId: userId),
    ]);

    expect(ids[0], ids[1]);
    expect(await database.getHouseholdsForUser(userId), hasLength(1));
  });
}
