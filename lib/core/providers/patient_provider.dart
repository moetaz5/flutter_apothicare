import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../network/api_client.dart';
import '../services/notification_service.dart';
import '../services/treatment_alarm_service.dart';
import '../storage/storage_service.dart';

class PatientProvider extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  // Activation des 4 fonctionnalités de l'espace Patient (appliquée uniquement sur Android)
  bool _profilSanteActive = true;
  bool _mesTraitementsActive = true;
  bool _historiquesActive = true;
  bool _educationTherapeutiqueActive = true;
  bool _isActivationLoaded = false;
  bool _isLoadingActivation = false;

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  bool get isActivationLoaded => !_isAndroid || _isActivationLoaded;
  bool get isLoadingActivation => _isAndroid && _isLoadingActivation;

  bool get isProfilSanteActive => !_isAndroid ? true : (_isActivationLoaded && _profilSanteActive);
  bool get isMesTraitementsActive => !_isAndroid ? true : (_isActivationLoaded && _mesTraitementsActive);
  bool get isHistoriquesActive => !_isAndroid ? true : (_isActivationLoaded && _historiquesActive);
  bool get isEducationTherapeutiqueActive =>
      !_isAndroid ? true : (_isActivationLoaded && _educationTherapeutiqueActive);

  bool _parseActivationFlag(dynamic value, {bool fallback = true}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value.toInt() == 1;
    final str = value.toString().trim().toLowerCase();
    if (str == '1' || str == 'true') return true;
    if (str == '0' || str == 'false') return false;
    return fallback;
  }

  Future<void> fetchPatientActivation() async {
    if (!_isAndroid) {
      _isActivationLoaded = true;
      return;
    }

    // Hydrater immédiatement depuis le cache local pour le mode hors-ligne
    final cachedFlags = StorageService.getPatientActivationCache();
    if (cachedFlags != null) {
      _profilSanteActive = cachedFlags['profil_sante'] ?? _profilSanteActive;
      _mesTraitementsActive = cachedFlags['mes_traitements'] ?? _mesTraitementsActive;
      _historiquesActive = cachedFlags['historiques'] ?? _historiquesActive;
      _educationTherapeutiqueActive =
          cachedFlags['education_therapeutique'] ?? _educationTherapeutiqueActive;
      _isActivationLoaded = true;
    }

    _isLoadingActivation = true;
    notifyListeners();

    try {
      final response = await _api.get(
        'root/patientActivation',
        useCache: false,
        forceRefresh: true,
      );

      dynamic data = response.data;
      if (data is String && data.trim().isNotEmpty) {
        try {
          data = jsonDecode(data);
        } catch (_) {}
      }

      if (data is Map) {
        if (data.containsKey('profil_sante')) {
          _profilSanteActive = _parseActivationFlag(data['profil_sante']);
        }
        if (data.containsKey('mes_traitements')) {
          _mesTraitementsActive = _parseActivationFlag(data['mes_traitements']);
        }
        if (data.containsKey('historiques')) {
          _historiquesActive = _parseActivationFlag(data['historiques']);
        }
        if (data.containsKey('education_therapeutique')) {
          _educationTherapeutiqueActive = _parseActivationFlag(data['education_therapeutique']);
        }

        if (data['features'] is List) {
          for (final item in (data['features'] as List)) {
            if (item is Map) {
              final code = item['code']?.toString().trim();
              final act = item['activation'];
              if (code == 'profil_sante') {
                _profilSanteActive = _parseActivationFlag(act, fallback: _profilSanteActive);
              } else if (code == 'mes_traitements') {
                _mesTraitementsActive = _parseActivationFlag(act, fallback: _mesTraitementsActive);
              } else if (code == 'historiques') {
                _historiquesActive = _parseActivationFlag(act, fallback: _historiquesActive);
              } else if (code == 'education_therapeutique') {
                _educationTherapeutiqueActive =
                    _parseActivationFlag(act, fallback: _educationTherapeutiqueActive);
              }
            }
          }
        }
      } else if (data is List) {
        for (final item in data) {
          if (item is Map) {
            final code = item['code']?.toString().trim();
            final act = item['activation'];
            if (code == 'profil_sante') {
              _profilSanteActive = _parseActivationFlag(act, fallback: _profilSanteActive);
            } else if (code == 'mes_traitements') {
              _mesTraitementsActive = _parseActivationFlag(act, fallback: _mesTraitementsActive);
            } else if (code == 'historiques') {
              _historiquesActive = _parseActivationFlag(act, fallback: _historiquesActive);
            } else if (code == 'education_therapeutique') {
              _educationTherapeutiqueActive =
                  _parseActivationFlag(act, fallback: _educationTherapeutiqueActive);
            }
          }
        }
      }

      await StorageService.savePatientActivationCache({
        'profil_sante': _profilSanteActive,
        'mes_traitements': _mesTraitementsActive,
        'historiques': _historiquesActive,
        'education_therapeutique': _educationTherapeutiqueActive,
      });
    } catch (e) {
      debugPrint('Error fetching patientActivation: $e');
    } finally {
      _isActivationLoaded = true;
      _isLoadingActivation = false;
      notifyListeners();
    }
  }

  List<dynamic> _medicaments = [];
  bool _isLoadingMedicaments = false;

  int _totalPoints = 0;
  String _identifiant = '';
  String _nom = '';
  String _email = '';
  bool _isLoadingPoints = false;

  List<dynamic> get medicaments => _medicaments;
  bool get isLoadingMedicaments => _isLoadingMedicaments;

  int get totalPoints => _totalPoints;
  String get identifiant => _identifiant;
  String get nom => _nom;
  String get email => _email;
  bool get isLoadingPoints => _isLoadingPoints;

  String? _lastFetchedPatientId;
  String? get lastFetchedPatientId => _lastFetchedPatientId;
  List<int> _consultedGardeIdsToday = [];
  int _maxDailyGardeConsultations = 3;

  List<int> get consultedGardeIdsToday => _consultedGardeIdsToday;
  int get maxDailyGardeConsultations => _maxDailyGardeConsultations;
  int get gardeConsultationCountToday => _consultedGardeIdsToday.length;
  bool get isGardeConsultationLimitReached =>
      _consultedGardeIdsToday.length >= _maxDailyGardeConsultations;

  static String _todayYmd() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  void loadLocalGardeConsultations(int? userId) {
    if (userId == null || userId <= 0) {
      _consultedGardeIdsToday = [];
      return;
    }
    _consultedGardeIdsToday = StorageService.getPatientConsultedGardeIds(userId, _todayYmd());
  }

  /// Calls POST `patient/checkAndRecordConsultationGarde` (identical to React thunk)
  /// to enforce the 3 distinct tableaux de garde per day limit for patients.
  Future<Map<String, dynamic>> checkAndRecordConsultationGarde({
    required int idGarde,
    int? userId,
    int? idRole,
  }) async {
    final currentUser = StorageService.getUser();
    final effectiveUserId = userId ?? currentUser?.id;
    final effectiveRole = idRole ?? currentUser?.idRole;
    final isPatient = effectiveRole == 3 || currentUser?.isPatient == true;

    if (!isPatient || effectiveUserId == null) {
      return {
        'allowed': true,
        'isPatient': false,
        'count': 0,
        'maxLimit': _maxDailyGardeConsultations,
        'limitReached': false,
        'consultedIds': <int>[],
      };
    }

    final todayStr = _todayYmd();
    _consultedGardeIdsToday =
        StorageService.getPatientConsultedGardeIds(effectiveUserId, todayStr);

    try {
      final response = await _api.post(
        'patient/checkAndRecordConsultationGarde',
        data: {
          'id_garde': idGarde,
          'id_tbgarde': idGarde,
        },
        useCache: false,
        forceRefresh: true,
      );

      dynamic raw = response.data;
      if (raw is String && raw.trim().isNotEmpty) {
        try {
          raw = jsonDecode(raw);
        } catch (_) {}
      }

      if (raw is Map) {
        final data = Map<String, dynamic>.from(raw);
        final allowed = data['allowed'] == true;
        final maxLimit =
            int.tryParse(data['maxLimit']?.toString() ?? '') ?? _maxDailyGardeConsultations;
        _maxDailyGardeConsultations = maxLimit;

        if (data['consultedIds'] is List) {
          final serverIds = (data['consultedIds'] as List)
              .map((e) => int.tryParse(e.toString()) ?? 0)
              .where((id) => id > 0)
              .toSet()
              .toList();
          _consultedGardeIdsToday = serverIds;
          await StorageService.savePatientConsultedGardeIds(
            effectiveUserId,
            todayStr,
            _consultedGardeIdsToday,
          );
        } else if (allowed && !_consultedGardeIdsToday.contains(idGarde)) {
          _consultedGardeIdsToday = [..._consultedGardeIdsToday, idGarde];
          await StorageService.savePatientConsultedGardeIds(
            effectiveUserId,
            todayStr,
            _consultedGardeIdsToday,
          );
        }

        final count = int.tryParse(data['count']?.toString() ?? '') ??
            _consultedGardeIdsToday.length;
        final limitReached =
            data['limitReached'] == true || count >= _maxDailyGardeConsultations;

        notifyListeners();
        return {
          'allowed': allowed,
          'isPatient': data['isPatient'] ?? true,
          'count': count,
          'maxLimit': _maxDailyGardeConsultations,
          'limitReached': limitReached,
          'consultedIds': _consultedGardeIdsToday,
          if (data['message'] != null) 'message': data['message'].toString(),
        };
      }
    } catch (e) {
      debugPrint('checkAndRecordConsultationGarde API error, using local guard: $e');
    }

    // Local fallback matching backend logic if endpoint is unreachable
    if (_consultedGardeIdsToday.contains(idGarde)) {
      notifyListeners();
      return {
        'allowed': true,
        'isPatient': true,
        'count': _consultedGardeIdsToday.length,
        'maxLimit': _maxDailyGardeConsultations,
        'limitReached': _consultedGardeIdsToday.length >= _maxDailyGardeConsultations,
        'consultedIds': _consultedGardeIdsToday,
      };
    }

    if (_consultedGardeIdsToday.length >= _maxDailyGardeConsultations) {
      notifyListeners();
      return {
        'allowed': false,
        'isPatient': true,
        'count': _consultedGardeIdsToday.length,
        'maxLimit': _maxDailyGardeConsultations,
        'limitReached': true,
        'consultedIds': _consultedGardeIdsToday,
        'message':
            "Vous avez atteint la limite de 3 tableaux de gardes par jour. Vous pouvez uniquement consulter les 3 tableaux de gardes choisis aujourd'hui.",
      };
    }

    _consultedGardeIdsToday = [..._consultedGardeIdsToday, idGarde];
    await StorageService.savePatientConsultedGardeIds(
      effectiveUserId,
      todayStr,
      _consultedGardeIdsToday,
    );
    notifyListeners();

    return {
      'allowed': true,
      'isPatient': true,
      'count': _consultedGardeIdsToday.length,
      'maxLimit': _maxDailyGardeConsultations,
      'limitReached': _consultedGardeIdsToday.length >= _maxDailyGardeConsultations,
      'consultedIds': _consultedGardeIdsToday,
    };
  }

  void clearCache() {
    _medicaments = [];
    _allMedicamentsList = [];
    _isLoadingMedicaments = false;
    _totalPoints = 0;
    _identifiant = '';
    _nom = '';
    _email = '';
    _isLoadingPoints = false;
    _lastFetchedPatientId = null;
    _consultedGardeIdsToday = [];
    notifyListeners();
  }

  int get totalTraitements => _medicaments.length;

  int get traitementsActifs => _medicaments.where((item) {
        final reste = calculerReste(
          item['date_debut']?.toString(),
          item['duree'],
          item['date_fin']?.toString(),
        );
        return (reste is int && reste > 0);
      }).length;

  int get traitementsTermines => totalTraitements - traitementsActifs;

  List<dynamic> get activeMedicaments => _medicaments.where((item) {
        final reste = calculerReste(
          item['date_debut']?.toString(),
          item['duree'],
          item['date_fin']?.toString(),
        );
        return (reste is int && reste > 0);
      }).toList();

  static dynamic calculerReste(String? dateDebut, dynamic duree, [String? dateFin]) {
    if (dateDebut == null || dateDebut.trim().isEmpty) return '-';
    final debutParsed = DateTime.tryParse(dateDebut.trim());
    if (debutParsed == null) return '-';

    int dureeInt = 0;
    if (duree is int) {
      dureeInt = duree;
    } else if (duree != null) {
      final rawDuree = duree.toString().trim();
      dureeInt = int.tryParse(rawDuree) ??
          int.tryParse(RegExp(r'\d+').firstMatch(rawDuree)?.group(0) ?? '') ??
          0;
    }

    final debutDay = DateTime(debutParsed.year, debutParsed.month, debutParsed.day);
    if (dureeInt <= 0 && dateFin != null && dateFin.trim().isNotEmpty) {
      final finParsed = DateTime.tryParse(dateFin.trim());
      if (finParsed != null) {
        final finDay = DateTime(finParsed.year, finParsed.month, finParsed.day);
        final diff = finDay.difference(debutDay).inDays;
        if (diff > 0) {
          dureeInt = diff;
        }
      }
    }

    if (dureeInt <= 0 && (duree == null || duree.toString().trim().isEmpty)) {
      return '-';
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final differenceInDays = today.difference(debutDay).inDays;
    final reste = dureeInt - differenceInDays;
    return reste >= 0 ? reste : 0;
  }

  List<dynamic>? _extractMedicamentsList(dynamic rawData) {
    dynamic data = rawData;
    if (data is String && data.trim().isNotEmpty) {
      try {
        data = jsonDecode(data);
      } catch (_) {}
    }
    if (data is List) {
      return data;
    }
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      if (map['data'] is List) return map['data'] as List<dynamic>;
      if (map['medicaments'] is List) return map['medicaments'] as List<dynamic>;
      if (map['entities'] is List) return map['entities'] as List<dynamic>;
    }
    return null;
  }

  Future<void> fetchMedicamentsByPatient(dynamic patientId, {bool forceRefresh = false}) async {
    final targetId = patientId ?? StorageService.getUser()?.id;
    if (targetId == null) {
      _isLoadingMedicaments = false;
      notifyListeners();
      return;
    }

    final targetIdStr = targetId.toString();
    final isDifferentPatient = _lastFetchedPatientId != targetIdStr;
    if (isDifferentPatient) {
      _medicaments = [];
    }

    _isLoadingMedicaments = true;
    notifyListeners();

    const fetchTimeout = Duration(seconds: 25);
    final reqHeaders = {'id': targetIdStr};
    final reqBody = {
      'id': targetId,
      'id_patient': targetId,
      'patientId': targetId,
    };

    List<dynamic>? loadedList;

    // 1. Call patient/getDossiersMed first (excludes large base64 images so it never times out)
    try {
      final response = await _api.post(
        'patient/getDossiersMed',
        data: reqBody,
        useCache: false,
        forceRefresh: true,
        timeout: fetchTimeout,
        options: Options(
          headers: reqHeaders,
          sendTimeout: fetchTimeout,
          receiveTimeout: fetchTimeout,
        ),
      );
      loadedList = _extractMedicamentsList(response.data);
    } catch (e) {
      debugPrint('getDossiersMed error, falling back to getMedicamentsByPatient: $e');
    }

    // 2. Fallback to patient/getMedicamentsByPatient if needed
    if (loadedList == null) {
      try {
        final response = await _api.post(
          'patient/getMedicamentsByPatient',
          data: reqBody,
          useCache: false,
          forceRefresh: true,
          timeout: fetchTimeout,
          options: Options(
            headers: reqHeaders,
            sendTimeout: fetchTimeout,
            receiveTimeout: fetchTimeout,
          ),
        );
        loadedList = _extractMedicamentsList(response.data);
      } catch (e) {
        debugPrint('getMedicamentsByPatient error: $e');
      }
    }

    if (loadedList != null) {
      _medicaments = loadedList;
      _lastFetchedPatientId = targetIdStr;
      // Planifier automatiquement les alarmes Apothicare si c'est le patient connecté
      final currentUser = StorageService.getUser();
      if (currentUser != null &&
          (currentUser.isPatient || currentUser.idRole == 3) &&
          currentUser.id?.toString() == targetIdStr) {
        TreatmentAlarmService.syncAllActiveTreatmentAlarms(
          _medicaments,
          userId: currentUser.id,
        );
      }
    } else if (isDifferentPatient) {
      _medicaments = [];
    }

    _isLoadingMedicaments = false;
    notifyListeners();
  }

  List<dynamic> _allMedicamentsList = [];
  bool _isLoadingAllMedicaments = false;

  List<dynamic> get allMedicamentsList => _allMedicamentsList;
  bool get isLoadingAllMedicaments => _isLoadingAllMedicaments;

  Future<List<dynamic>> fetchAllMedicaments({bool forceRefresh = false}) async {
    if (_allMedicamentsList.isNotEmpty && !forceRefresh) {
      return _allMedicamentsList;
    }
    _isLoadingAllMedicaments = true;
    notifyListeners();

    try {
      final response = await _api.post('patient/allMedicaments', data: {});
      List<dynamic> loaded = [];
      if (response.data is List) {
        loaded = response.data;
      } else if (response.data is Map && response.data['data'] is List) {
        loaded = response.data['data'];
      }
      _allMedicamentsList = loaded.map((item) {
        if (item is Map) {
          return enrichMedicamentWithStoredInteractions(Map<String, dynamic>.from(item));
        }
        return item;
      }).toList();
    } catch (_) {}
    _isLoadingAllMedicaments = false;
    notifyListeners();
    return _allMedicamentsList;
  }

  static const Set<String> _shortDciWhitelist = {'k+', 'fe', 'ca', 'mg', 'li'};

  static const Set<String> _packagingNoiseWords = {
    'comp', 'cp', 'bt', 'boite', 'pell', 'sucer', 'gel', 'gelule', 'sirop',
    'fl', 'flacon', 'inj', 'sol', 'pdre', 'sach', 'amp', 'suppo', 'cr',
    'pom', 'buv', 'or', 'lp', 'sec', 'efferv', 'effervescent', 'adulte',
    'enfant', 'nourrisson', 'collyre', 'spray', 'goutte', 'gouttes', 'tab',
    'caps', 'sachet', 'tube', 'bouteille', 'unidose',
  };

  /// Normalizes IDs safely across int, double (e.g. 2941.0), and numeric strings.
  static String _normalizeId(dynamic raw) {
    if (raw == null) return '';
    if (raw is int) return raw == 0 ? '' : raw.toString();
    if (raw is double) {
      if (raw.isNaN || raw.isInfinite) return '';
      final intVal = raw.toInt();
      if (intVal == 0) return '';
      return raw == intVal ? intVal.toString() : raw.toString();
    }
    final str = raw.toString().trim();
    if (str.isEmpty || str == '0' || str.toLowerCase() == 'null') return '';
    final asDouble = double.tryParse(str);
    if (asDouble != null) {
      final intVal = asDouble.toInt();
      if (intVal == 0) return '';
      if (asDouble == intVal) return intVal.toString();
    }
    return str;
  }

  /// Normalizes strings (removes accents, lowercase, trims) for reliable DCI matching.
  static String _normalizeDci(String input) {
    var s = input.toLowerCase().trim();
    const accents = {
      'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a',
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
      'î': 'i', 'ï': 'i', 'í': 'i',
      'ô': 'o', 'ö': 'o', 'ó': 'o',
      'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u',
      'ç': 'c',
    };
    accents.forEach((k, v) => s = s.replaceAll(k, v));
    return s;
  }

  static String _extractBaseDci(String dci) {
    return _normalizeDci(dci)
        .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _extractDciStringFromDynamic(dynamic value) {
    if (value == null) return '';
    if (value is Map) {
      for (final key in ['nom', 'dci', 'libelle', 'name']) {
        final v = value[key];
        if (v != null &&
            v.toString().trim().isNotEmpty &&
            v.toString().trim() != '-' &&
            v.toString().trim().toLowerCase() != 'null') {
          return v.toString().trim();
        }
      }
      return '';
    }
    if (value is List) {
      final parts = value
          .map(_extractDciStringFromDynamic)
          .where((e) => e.isNotEmpty)
          .toList();
      return parts.join(', ');
    }
    final s = value.toString().trim();
    if (s.isEmpty || s == '-' || s.toLowerCase() == 'null') return '';
    return s;
  }

  static String _extractDciString(Map<String, dynamic> map) {
    for (final k in ['dci', 'dcis', 'composant', 'composition', 'principe_actif', 'dosage']) {
      final extracted = _extractDciStringFromDynamic(map[k]);
      if (extracted.isNotEmpty) return extracted;
    }
    return '';
  }

  /// Splits a DCI or association string into individual normalized DCI tokens.
  static List<String> _extractDciTokens(dynamic raw, {bool stripPackagingNoise = false}) {
    if (raw == null) return [];
    final str = _extractDciStringFromDynamic(raw);
    if (str.isEmpty || str.toLowerCase() == 'aucune') {
      return [];
    }

    final parts = str.split(RegExp(r'(?:[,;/+\n|•]+|\s+et\s+)', caseSensitive: false));
    final result = <String>{};

    for (final part in parts) {
      // Strip dosage numbers like "500 mg", "1g", "20mg/ml"
      final withoutDosage = _normalizeDci(part)
          .replaceAll(RegExp(r'\b\d+([.,]\d+)?\s*(mg|g|ml|mcg|ug|ui|%)\b'), ' ');

      String cleanPart(String s) {
        var cleaned = s.replaceAll(RegExp(r'[()\[\]….]'), ' ');
        if (stripPackagingNoise) {
          final words = cleaned
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty && !RegExp(r'^\d+$').hasMatch(w) && !_packagingNoiseWords.contains(w))
              .toList();
          cleaned = words.join(' ');
        }
        return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
      }

      final fullToken = cleanPart(withoutDosage);
      final baseToken = cleanPart(withoutDosage.replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' '));

      for (final tok in [fullToken, baseToken]) {
        if (tok.isEmpty) continue;
        if (tok.length >= 3 || _shortDciWhitelist.contains(tok)) {
          result.add(tok);
        }
      }
    }
    return result.toList();
  }

  static String _extractRawField(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v != null &&
          v.toString().trim().isNotEmpty &&
          v.toString().trim().toLowerCase() != 'null' &&
          v.toString().trim() != '-') {
        return v.toString().trim();
      }
    }
    return '';
  }

  static String _normalizeAssociationDynamic(dynamic value) {
    if (value == null) return '';
    if (value is List) {
      final parts = value
          .map(_normalizeAssociationDynamic)
          .where((s) => s.isNotEmpty)
          .toList();
      return parts.join(', ');
    }
    if (value is Map) {
      for (final key in ['nom', 'dci', 'libelle', 'name', 'value']) {
        final s = _normalizeAssociationDynamic(value[key]);
        if (s.isNotEmpty) return s;
      }
      return '';
    }
    final str = value.toString().trim();
    final lower = str.toLowerCase();
    if (str.isEmpty ||
        str == '-' ||
        str == '[]' ||
        lower == 'null' ||
        lower == 'none' ||
        lower == 'aucune' ||
        lower == 'aucun' ||
        lower == 'néant' ||
        lower == 'neant' ||
        lower == 'n/a') {
      return '';
    }
    return str;
  }

  /// Extracts `association_precaution` / `association_dangereuse` from top-level keys or nested `dci`/`dcis` objects.
  static String extractAssociationValue(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final direct = _normalizeAssociationDynamic(map[k]);
      if (direct.isNotEmpty) return direct;
    }
    for (final parentKey in ['dci', 'dcis', 'composant']) {
      final parent = map[parentKey];
      if (parent is Map) {
        final nested = Map<String, dynamic>.from(parent);
        for (final k in keys) {
          final val = _normalizeAssociationDynamic(nested[k]);
          if (val.isNotEmpty) return val;
        }
      }
    }
    return '';
  }

  static const List<String> _precautionKeys = [
    'association_precaution',
    'precaution_emploi',
    'precautions_emploi',
    'associations_precaution',
    'precaution',
  ];

  static const List<String> _dangerKeys = [
    'association_dangereuse',
    'interaction_dangereuse',
    'interactions_dangereuses',
    'associations_dangereuses',
    'dangereuse',
  ];

  /// Enriches a medication map with API fields (including nested `dci`/`dcis` associations)
  /// and any locally saved overrides.
  Map<String, dynamic> enrichMedicamentWithStoredInteractions(Map<String, dynamic> med) {
    final storedMap = StorageService.getMedicamentInteractionsMap();
    final copy = Map<String, dynamic>.from(med);

    // Preserve nested API association_precaution / association_dangereuse before flattening dci
    final apiPrecaution = extractAssociationValue(copy, _precautionKeys);
    final apiDanger = extractAssociationValue(copy, _dangerKeys);
    if (apiPrecaution.isNotEmpty) {
      copy['association_precaution'] = apiPrecaution;
    }
    if (apiDanger.isNotEmpty) {
      copy['association_dangereuse'] = apiDanger;
    }

    final initialDci = _extractDciString(copy);
    if (initialDci.isNotEmpty &&
        (copy['dci'] == null ||
            copy['dci'] is Map ||
            copy['dci'] is List ||
            copy['dci'].toString().trim().isEmpty)) {
      copy['dci'] = initialDci;
    }

    if (storedMap.isEmpty) return copy;

    final idKey = _normalizeId(copy['id']);
    final nameKey = _normalizeDci(
      (copy['produit'] ?? copy['nom'] ?? copy['matched_product_name'] ?? '').toString(),
    );
    final codeKey = (copy['code_barre'] ?? copy['code'] ?? '').toString().trim().toLowerCase();

    final Map<String, String>? medOverride =
        (idKey.isNotEmpty ? storedMap['id_$idKey'] : null) ??
        (codeKey.isNotEmpty ? storedMap['code_$codeKey'] : null) ??
        (nameKey.isNotEmpty ? storedMap['name_$nameKey'] : null);

    if (medOverride != null && (medOverride['dci'] ?? '').isNotEmpty) {
      copy['dci'] = medOverride['dci'];
    }

    final effectiveIdDci = _normalizeId(
      copy['id_dci'] ?? (copy['dcis'] is Map ? (copy['dcis'] as Map)['id'] : null),
    );
    final effectiveDci = _extractDciString(copy);
    if (effectiveDci.isNotEmpty) {
      copy['dci'] = effectiveDci;
    }
    final effectiveBaseDci = effectiveDci.isNotEmpty ? _extractBaseDci(effectiveDci) : '';

    Map<String, String>? dciOverride =
        (effectiveIdDci.isNotEmpty ? storedMap['iddci_$effectiveIdDci'] : null) ??
        (effectiveDci.isNotEmpty ? storedMap['dci_${_normalizeDci(effectiveDci)}'] : null) ??
        (effectiveBaseDci.isNotEmpty ? storedMap['dcibase_$effectiveBaseDci'] : null);

    // If combo DCI (multiple tokens) has no exact combo override, merge per-component overrides
    if (dciOverride == null && effectiveDci.isNotEmpty) {
      final tokens = _extractDciTokens(effectiveDci);
      if (tokens.isNotEmpty) {
        final mergedPrec = <String>{};
        final mergedDang = <String>{};
        var foundTokenRule = false;
        for (final tok in tokens) {
          final tokRule = storedMap['dcibase_$tok'] ?? storedMap['dci_$tok'];
          if (tokRule != null) {
            foundTokenRule = true;
            final p = (tokRule['association_precaution'] ?? '').trim();
            final d = (tokRule['association_dangereuse'] ?? '').trim();
            if (p.isNotEmpty) mergedPrec.add(p);
            if (d.isNotEmpty) mergedDang.add(d);
          }
        }
        if (foundTokenRule) {
          dciOverride = {
            'dci': effectiveDci,
            'association_precaution': mergedPrec.join(', '),
            'association_dangereuse': mergedDang.join(', '),
          };
        }
      }
    }

    final activeOverride = dciOverride ?? medOverride;
    if (activeOverride != null) {
      if (activeOverride.containsKey('association_precaution')) {
        final precVal = activeOverride['association_precaution'] ?? '';
        copy['association_precaution'] = precVal;
        copy['precaution_emploi'] = precVal;
      }
      if (activeOverride.containsKey('association_dangereuse')) {
        final dangVal = activeOverride['association_dangereuse'] ?? '';
        copy['association_dangereuse'] = dangVal;
        copy['interaction_dangereuse'] = dangVal;
      }
    }

    return copy;
  }

  /// Updates `dci`, `association_precaution`, and `association_dangereuse`
  /// keyed both by composant (DCI) and by medication, locally and on backend if supported.
  Future<bool> updateMedicamentInteractions({
    required Map<String, dynamic> medicament,
    String? dci,
    dynamic idDci,
    required String associationPrecaution,
    required String associationDangereuse,
  }) async {
    final idStr = _normalizeId(medicament['id']);
    final idDciStr = _normalizeId(
      idDci ?? medicament['id_dci'] ?? (medicament['dcis'] is Map ? (medicament['dcis'] as Map)['id'] : null),
    );
    final effectiveDci = (dci != null && dci.trim().isNotEmpty)
        ? dci.trim()
        : _extractDciString(medicament);
    final normDci = _normalizeDci(effectiveDci);
    final baseDci = _extractBaseDci(effectiveDci);
    final name = _normalizeDci(
      (medicament['produit'] ?? medicament['nom'] ?? medicament['matched_product_name'] ?? '').toString(),
    );
    final code = (medicament['code_barre'] ?? medicament['code'] ?? '').toString().trim().toLowerCase();

    // Persist by composant (DCI) so every medication with this DCI shares the rules
    if (idDciStr.isNotEmpty) {
      await StorageService.saveMedicamentInteraction(
        key: 'iddci_$idDciStr',
        dci: effectiveDci.isNotEmpty ? effectiveDci : null,
        associationPrecaution: associationPrecaution,
        associationDangereuse: associationDangereuse,
      );
    }
    if (normDci.isNotEmpty) {
      await StorageService.saveMedicamentInteraction(
        key: 'dci_$normDci',
        dci: effectiveDci,
        associationPrecaution: associationPrecaution,
        associationDangereuse: associationDangereuse,
      );
    }
    if (baseDci.isNotEmpty && baseDci != normDci) {
      await StorageService.saveMedicamentInteraction(
        key: 'dcibase_$baseDci',
        dci: effectiveDci,
        associationPrecaution: associationPrecaution,
        associationDangereuse: associationDangereuse,
      );
    }

    // Also persist by medication identifiers
    if (idStr.isNotEmpty) {
      await StorageService.saveMedicamentInteraction(
        key: 'id_$idStr',
        dci: effectiveDci.isNotEmpty ? effectiveDci : dci,
        associationPrecaution: associationPrecaution,
        associationDangereuse: associationDangereuse,
      );
    }
    if (name.isNotEmpty) {
      await StorageService.saveMedicamentInteraction(
        key: 'name_$name',
        dci: effectiveDci.isNotEmpty ? effectiveDci : dci,
        associationPrecaution: associationPrecaution,
        associationDangereuse: associationDangereuse,
      );
    }
    if (code.isNotEmpty) {
      await StorageService.saveMedicamentInteraction(
        key: 'code_$code',
        dci: effectiveDci.isNotEmpty ? effectiveDci : dci,
        associationPrecaution: associationPrecaution,
        associationDangereuse: associationDangereuse,
      );
    }

    // Update all matching catalog entries in-memory (including sibling brands with the same DCI)
    for (int i = 0; i < _allMedicamentsList.length; i++) {
      final item = _allMedicamentsList[i];
      if (item is Map) {
        final itemMap = Map<String, dynamic>.from(item);
        final itemIdStr = _normalizeId(itemMap['id']);
        final itemName = _normalizeDci((itemMap['produit'] ?? itemMap['nom'] ?? '').toString());
        final itemIdDci = _normalizeId(
          itemMap['id_dci'] ?? (itemMap['dcis'] is Map ? (itemMap['dcis'] as Map)['id'] : null),
        );
        final itemDciStr = _extractDciString(itemMap);
        final itemNormDci = _normalizeDci(itemDciStr);
        final itemBaseDci = _extractBaseDci(itemDciStr);

        final matchesMed = (idStr.isNotEmpty && itemIdStr == idStr) || (name.isNotEmpty && itemName == name);
        final matchesDci = (idDciStr.isNotEmpty && itemIdDci == idDciStr) ||
            (normDci.isNotEmpty && itemNormDci == normDci) ||
            (baseDci.isNotEmpty && itemBaseDci == baseDci);

        if (matchesMed || matchesDci) {
          _allMedicamentsList[i] = enrichMedicamentWithStoredInteractions(itemMap);
        }
      }
    }
    notifyListeners();

    // Try syncing with backend endpoints if available
    final payload = {
      if (idStr.isNotEmpty) 'id': medicament['id'],
      if (idDciStr.isNotEmpty) 'id_dci': int.tryParse(idDciStr) ?? idDciStr,
      'produit': medicament['produit'] ?? medicament['nom'] ?? medicament['matched_product_name'],
      'code_barre': medicament['code_barre'],
      if (effectiveDci.isNotEmpty) 'dci': effectiveDci,
      'association_precaution': associationPrecaution.trim(),
      'precaution_emploi': associationPrecaution.trim(),
      'association_dangereuse': associationDangereuse.trim(),
      'interaction_dangereuse': associationDangereuse.trim(),
    };

    for (final endpoint in ['patient/updateMedicament', 'medicament/updateMedicament', 'patient/addMedicament']) {
      try {
        final res = await _api.post(endpoint, data: payload);
        if (res.statusCode == 200 || res.statusCode == 201) {
          break;
        }
      } catch (_) {}
    }

    return true;
  }

  static bool _tokensMatch(List<String> sourceTokens, List<String> targetTokens) {
    for (final s in sourceTokens) {
      if (s.isEmpty) continue;
      for (final t in targetTokens) {
        if (t.isEmpty) continue;
        if (s == t) return true;
        final short = s.length <= t.length ? s : t;
        final long = s.length <= t.length ? t : s;
        if (short.length >= 3) {
          final boundary = RegExp('(?:^|\\s)${RegExp.escape(short)}(?:\\s|\$)');
          if (boundary.hasMatch(long)) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Evaluates drug interactions from API DCI fields (`association_dangereuse` / `association_precaution`):
  /// - If `association_dangereuse` has a value -> Red block + display value
  /// - Else if `association_precaution` has a value -> Orange block + display value
  /// - If neither has a value -> Green block (`Aucune interaction détectée`) and display neither field
  Map<String, dynamic> evaluateDrugInteraction(
    Map<String, dynamic>? scannedProduct, {
    List<dynamic>? extraTreatments,
  }) {
    if (scannedProduct == null) {
      return {
        'level': 'none',
        'title': 'Aucune interaction détectée',
        'details': '',
        'scannedDci': '',
        'associationPrecaution': '',
        'associationDangereuse': '',
        'matchedMedications': <String>[],
      };
    }

    // 1. Enrich scanned product with catalog & locally saved DCI associations
    final bool hasServerFilteredAssociations =
        scannedProduct.containsKey('association_dangereuse') &&
        scannedProduct.containsKey('association_precaution');
    final bool serverChecked =
        scannedProduct['interaction_checked_by_server'] == true ||
        hasServerFilteredAssociations;
    final String rawServerLevel = (scannedProduct['interaction_level'] ??
            scannedProduct['interaction_status'] ??
            scannedProduct['type_interaction'] ??
            '')
        .toString()
        .toLowerCase();

    if (serverChecked) {
      final scanDciRaw = _extractDciString(scannedProduct);
      final scanDangerRaw = extractAssociationValue(scannedProduct, _dangerKeys);
      final scanPrecautionRaw =
          extractAssociationValue(scannedProduct, _precautionKeys);

      if (rawServerLevel.contains('danger') ||
          rawServerLevel.contains('rouge') ||
          scanDangerRaw.isNotEmpty) {
        final parts = <String>[
          if (scanDangerRaw.isNotEmpty) 'Association dangereuse : $scanDangerRaw',
          if (scanPrecautionRaw.isNotEmpty) 'Précaution : $scanPrecautionRaw',
        ];
        return {
          'level': 'danger',
          'title': (scannedProduct['interaction_title'] ??
                  'Interaction dangereuse avec votre prise médicamenteuse')
              .toString(),
          'details': (scannedProduct['interaction_message'] ??
                  (parts.isNotEmpty ? parts.join('\n') : scanDangerRaw))
              .toString(),
          'scannedDci': scanDciRaw,
          'associationPrecaution': scanPrecautionRaw,
          'associationDangereuse': scanDangerRaw,
          'matchedMedications': <String>[],
        };
      }

      if (rawServerLevel.contains('precaution') ||
          rawServerLevel.contains('orange') ||
          scanPrecautionRaw.isNotEmpty) {
        return {
          'level': 'precaution',
          'title': (scannedProduct['interaction_title'] ??
                  'Précaution : demander à votre pharmacien')
              .toString(),
          'details': (scannedProduct['interaction_message'] ??
                  (scanPrecautionRaw.isNotEmpty
                      ? 'Association précaution : $scanPrecautionRaw'
                      : ''))
              .toString(),
          'scannedDci': scanDciRaw,
          'associationPrecaution': scanPrecautionRaw,
          'associationDangereuse': '',
          'matchedMedications': <String>[],
        };
      }

      return {
        'level': 'none',
        'title': (scannedProduct['interaction_title'] ??
                'Aucune interaction détectée')
            .toString(),
        'details': '',
        'scannedDci': scanDciRaw,
        'associationPrecaution': '',
        'associationDangereuse': '',
        'matchedMedications': <String>[],
      };
    }

    Map<String, dynamic> enrichedScan = enrichMedicamentWithStoredInteractions(scannedProduct);
    final scanIdNorm = _normalizeId(enrichedScan['id']);
    final scanNameRaw = (enrichedScan['matched_product_name'] ??
            enrichedScan['produit'] ??
            enrichedScan['nom'] ??
            enrichedScan['detected_name_from_image'] ??
            '')
        .toString();
    final scanName = _normalizeDci(scanNameRaw);
    final scanBarcode = (enrichedScan['code_barre'] ?? enrichedScan['code'] ?? '').toString().trim();

    for (final m in _allMedicamentsList) {
      if (m is Map) {
        final mIdNorm = _normalizeId(m['id']);
        final mName = _normalizeDci((m['produit'] ?? m['nom'] ?? '').toString());
        final mCode = (m['code_barre'] ?? m['code'] ?? '').toString().trim();
        if ((scanIdNorm.isNotEmpty && mIdNorm == scanIdNorm) ||
            (scanBarcode.isNotEmpty && mCode == scanBarcode) ||
            (scanName.isNotEmpty && (mName == scanName || mName.contains(scanName) || scanName.contains(mName)))) {
          final enrichedCatalog = enrichMedicamentWithStoredInteractions(Map<String, dynamic>.from(m));
          final apiDci = _extractDciString(enrichedScan);
          final catDci = _extractDciString(enrichedCatalog);
          final apiIdDci = _normalizeId(enrichedScan['id_dci']);
          final catIdDci = _normalizeId(enrichedCatalog['id_dci']);
          final apiClasses = _extractRawField(enrichedScan, ['classes', 'classe']);
          final apiPrescription = _extractRawField(enrichedScan, ['prescription']);

          enrichedScan = {
            ...enrichedCatalog,
            ...enrichedScan,
            if (apiDci.isNotEmpty) 'dci': apiDci else if (catDci.isNotEmpty) 'dci': catDci,
            if (apiIdDci.isNotEmpty) 'id_dci': enrichedScan['id_dci'] else if (catIdDci.isNotEmpty) 'id_dci': enrichedCatalog['id_dci'],
            if (apiClasses.isNotEmpty) 'classes': apiClasses,
            if (apiPrescription.isNotEmpty) 'prescription': apiPrescription,
            if (extractAssociationValue(enrichedScan, _dangerKeys).isEmpty)
              'association_dangereuse': extractAssociationValue(enrichedCatalog, _dangerKeys),
            if (extractAssociationValue(enrichedScan, _precautionKeys).isEmpty)
              'association_precaution': extractAssociationValue(enrichedCatalog, _precautionKeys),
          };
          enrichedScan = enrichMedicamentWithStoredInteractions(enrichedScan);
          break;
        }
      }
    }

    // Check if backend already flagged an explicit interaction in getProduit response
    final fallbackServerLevel = (enrichedScan['interaction_level'] ??
            enrichedScan['interaction_status'] ??
            enrichedScan['type_interaction'] ??
            '')
        .toString()
        .toLowerCase();

    if (fallbackServerLevel.contains('danger') ||
        fallbackServerLevel.contains('rouge')) {
      final scanDciRaw = _extractDciString(enrichedScan);
      final scanDangerRaw = extractAssociationValue(enrichedScan, _dangerKeys);
      final scanPrecautionRaw =
          extractAssociationValue(enrichedScan, _precautionKeys);
      final parts = <String>[
        if (scanDangerRaw.isNotEmpty) 'Association dangereuse : $scanDangerRaw',
        if (scanPrecautionRaw.isNotEmpty) 'Précaution : $scanPrecautionRaw',
      ];
      return {
        'level': 'danger',
        'title': 'Interaction dangereuse avec votre prise médicamenteuse',
        'details': (enrichedScan['interaction_message'] ??
                (parts.isNotEmpty ? parts.join('\n') : scanDangerRaw))
            .toString(),
        'scannedDci': scanDciRaw,
        'associationPrecaution': scanPrecautionRaw,
        'associationDangereuse': scanDangerRaw,
        'matchedMedications': <String>[],
      };
    } else if (fallbackServerLevel.contains('precaution') ||
        fallbackServerLevel.contains('orange')) {
      final scanDciRaw = _extractDciString(enrichedScan);
      final scanPrecautionRaw =
          extractAssociationValue(enrichedScan, _precautionKeys);
      return {
        'level': 'precaution',
        'title': 'Précaution : demander à votre pharmacien',
        'details': (enrichedScan['interaction_message'] ??
                (scanPrecautionRaw.isNotEmpty
                    ? 'Association précaution : $scanPrecautionRaw'
                    : ''))
            .toString(),
        'scannedDci': scanDciRaw,
        'associationPrecaution': scanPrecautionRaw,
        'associationDangereuse': '',
        'matchedMedications': <String>[],
      };
    }

    final scanDciRaw = _extractDciString(enrichedScan);
    final scanDangerRaw = extractAssociationValue(enrichedScan, _dangerKeys);
    final scanPrecautionRaw = extractAssociationValue(enrichedScan, _precautionKeys);

    // If neither association_dangereuse nor association_precaution has a value -> Green block
    if (scanDangerRaw.isEmpty && scanPrecautionRaw.isEmpty) {
      return {
        'level': 'none',
        'title': 'Aucune interaction détectée',
        'details': '',
        'scannedDci': scanDciRaw,
        'associationPrecaution': '',
        'associationDangereuse': '',
        'matchedMedications': <String>[],
      };
    }

    // Collect ongoing treatments to optionally highlight any conflicting patient medication
    final ongoingTreatments = <dynamic>[
      ..._medicaments.where((item) {
        if (item is! Map) return false;
        final reste = calculerReste(
          item['date_debut']?.toString(),
          item['duree'],
          item['date_fin']?.toString(),
        );
        return (reste is int && reste > 0) || reste == '-';
      }),
      if (extraTreatments != null) ...extraTreatments,
    ];
    final effectiveTreatments = ongoingTreatments.isNotEmpty ? ongoingTreatments : _medicaments;

    final scanDangerTokens = _extractDciTokens(scanDangerRaw);
    final scanPrecautionTokens = _extractDciTokens(scanPrecautionRaw);
    final List<String> dangerMatches = [];
    final List<String> precautionMatches = [];

    for (final rawItem in effectiveTreatments) {
      if (rawItem is! Map) continue;
      final item = Map<String, dynamic>.from(rawItem);
      final nestedMed = item['medicaments'] is Map
          ? Map<String, dynamic>.from(item['medicaments'] as Map)
          : (item['medicament'] is Map ? Map<String, dynamic>.from(item['medicament'] as Map) : <String, dynamic>{});

      final medId = item['id_medicament'] ?? item['medicamentId'] ?? nestedMed['id'] ?? item['id'];
      final medIdNorm = _normalizeId(medId);
      final medDisplayName = (item['produit'] ??
              item['nom_medicament'] ??
              item['medicamentName'] ??
              nestedMed['produit'] ??
              nestedMed['nom'] ??
              item['nom'] ??
              'Traitement en cours')
          .toString()
          .trim();
      final medNameNorm = _normalizeDci(medDisplayName);

      Map<String, dynamic> fullActiveMed = {
        ...nestedMed,
        ...item,
      };
      for (final catMed in _allMedicamentsList) {
        if (catMed is Map) {
          final catIdNorm = _normalizeId(catMed['id']);
          final catName = _normalizeDci((catMed['produit'] ?? catMed['nom'] ?? '').toString());
          if ((medIdNorm.isNotEmpty && catIdNorm == medIdNorm) ||
              (medNameNorm.isNotEmpty && (catName == medNameNorm || catName.contains(medNameNorm) || medNameNorm.contains(catName)))) {
            fullActiveMed = {
              ...Map<String, dynamic>.from(catMed),
              ...fullActiveMed,
            };
            break;
          }
        }
      }
      fullActiveMed = enrichMedicamentWithStoredInteractions(fullActiveMed);

      final activeDciRaw = _extractDciString(fullActiveMed);
      final activeClassesRaw = _extractRawField(fullActiveMed, ['classes', 'classe']);
      final activeIdentityTokens = <String>{
        ..._extractDciTokens(activeDciRaw),
        ..._extractDciTokens(medNameNorm, stripPackagingNoise: true),
        ..._extractDciTokens(activeClassesRaw),
      }.toList();

      final labelWithDci = activeDciRaw.isNotEmpty
          ? '$medDisplayName ($activeDciRaw)'
          : medDisplayName;

      if (scanDangerTokens.isNotEmpty && _tokensMatch(scanDangerTokens, activeIdentityTokens)) {
        if (!dangerMatches.contains(labelWithDci)) {
          dangerMatches.add(labelWithDci);
        }
      }
      if (scanPrecautionTokens.isNotEmpty && _tokensMatch(scanPrecautionTokens, activeIdentityTokens)) {
        if (!precautionMatches.contains(labelWithDci)) {
          precautionMatches.add(labelWithDci);
        }
      }
    }

    if (scanDangerRaw.isNotEmpty) {
      final parts = <String>[
        'Association dangereuse : $scanDangerRaw',
        if (dangerMatches.isNotEmpty) 'Dans votre traitement : ${dangerMatches.join(' • ')}',
        if (scanPrecautionRaw.isNotEmpty) 'Précaution : $scanPrecautionRaw',
      ];
      return {
        'level': 'danger',
        'title': 'Interaction dangereuse avec votre prise médicamenteuse',
        'details': parts.join('\n'),
        'scannedDci': scanDciRaw,
        'associationPrecaution': scanPrecautionRaw,
        'associationDangereuse': scanDangerRaw,
        'matchedMedications': dangerMatches,
      };
    }

    final parts = <String>[
      'Association précaution : $scanPrecautionRaw',
      if (precautionMatches.isNotEmpty) 'Dans votre traitement : ${precautionMatches.join(' • ')}',
    ];
    return {
      'level': 'precaution',
      'title': 'Précaution : demander à votre pharmacien',
      'details': parts.join('\n'),
      'scannedDci': scanDciRaw,
      'associationPrecaution': scanPrecautionRaw,
      'associationDangereuse': '',
      'matchedMedications': precautionMatches,
    };
  }

  /// Detects if [targetProduct] shares the same DCI with one or more OTHER
  /// specialties taken by the patient during an overlapping period.
  /// If [startDate] / [endDate] are omitted (e.g. during a product scan),
  /// checks against currently active treatments (today).
  /// Returns `{'dci': String, 'specialties': List<String>}` or `null`.
  Map<String, dynamic>? findSameDciConflict(
    Map<String, dynamic> targetProduct, {
    DateTime? startDate,
    DateTime? endDate,
    List<dynamic>? extraTreatments,
  }) {
    DateTime? parseDateOnly(dynamic raw) {
      if (raw == null) return null;
      if (raw is DateTime) return DateTime(raw.year, raw.month, raw.day);
      final str = raw.toString().trim();
      if (str.isEmpty || str.toLowerCase() == 'null') return null;
      final parsed = DateTime.tryParse(str);
      if (parsed != null) return DateTime(parsed.year, parsed.month, parsed.day);
      return null;
    }

    bool periodsOverlap(DateTime aStart, DateTime aEnd, DateTime bStart, DateTime bEnd) {
      final s1 = aStart.isAfter(aEnd) ? aEnd : aStart;
      final e1 = aStart.isAfter(aEnd) ? aStart : aEnd;
      final s2 = bStart.isAfter(bEnd) ? bEnd : bStart;
      final e2 = bStart.isAfter(bEnd) ? bStart : bEnd;
      return !e1.isBefore(s2) && !s1.isAfter(e2);
    }

    Map<String, dynamic> enrichFromCatalog(Map<String, dynamic> med) {
      final mIdNorm = _normalizeId(med['id_medicament'] ?? med['medicamentId'] ?? med['id']);
      final mNameRaw = (med['matched_product_name'] ??
              med['medicamentName'] ??
              med['produit'] ??
              med['nom_medicament'] ??
              med['nom'] ??
              '')
          .toString()
          .trim();
      final mNameNorm = _normalizeDci(mNameRaw);

      final hasDci = _extractDciString(med).isNotEmpty;
      final hasIdDci = _normalizeId(med['id_dci']).isNotEmpty;
      if (hasDci && hasIdDci) return med;

      for (final cat in _allMedicamentsList) {
        if (cat is! Map) continue;
        final catId = _normalizeId(cat['id']);
        final catName = _normalizeDci((cat['produit'] ?? cat['nom'] ?? '').toString());
        if ((mIdNorm.isNotEmpty && catId == mIdNorm) ||
            (mNameNorm.isNotEmpty && catName == mNameNorm)) {
          return {
            ...Map<String, dynamic>.from(cat),
            ...med,
            if (!hasDci && _extractDciString(Map<String, dynamic>.from(cat)).isNotEmpty)
              'dci': _extractDciString(Map<String, dynamic>.from(cat)),
            if (!hasIdDci && _normalizeId(cat['id_dci']).isNotEmpty)
              'id_dci': cat['id_dci'],
          };
        }
      }
      return med;
    }

    final enrichedTarget = enrichFromCatalog(Map<String, dynamic>.from(targetProduct));
    final targetId = _normalizeId(
      enrichedTarget['id_medicament'] ??
          enrichedTarget['medicamentId'] ??
          enrichedTarget['id'],
    );
    final targetNameRaw = (enrichedTarget['matched_product_name'] ??
            enrichedTarget['medicamentName'] ??
            enrichedTarget['produit'] ??
            enrichedTarget['nom_medicament'] ??
            enrichedTarget['nom'] ??
            '')
        .toString()
        .trim();
    final targetNameNorm = _normalizeDci(targetNameRaw);
    final targetIdDci = _normalizeId(enrichedTarget['id_dci']);
    final targetDciRaw = _extractDciString(enrichedTarget);
    final targetDciTokens = _extractDciTokens(targetDciRaw);

    if (targetIdDci.isEmpty && targetDciTokens.isEmpty) {
      return null;
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rangeStart = startDate != null
        ? DateTime(startDate.year, startDate.month, startDate.day)
        : today;
    final rangeEnd = endDate != null
        ? DateTime(endDate.year, endDate.month, endDate.day)
        : rangeStart;

    final candidates = <dynamic>[
      ..._medicaments,
      if (extraTreatments != null) ...extraTreatments,
    ];

    final List<String> matchedSpecialties = [];
    String resolvedDciLabel = targetDciRaw;

    for (final rawItem in candidates) {
      if (rawItem is! Map) continue;
      final item = Map<String, dynamic>.from(rawItem);
      final nestedMed = item['medicaments'] is Map
          ? Map<String, dynamic>.from(item['medicaments'] as Map)
          : (item['medicament'] is Map
              ? Map<String, dynamic>.from(item['medicament'] as Map)
              : <String, dynamic>{});

      final existingId = _normalizeId(
        item['id_medicament'] ?? item['medicamentId'] ?? nestedMed['id'],
      );
      final existingNameRaw = (item['medicamentName'] ??
              item['produit'] ??
              item['nom_medicament'] ??
              item['designation'] ??
              nestedMed['produit'] ??
              nestedMed['nom'] ??
              item['nom'] ??
              '')
          .toString()
          .trim();
      final existingNameNorm = _normalizeDci(existingNameRaw);

      // Ignore the exact same specialty (that case is handled by the strict duplicate blocker)
      final bool isSameSpecialty =
          (targetId.isNotEmpty && existingId.isNotEmpty && targetId == existingId) ||
              (targetNameNorm.isNotEmpty &&
                  existingNameNorm.isNotEmpty &&
                  targetNameNorm == existingNameNorm);
      if (isSameSpecialty) continue;

      // Check overlapping period
      final existingStart = parseDateOnly(item['date_debut'] ?? item['dateDebut']);
      if (existingStart != null) {
        DateTime? existingEnd = parseDateOnly(item['date_fin'] ?? item['dateFin']);
        if (existingEnd == null) {
          final rawDuree = item['duree'];
          int dureeInt = 0;
          if (rawDuree is int) {
            dureeInt = rawDuree;
          } else if (rawDuree != null) {
            final s = rawDuree.toString().trim();
            dureeInt = int.tryParse(s) ??
                int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '') ??
                0;
          }
          existingEnd = dureeInt > 0
              ? existingStart.add(Duration(days: dureeInt))
              : existingStart;
        }
        if (!periodsOverlap(rangeStart, rangeEnd, existingStart, existingEnd)) {
          continue;
        }
      } else if (startDate == null) {
        final reste = calculerReste(
          item['date_debut']?.toString(),
          item['duree'],
          item['date_fin']?.toString(),
        );
        if (reste is int && reste <= 0) continue;
      }

      final combined = enrichFromCatalog({
        ...nestedMed,
        ...item,
      });
      final existingIdDci = _normalizeId(combined['id_dci']);
      final existingDciRaw = _extractDciString(combined);
      final existingDciTokens = _extractDciTokens(existingDciRaw);

      final bool sameDciById = targetIdDci.isNotEmpty &&
          existingIdDci.isNotEmpty &&
          targetIdDci == existingIdDci;
      final bool sameDciByTokens = targetDciTokens.isNotEmpty &&
          existingDciTokens.isNotEmpty &&
          _tokensMatch(targetDciTokens, existingDciTokens);

      if (sameDciById || sameDciByTokens) {
        if (resolvedDciLabel.isEmpty && existingDciRaw.isNotEmpty) {
          resolvedDciLabel = existingDciRaw;
        }
        final label = existingNameRaw.isNotEmpty ? existingNameRaw : 'Autre spécialité';
        if (!matchedSpecialties.any((s) => s.toLowerCase() == label.toLowerCase())) {
          matchedSpecialties.add(label);
        }
      }
    }

    if (matchedSpecialties.isEmpty) return null;
    return {
      'dci': resolvedDciLabel.isNotEmpty ? resolvedDciLabel : 'Même principe actif',
      'specialties': matchedSpecialties,
    };
  }

  /// Lookup a medication by barcode on the backend and evaluate interactions
  /// against the patient's active treatments (danger / precaution / none).
  Future<Map<String, dynamic>?> getProduitByCodeBarre(
    String codeBarre, {
    dynamic patientId,
  }) async {
    try {
      final response = await _api.post(
        'patient/getProduitByCodeBarre',
        data: {
          'code_barre': codeBarre.trim(),
          if (patientId != null) 'patientId': patientId,
        },
        useCache: false,
        forceRefresh: true,
        timeout: const Duration(seconds: 15),
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      dynamic body = response.data;
      if (body is String && body.trim().isNotEmpty) {
        try {
          body = jsonDecode(body);
        } catch (_) {}
      }
      if (body is Map) {
        return Map<String, dynamic>.from(body);
      }
    } catch (e) {
      debugPrint('Error getProduitByCodeBarre: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> getProduit({String? imageSrc, String? codeBarre, String? nom}) async {
    // Identique React patientReduce.getProduit : POST JSON { imageSrc } et la réponse
    // est directement l'objet produit ({ is_match_found, matched_product_name, ... }).
    // La reconnaissance d'image côté serveur peut durer > 10 s : on lève les timeouts
    // par défaut de l'ApiClient (10-12 s) qui coupaient la requête avant la réponse.
    const longTimeout = Duration(seconds: 120);
    Map<String, dynamic>? extractProductMap(dynamic rawBody) {
      dynamic body = rawBody;
      if (body is String && body.trim().isNotEmpty) {
        try {
          body = jsonDecode(body);
        } catch (_) {}
      }
      if (body is List && body.isNotEmpty && body.first is Map) {
        body = body.first;
      }
      if (body is Map) {
        final map = Map<String, dynamic>.from(body);
        if (map['product'] is Map) {
          return Map<String, dynamic>.from(map['product']);
        }
        if (map['result'] is Map) {
          return Map<String, dynamic>.from(map['result']);
        }
        if (map['data'] is Map) {
          return Map<String, dynamic>.from(map['data']);
        }
        return map;
      }
      return null;
    }

    try {
      final response = await _api.post(
        'patient/getProduit',
        data: {
          if (imageSrc != null) 'imageSrc': imageSrc,
          if (codeBarre != null) 'code_barre': codeBarre,
          if (nom != null) 'nom': nom,
        },
        options: Options(
          sendTimeout: longTimeout,
          receiveTimeout: longTimeout,
        ),
        timeout: longTimeout,
      );

      return extractProductMap(response.data);
    } on DioException catch (e) {
      debugPrint('getProduit DioException: $e');
      if (e.response?.data != null) {
        final errMap = extractProductMap(e.response?.data);
        if (errMap != null) return errMap;
      }
      return null;
    } catch (e) {
      debugPrint('getProduit error: $e');
      return null;
    }
  }

  Future<bool> addDispensation({
    required dynamic patientId,
    required List<Map<String, dynamic>> medicaments,
  }) async {
    try {
      final targetId = patientId ?? StorageService.getUser()?.id;
      final response = await _api.post(
        'patient/addDispensation',
        data: {
          'id': targetId,
          'patientId': targetId,
          'id_patient': targetId,
          'medicaments': medicaments,
        },
        options: Options(
          headers: {
            if (targetId != null) 'id': targetId.toString(),
          },
        ),
      );

      bool isSuccess = false;
      if (response.statusCode == 200 || response.statusCode == 201) {
        if (response.data == null) {
          isSuccess = true;
        } else if (response.data is Map) {
          final map = response.data as Map;
          if (map['error'] == true || map['error'] == 'true') {
            isSuccess = false;
          } else {
            isSuccess = true;
          }
        } else {
          // List, String, int, bool etc. returned from backend
          isSuccess = true;
        }
      }

      if (isSuccess) {
  // Section
        await fetchMedicamentsByPatient(targetId, forceRefresh: true);
        
        final medName = medicaments.isNotEmpty
            ? (medicaments.first['designation']?.toString() ??
                medicaments.first['nom']?.toString() ??
                'Nouveau traitement')
            : 'Nouveau traitement';
        NotificationService.showDispensationNotification(
          patientName: 'Observance Patient',
          medicament: medName,
          payload: 'dispensation',
        );

        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error addDispensation: $e');
      return false;
    }
  }

  Future<void> fetchPatientPoints() async {
    final userId = StorageService.getUser()?.id;
    // Hydrater immédiatement depuis le cache local pour le mode hors-ligne
    if (userId != null) {
      final cached = StorageService.getPatientHealthProfileCache(userId);
      if (cached != null) {
        _totalPoints = int.tryParse(cached['total_points']?.toString() ?? '0') ?? _totalPoints;
        final cachedId = cached['identifiant']?.toString() ?? '';
        final cachedNom = cached['nom']?.toString() ?? '';
        final cachedEmail = cached['email']?.toString() ?? '';
        if (cachedId.isNotEmpty) _identifiant = cachedId;
        if (cachedNom.isNotEmpty) _nom = cachedNom;
        if (cachedEmail.isNotEmpty) _email = cachedEmail;
      }
    }

    _isLoadingPoints = true;
    notifyListeners();

    try {
      final response = await _api.post('user/getPatientPoint');
      if (response.data is Map) {
        final data = response.data;
        _totalPoints = int.tryParse(data['total_points']?.toString() ?? '0') ?? 0;
        final users = data['users'];
        if (users is Map) {
          _identifiant = users['identifiant']?.toString() ?? '';
          _nom = users['nom']?.toString() ?? '';
          _email = users['email']?.toString() ?? '';
        }
        if (userId != null) {
          await StorageService.savePatientHealthProfileCache(userId, {
            'total_points': _totalPoints,
            'identifiant': _identifiant,
            'nom': _nom,
            'email': _email,
            'savedAt': DateTime.now().toIso8601String(),
          });
        }
      }
    } catch (e) {
      // Conserver les données hydratées depuis le cache local (mode hors-ligne)
    } finally {
      _isLoadingPoints = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> getFichePatient(String identifier) async {
    final cleanNum = identifier.trim();
    if (cleanNum.isEmpty) return null;

    try {
      final response = await _api.post(
        'user/getFichePatient',
        data: {'num': cleanNum},
        options: Options(
          headers: {
            'num': cleanNum,
          },
        ),
      );

      if (response.data is Map) {
        final map = Map<String, dynamic>.from(response.data);
        if (map['error'] == true || map['id'] == null) {
          return null;
        }
        return map;
      }
    } catch (e) {
      debugPrint('Error getFichePatient: $e');
    }
    return null;
  }

  /// Récupère la photo du médicament + la vidéo d'éducation thérapeutique associée
  Future<Map<String, dynamic>?> getMedicamentEducation(dynamic medicamentId) async {
    if (medicamentId == null) return null;
    try {
      final response = await _api.post(
        'patient/getMedicamentEducation',
        data: {'id_medicament': medicamentId},
        useCache: true,
        timeout: const Duration(seconds: 20),
      );
      if (response.data is Map) {
        return Map<String, dynamic>.from(response.data as Map);
      }
    } catch (e) {
      debugPrint('getMedicamentEducation error: $e');
    }
    return null;
  }

  /// Met à jour les heures de prise d'un traitement côté serveur (best-effort)
  Future<bool> updateMedicamentTimes({
    required dynamic id,
    required List<String> times,
  }) async {
    try {
      final response = await _api.post(
        'patient/updateMedicamentTimes',
        data: {
          'id': id,
          'times': times,
        },
        useCache: false,
        forceRefresh: true,
      );
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('updateMedicamentTimes error (saved locally): $e');
      return false;
    }
  }

  Future<bool> declarerScan({
    String? captureBase64,
    String? codeBarre,
    String? typeScan,
    String? message,
    DateTime? dateScan,
  }) async {
    try {
      final response = await _api.post(
        'patient/declarerScan',
        data: {
          if (captureBase64 != null && captureBase64.isNotEmpty)
            'capture_base64': captureBase64,
          if (codeBarre != null && codeBarre.isNotEmpty) 'code_barre': codeBarre,
          if (typeScan != null && typeScan.isNotEmpty) 'type_scan': typeScan,
          if (message != null && message.isNotEmpty) 'message': message,
          'date_scan': (dateScan ?? DateTime.now()).toIso8601String(),
        },
        timeout: const Duration(seconds: 30),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        if (response.data is Map) {
          return response.data['success'] != false;
        }
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('Error declarerScan: $e');
      return false;
    }
  }
}
