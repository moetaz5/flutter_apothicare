import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/app_constants.dart';
import '../models/user_model.dart';

class StorageService {
  static SharedPreferences? _prefs;
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static const String _appleProfilesKey = 'apple_profiles_cache';
  static const String _lastNotifiedStoreVersionKey = 'last_notified_store_version';
  static String? _cachedToken;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    await _initSecureToken();
    // Purge legacy unscoped messagerie keys that could leak across accounts
    await _purgeLegacyUnscopedMessagerieKeys();
  }

  /// Fast bootstrap for FCM background call pushes (avoids 4s Keystore stall & full prefs purge).
  static Future<void> initFastForPush() async {
    _prefs ??= await SharedPreferences.getInstance();
    if (_cachedToken != null && _cachedToken!.isNotEmpty) return;
    try {
      _cachedToken = await _secureStorage
          .read(key: AppConstants.tokenKey)
          .timeout(const Duration(milliseconds: 1200));
    } catch (_) {
      _cachedToken ??= _prefs?.getString(AppConstants.tokenKey);
    }
  }

  static Future<void> _initSecureToken() async {
    try {
      _cachedToken = await _secureStorage
          .read(key: AppConstants.tokenKey)
          .timeout(const Duration(seconds: 4));
    } on TimeoutException {
      // Never delete the persisted token on a transient cold-start Keystore timeout
      _cachedToken ??= _prefs?.getString(AppConstants.tokenKey);
    } on PlatformException catch (e) {
      final msg = ('${e.code} ${e.message ?? ''}').toLowerCase();
      final isCorruptedKeystore = msg.contains('badpadding') ||
          msg.contains('aeadbadtag') ||
          msg.contains('unwrap') ||
          msg.contains('keystore') ||
          msg.contains('cipher');
      _cachedToken = null;
      if (isCorruptedKeystore) {
        try {
          await _secureStorage.delete(key: AppConstants.tokenKey);
        } catch (_) {}
      }
    } catch (_) {
      _cachedToken ??= _prefs?.getString(AppConstants.tokenKey);
    }

    // Transparent migration from legacy plaintext SharedPreferences token
    if (_cachedToken == null || _cachedToken!.isEmpty) {
      final legacyToken = _prefs?.getString(AppConstants.tokenKey);
      if (legacyToken != null && legacyToken.isNotEmpty) {
        _cachedToken = legacyToken;
        try {
          await _secureStorage
              .write(key: AppConstants.tokenKey, value: legacyToken)
              .timeout(const Duration(milliseconds: 1200));
          await _prefs?.remove(AppConstants.tokenKey);
        } catch (_) {}
      }
    }
  }

  static Future<void> _purgeLegacyUnscopedMessagerieKeys() async {
    try {
      await _prefs?.remove('messagerie_history_ids');
      await _prefs?.remove('messagerie_pinned_ids');
      await _prefs?.remove('messagerie_reactions');
      await _prefs?.remove('messagerie_last_previews');
    } catch (_) {}
  }

  static int? _resolveUserId([int? userId]) {
    if (userId != null && userId > 0) return userId;
    final u = getUser();
    return (u?.id != null && u!.id! > 0) ? u.id : null;
  }

  // Token management (encrypted via Android Keystore / iOS Keychain)
  static Future<void> saveToken(String token) async {
    _cachedToken = token;
    try {
      await _secureStorage.write(key: AppConstants.tokenKey, value: token);
      await _prefs?.remove(AppConstants.tokenKey);
    } catch (_) {
      await _prefs?.setString(AppConstants.tokenKey, token);
    }
  }

  static String? getToken() {
    if (_cachedToken != null && _cachedToken!.isNotEmpty) {
      return _cachedToken;
    }
    return _prefs?.getString(AppConstants.tokenKey);
  }

  static Future<void> removeToken() async {
    _cachedToken = null;
    try {
      await _secureStorage.delete(key: AppConstants.tokenKey);
    } catch (_) {}
    await _prefs?.remove(AppConstants.tokenKey);
  }

  // User management
  static Future<void> saveUser(UserModel user) async {
    await _prefs?.setString(AppConstants.userKey, jsonEncode(user.toJson()));
  }

  static UserModel? getUser() {
    final userStr = _prefs?.getString(AppConstants.userKey);
    if (userStr != null && userStr.isNotEmpty) {
      try {
        final Map<String, dynamic> json = jsonDecode(userStr);
        return UserModel.fromJson(json);
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  static Future<void> removeUser() async {
    await _prefs?.remove(AppConstants.userKey);
  }

  // Conversation history management (scoped per user ID so accounts never mix)
  static List<int> getConversationHistoryIds([int? userId]) {
    final uid = _resolveUserId(userId);
    if (uid == null) return [];
    final list = _prefs?.getStringList('messagerie_history_ids_$uid') ?? [];
    return list.map((e) => int.tryParse(e) ?? 0).where((id) => id > 0 && id != uid).toList();
  }

  static Future<void> saveConversationHistoryIds(List<int> ids, [int? userId]) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;
    await _prefs?.setStringList(
      'messagerie_history_ids_$uid',
      ids.where((id) => id > 0 && id != uid).map((e) => e.toString()).toList(),
    );
  }

  // Pinned conversations management (Messenger-style pin to top, scoped per user ID)
  static List<int> getPinnedConversationIds([int? userId]) {
    final uid = _resolveUserId(userId);
    if (uid == null) return [];
    final list = _prefs?.getStringList('messagerie_pinned_ids_$uid') ?? [];
    return list.map((e) => int.tryParse(e) ?? 0).where((id) => id > 0 && id != uid).toList();
  }

  static Future<void> savePinnedConversationIds(List<int> ids, [int? userId]) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;
    await _prefs?.setStringList(
      'messagerie_pinned_ids_$uid',
      ids.where((id) => id > 0 && id != uid).map((e) => e.toString()).toList(),
    );
  }

  // Hidden/dismissed conversations from active list (scoped per user ID)
  static List<int> getDismissedConversationIds([int? userId]) {
    final uid = _resolveUserId(userId);
    if (uid == null) return [];
    final list = _prefs?.getStringList('messagerie_dismissed_ids_$uid') ?? [];
    return list.map((e) => int.tryParse(e) ?? 0).where((id) => id > 0).toList();
  }

  static Future<void> saveDismissedConversationIds(List<int> ids, [int? userId]) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;
    await _prefs?.setStringList(
      'messagerie_dismissed_ids_$uid',
      ids.where((id) => id > 0).map((e) => e.toString()).toList(),
    );
  }

  // Local emoji reactions per message key (scoped per user ID)
  static Map<String, String> getMessageReactions([int? userId]) {
    final uid = _resolveUserId(userId);
    if (uid == null) return {};
    final raw = _prefs?.getString('messagerie_reactions_$uid');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return {};
  }

  static Future<void> saveMessageReactions(Map<String, String> reactions, [int? userId]) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;
    try {
      await _prefs?.setString('messagerie_reactions_$uid', jsonEncode(reactions));
    } catch (_) {}
  }

  // Conversation last message previews cache (Messenger-style instant preview, strictly scoped per user ID)
  static Map<int, Map<String, dynamic>> getConversationPreviews([int? userId]) {
    final uid = _resolveUserId(userId);
    if (uid == null) return {};
    final raw = _prefs?.getString('messagerie_last_previews_$uid');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final result = <int, Map<String, dynamic>>{};
        decoded.forEach((k, v) {
          final id = int.tryParse(k.toString());
          if (id != null && id != uid && v is Map) {
            final map = Map<String, dynamic>.from(v);
            final ownerId = map['ownerId'];
            if (ownerId == null || ownerId == uid) {
              result[id] = map;
            }
          }
        });
        return result;
      }
    } catch (_) {}
    return {};
  }

  static Future<void> saveConversationPreviews(
    Map<int, Map<String, dynamic>> previews, [
    int? userId,
  ]) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;
    try {
      final encodable = <String, dynamic>{};
      previews.forEach((k, v) {
        if (k != uid) {
          encodable[k.toString()] = {
            ...v,
            'ownerId': uid,
          };
        }
      });
      await _prefs?.setString('messagerie_last_previews_$uid', jsonEncode(encodable));
    } catch (_) {}
  }

  // Active messagerie conversations cache (instant Frame-1 display on reopen)
  static List<Map<String, dynamic>> getCachedMessagerieUsers([int? userId]) {
    final uid = _resolveUserId(userId);
    if (uid == null) return [];
    final raw = _prefs?.getString('messagerie_cached_conversations_$uid');
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> saveCachedMessagerieUsers(
    List<Map<String, dynamic>> items, [
    int? userId,
  ]) async {
    final uid = _resolveUserId(userId);
    if (uid == null) return;
    try {
      await _prefs?.setString(
        'messagerie_cached_conversations_$uid',
        jsonEncode(items),
      );
    } catch (_) {}
  }

  // Daily patient garde consultations cache (scoped per user ID & YYYY-MM-DD date)
  static List<int> getPatientConsultedGardeIds(int userId, String dateYmd) {
    final list = _prefs?.getStringList('patient_garde_consultations_${userId}_$dateYmd') ?? [];
    return list.map((e) => int.tryParse(e) ?? 0).where((id) => id > 0).toSet().toList();
  }

  static Future<void> savePatientConsultedGardeIds(
    int userId,
    String dateYmd,
    List<int> consultedIds,
  ) async {
    final unique = consultedIds.where((id) => id > 0).toSet().map((e) => e.toString()).toList();
    await _prefs?.setStringList('patient_garde_consultations_${userId}_$dateYmd', unique);
  }

  // Year selection management
  static Future<void> saveSelectedYear(String year) async {
    await _prefs?.setString('selected_annee', year);
  }

  static String? getSelectedYear() {
    return _prefs?.getString('selected_annee');
  }

  // Generic boolean flags
  static bool? getBool(String key) {
    return _prefs?.getBool(key);
  }

  static Future<void> setBool(String key, bool value) async {
    await _prefs?.setBool(key, value);
  }

  // Language management
  static Future<void> saveLanguageCode(String code) async {
    await _prefs?.setString('app_language', code);
  }

  static String getLanguageCode() {
    return _prefs?.getString('app_language') ?? 'fr';
  }

  // Officine Actualite Popup seen tracking (show once per actualite)
  static const String _seenOfficinePopupsKey = 'seen_officine_popups';

  static bool hasSeenOfficineActualitePopup(int userId, int actualiteId) {
    final seenList = _prefs?.getStringList(_seenOfficinePopupsKey) ?? const [];
    return seenList.contains('${userId}_$actualiteId') ||
        seenList.contains('0_$actualiteId');
  }

  static Future<void> markOfficineActualitePopupSeen(int userId, int actualiteId) async {
    final current = List<String>.from(_prefs?.getStringList(_seenOfficinePopupsKey) ?? const []);
    final key = '${userId}_$actualiteId';
    if (!current.contains(key)) {
      current.add(key);
      await _prefs?.setStringList(_seenOfficinePopupsKey, current);
    }
  }

  // Custom DCI interaction overrides per medication ID or DCI (association_precaution & association_dangereuse)
  static const String _medInteractionsKey = 'medicament_dci_interactions_map';

  static Map<String, Map<String, String>> getMedicamentInteractionsMap() {
    final raw = _prefs?.getString(_medInteractionsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final result = <String, Map<String, String>>{};
        decoded.forEach((k, v) {
          if (v is Map) {
            result[k.toString()] = {
              'dci': (v['dci'] ?? '').toString(),
              'association_precaution': (v['association_precaution'] ?? '').toString(),
              'association_dangereuse': (v['association_dangereuse'] ?? '').toString(),
            };
          }
        });
        return result;
      }
    } catch (_) {}
    return {};
  }

  static Future<void> saveMedicamentInteraction({
    required String key,
    String? dci,
    required String associationPrecaution,
    required String associationDangereuse,
  }) async {
    final current = getMedicamentInteractionsMap();
    current[key.trim().toLowerCase()] = {
      if (dci != null) 'dci': dci.trim(),
      'association_precaution': associationPrecaution.trim(),
      'association_dangereuse': associationDangereuse.trim(),
    };
    await _prefs?.setString(_medInteractionsKey, jsonEncode(current));
  }

  static Future<Map<String, Map<String, String>>> _readAppleProfilesMap() async {
    String? raw;
    try {
      raw = await _secureStorage
          .read(key: _appleProfilesKey)
          .timeout(const Duration(milliseconds: 1200));
    } catch (_) {
      raw = null;
    }
    if (raw == null || raw.isEmpty) {
      raw = _prefs?.getString(_appleProfilesKey);
    }
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final result = <String, Map<String, String>>{};
        decoded.forEach((k, v) {
          if (v is Map) {
            result[k.toString()] = {
              'email': (v['email'] ?? '').toString().trim(),
              'fullName': (v['fullName'] ?? '').toString().trim(),
            };
          }
        });
        return result;
      }
    } catch (_) {}
    return {};
  }

  /// Persists the one-time email and fullName returned by Apple keyed by `userIdentifier` (`sub`).
  static Future<void> saveAppleProfile({
    required String userIdentifier,
    String? email,
    String? fullName,
  }) async {
    final uid = userIdentifier.trim();
    final cleanEmail = (email ?? '').trim();
    final cleanName = (fullName ?? '').trim();
    if (uid.isEmpty || (cleanEmail.isEmpty && cleanName.isEmpty)) return;

    final profiles = await _readAppleProfilesMap();
    final existing = profiles[uid] ?? const <String, String>{};
    final mergedEmail =
        cleanEmail.isNotEmpty ? cleanEmail : (existing['email'] ?? '');
    final mergedName =
        cleanName.isNotEmpty ? cleanName : (existing['fullName'] ?? '');

    profiles[uid] = {
      'email': mergedEmail,
      'fullName': mergedName,
    };
    final encoded = jsonEncode(profiles);
    try {
      await _secureStorage
          .write(key: _appleProfilesKey, value: encoded)
          .timeout(const Duration(milliseconds: 1200));
    } catch (_) {
      await _prefs?.setString(_appleProfilesKey, encoded);
    }
  }

  /// Retrieves cached Apple email/fullName for a given Apple `userIdentifier` (`sub`).
  static Future<Map<String, String>?> getAppleProfile(
    String userIdentifier,
  ) async {
    final uid = userIdentifier.trim();
    if (uid.isEmpty) return null;
    final profiles = await _readAppleProfilesMap();
    final entry = profiles[uid];
    if (entry == null) return null;
    return {
      'email': entry['email'] ?? '',
      'fullName': entry['fullName'] ?? '',
    };
  }

  static String? getLastNotifiedStoreVersion() =>
      _prefs?.getString(_lastNotifiedStoreVersionKey);

  static Future<void> saveLastNotifiedStoreVersion(String version) async {
    await _prefs?.setString(_lastNotifiedStoreVersionKey, version.trim());
  }

  // Offline cache for Patient Health Profile ("Profil santé")
  static String _patientHealthProfileKey(int userId) =>
      'patient_health_profile_cache_$userId';
  static const String _patientActivationCacheKey = 'patient_activation_cache';

  static Future<void> savePatientHealthProfileCache(
    int userId,
    Map<String, dynamic> data,
  ) async {
    try {
      await _prefs?.setString(_patientHealthProfileKey(userId), jsonEncode(data));
    } catch (_) {}
  }

  static Map<String, dynamic>? getPatientHealthProfileCache(int userId) {
    try {
      final raw = _prefs?.getString(_patientHealthProfileKey(userId));
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static Future<void> savePatientActivationCache(Map<String, bool> flags) async {
    try {
      await _prefs?.setString(_patientActivationCacheKey, jsonEncode(flags));
    } catch (_) {}
  }

  static Map<String, bool>? getPatientActivationCache() {
    try {
      final raw = _prefs?.getString(_patientActivationCacheKey);
      if (raw == null || raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v == true));
      }
    } catch (_) {}
    return null;
  }

  // Treatment custom alarm preferences per user (persisted offline)
  static String _treatmentAlarmsKey(int userId) => 'treatment_alarms_v1_$userId';
  static String _treatmentAlarmIdsKey(int userId) => 'treatment_alarm_ids_v1_$userId';

  static Map<String, dynamic> getTreatmentAlarmConfigs(int userId) {
    try {
      final raw = _prefs?.getString(_treatmentAlarmsKey(userId));
      if (raw == null || raw.trim().isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return {};
  }

  static Future<void> saveTreatmentAlarmConfigs(
    int userId,
    Map<String, dynamic> configs,
  ) async {
    try {
      await _prefs?.setString(_treatmentAlarmsKey(userId), jsonEncode(configs));
    } catch (_) {}
  }

  static List<int> getScheduledTreatmentAlarmIds(int userId) {
    try {
      final list = _prefs?.getStringList(_treatmentAlarmIdsKey(userId));
      if (list == null) return [];
      return list.map((e) => int.tryParse(e) ?? -1).where((id) => id >= 0).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveScheduledTreatmentAlarmIds(
    int userId,
    List<int> ids,
  ) async {
    try {
      await _prefs?.setStringList(
        _treatmentAlarmIdsKey(userId),
        ids.map((e) => e.toString()).toList(),
      );
    } catch (_) {}
  }

  // Clear all
  static Future<void> clearAll() async {
    _cachedToken = null;
    try {
      await _secureStorage.delete(key: AppConstants.tokenKey);
    } catch (_) {}
    final locationAsked = getBool('initial_location_permission_requested') ?? false;
    final savedLang = getLanguageCode();
    final seenPopups = _prefs?.getStringList(_seenOfficinePopupsKey);
    final medInteractions = _prefs?.getString(_medInteractionsKey);
    final appleProfilesFallback = _prefs?.getString(_appleProfilesKey);
    final lastNotifiedStoreVersion = _prefs?.getString(_lastNotifiedStoreVersionKey);
    await _prefs?.clear();
    if (locationAsked) {
      await setBool('initial_location_permission_requested', true);
    }
    await saveLanguageCode(savedLang);
    if (seenPopups != null && seenPopups.isNotEmpty) {
      await _prefs?.setStringList(_seenOfficinePopupsKey, seenPopups);
    }
    if (medInteractions != null && medInteractions.isNotEmpty) {
      await _prefs?.setString(_medInteractionsKey, medInteractions);
    }
    if (appleProfilesFallback != null && appleProfilesFallback.isNotEmpty) {
      await _prefs?.setString(_appleProfilesKey, appleProfilesFallback);
    }
    if (lastNotifiedStoreVersion != null && lastNotifiedStoreVersion.isNotEmpty) {
      await _prefs?.setString(
        _lastNotifiedStoreVersionKey,
        lastNotifiedStoreVersion,
      );
    }
  }
}
