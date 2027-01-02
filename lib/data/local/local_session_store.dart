import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/supabase_config.dart';

/// Persists the last signed-in user id for offline unlock.
///
/// When Supabase is unreachable (blocked host, no network, init failure), the
/// app can still open local Drift data for this user without a live session.
class LocalSessionStore {
  LocalSessionStore._();

  static const _userIdKey = 'home_offline_user_id';
  static const _householdIdPrefix = 'home_active_household_';

  /// In-memory cache loaded at startup for sync router redirects.
  static String? cachedUserId;

  /// Loads [cachedUserId] from SharedPreferences and migrates legacy Supabase
  /// session keys into the stable app key when needed.
  static Future<void> hydrate() async {
    final prefs = await SharedPreferences.getInstance();
    await _migrateLegacyAuthSession(prefs);

    cachedUserId = prefs.getString(_userIdKey);
    if (cachedUserId != null && cachedUserId!.isNotEmpty) {
      return;
    }

    // Derive offline user from a persisted Supabase session if present.
    final sessionUserId = _userIdFromSessionJson(
      prefs.getString(AppSupabaseNetworkOptions.authPersistSessionKey),
    );
    if (sessionUserId != null) {
      cachedUserId = sessionUserId;
      await prefs.setString(_userIdKey, sessionUserId);
    }
  }

  /// True after an explicit sign-out in this app session, so debug local-only
  /// mode does not silently keep the user "signed in".
  static bool signedOutThisSession = false;

  /// Remembers the signed-in user for offline launches.
  static Future<void> saveUserId(String userId) async {
    cachedUserId = userId;
    signedOutThisSession = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userIdKey, userId);
  }

  /// Clears offline unlock state (explicit sign-out).
  static Future<void> clear() async {
    final previousUserId = cachedUserId;
    cachedUserId = null;
    signedOutThisSession = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userIdKey);
    if (previousUserId != null) {
      await prefs.remove('$_householdIdPrefix$previousUserId');
    }
  }

  /// Remembers the household the user last opened.
  static Future<void> saveActiveHouseholdId({
    required String userId,
    required String householdId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_householdIdPrefix$userId', householdId);
  }

  /// Returns the last selected household for [userId], if any.
  static Future<String?> readActiveHouseholdId(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_householdIdPrefix$userId');
  }

  /// Re-enables debug local-only mode after the user chose it explicitly.
  static void allowLocalOnly() {
    signedOutThisSession = false;
  }

  /// True when a previous sign-in can unlock local data offline.
  static bool get hasOfflineUser =>
      cachedUserId != null && cachedUserId!.isNotEmpty;

  static Future<void> _migrateLegacyAuthSession(SharedPreferences prefs) async {
    const stableKey = AppSupabaseNetworkOptions.authPersistSessionKey;
    final existing = prefs.getString(stableKey);
    if (existing != null && existing.isNotEmpty) {
      return;
    }

    for (final key in prefs.getKeys()) {
      if (key == stableKey) {
        continue;
      }
      if (!key.startsWith('sb-') || !key.endsWith('-auth-token')) {
        continue;
      }
      final value = prefs.getString(key);
      if (value == null || value.isEmpty) {
        continue;
      }
      await prefs.setString(stableKey, value);
      assert(() {
        debugPrint('Migrated auth session from $key to $stableKey');
        return true;
      }());
      return;
    }
  }

  static String? _userIdFromSessionJson(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      // supabase_flutter may wrap as {"currentSession":{...}} or store Session.
      final session = decoded['currentSession'] is Map<String, dynamic>
          ? decoded['currentSession'] as Map<String, dynamic>
          : decoded;
      final user = session['user'];
      if (user is Map<String, dynamic>) {
        final id = user['id'];
        if (id is String && id.isNotEmpty) {
          return id;
        }
      }
    } on Object {
      return null;
    }
    return null;
  }
}
