import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../local/app_database.dart';
import '../local/database_provider.dart';
import '../remote/supabase_client.dart';
import '../sync/remote_sync_service.dart';

/// Owner-only household member account management through Edge Functions.
class HouseholdMemberAdmin {
  /// Creates a member admin client.
  HouseholdMemberAdmin(this._database, this._remote, this._remoteSync);

  final AppDatabase _database;
  final AppSupabaseClient _remote;
  final RemoteSyncService _remoteSync;

  /// Creates a member Auth account or attaches an existing email.
  ///
  /// [password] is required for a new email, or when restoring a removed
  /// member who has no other household. Existing accounts keep their password.
  Future<void> createMember({
    required String householdId,
    required String displayName,
    required String email,
    required String ownerId,
    String? password,
  }) async {
    await _throwIfNotOwner(householdId: householdId, userId: ownerId);
    await _remote.invokeHouseholdMemberAdmin({
      'action': 'create',
      'household_id': householdId,
      'display_name': displayName,
      'email': email,
      if (password != null && password.isNotEmpty) 'password': password,
    });
    await _remoteSync.pullRemoteData(ownerId);
  }

  /// Updates a member display name.
  Future<void> updateMemberName({
    required String householdId,
    required String memberId,
    required String displayName,
    required String ownerId,
  }) async {
    await _throwIfNotOwner(householdId: householdId, userId: ownerId);
    await _remote.invokeHouseholdMemberAdmin({
      'action': 'update',
      'household_id': householdId,
      'member_id': memberId,
      'display_name': displayName,
    });
    await _database.upsertHouseholdMember(
      HouseholdMembersCompanion(
        id: Value(memberId),
        displayName: Value(displayName),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  /// Resets a member password.
  Future<void> resetMemberPassword({
    required String householdId,
    required String memberId,
    required String password,
    required String ownerId,
  }) async {
    await _throwIfNotOwner(householdId: householdId, userId: ownerId);
    await _remote.invokeHouseholdMemberAdmin({
      'action': 'reset_password',
      'household_id': householdId,
      'member_id': memberId,
      'password': password,
    });
  }

  /// Removes a member from this household.
  ///
  /// Login is disabled only when the account has no remaining household.
  Future<void> removeMember({
    required String householdId,
    required String memberId,
    required String ownerId,
  }) async {
    await _throwIfNotOwner(householdId: householdId, userId: ownerId);
    await _remote.invokeHouseholdMemberAdmin({
      'action': 'remove',
      'household_id': householdId,
      'member_id': memberId,
    });
    await _database.markHouseholdMemberDeleted(
      memberId: memberId,
      deletedAt: DateTime.now().toUtc(),
    );
  }

  Future<void> _throwIfNotOwner({
    required String householdId,
    required String userId,
  }) async {
    final isOwner = await _database.isHouseholdOwner(
      householdId: householdId,
      userId: userId,
    );
    if (!isOwner) {
      throw StateError('Only the household owner can manage members.');
    }
  }
}

/// Provides owner-only member administration.
final householdMemberAdminProvider = Provider<HouseholdMemberAdmin>((ref) {
  return HouseholdMemberAdmin(
    ref.watch(appDatabaseProvider),
    ref.watch(appSupabaseClientProvider),
    ref.watch(remoteSyncServiceProvider),
  );
});
