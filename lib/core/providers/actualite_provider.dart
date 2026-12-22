import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../models/actualite_model.dart';
import '../network/api_client.dart';

class ActualiteProvider extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  List<ActualiteModel> _allActualites = [];
  List<ActualiteModel> _filteredActualites = [];
  List<ThemeModel> _themes = [];
  bool _isLoading = false;
  String? _errorMessage;
  String _searchQuery = '';
  int? _selectedThemeId;
  bool _isAdminMode = false;
  DateTime? _serverNow;

  List<ActualiteModel> get actualites => _filteredActualites;
  List<ActualiteModel> get allActualites => _allActualites;
  List<ThemeModel> get themes => _themes;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  int? get selectedThemeId => _selectedThemeId;
  String get searchQuery => _searchQuery;
  DateTime get referenceNow => _serverNow ?? DateTime.now();

  void clearCache() {
    _allActualites = [];
    _filteredActualites = [];
    _themes = [];
    _isLoading = false;
    _errorMessage = null;
    _searchQuery = '';
    _selectedThemeId = null;
    _isAdminMode = false;
    notifyListeners();
  }

  void _updateServerTimeFromResponse(dynamic response) {
    try {
      if (response is Response) {
        final dateHeader = response.headers.value('date');
        if (dateHeader != null && dateHeader.isNotEmpty) {
          _serverNow = HttpDate.parse(dateHeader).toLocal();
        }
      }
    } catch (_) {}
  }

  Future<void> fetchActualites({bool forceRefresh = false, bool isAdmin = false}) async {
    _isAdminMode = isAdmin;
    if (forceRefresh) {
      _api.clearCache('settings');
      _api.clearCache('theme');
    } else if (_allActualites.isNotEmpty) {
      _refreshInBackground(isAdmin: isAdmin);
      return;
    }

    if (_allActualites.isEmpty) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }

    try {
      // 1. Fetch Themes (Cached for 5 minutes)
      await fetchThemes(forceRefresh: forceRefresh);

      // 2. Fetch Actualites
      final endpoint = isAdmin ? 'settings/allActualite' : 'settings/allActiveActualite';
      dynamic response;
      try {
        response = await _api.post(
          endpoint,
          data: {},
          useCache: !forceRefresh,
          cacheDuration: const Duration(minutes: 2),
        );
      } catch (_) {
        if (!isAdmin) {
          response = await _api.post(
            'settings/allActualites',
            data: {},
            useCache: !forceRefresh,
            cacheDuration: const Duration(minutes: 2),
          );
        } else {
          rethrow;
        }
      }

      _updateServerTimeFromResponse(response);

      if (response.data != null && response.data is List) {
        final list = response.data as List;
        _allActualites = list
            .map((item) => ActualiteModel.fromJson(item as Map<String, dynamic>))
            .toList();
        _sortActualitesNewestFirst(_allActualites);
      }

      _applyFilters();
    } catch (e) {
      if (_allActualites.isEmpty) {
        _errorMessage = 'Erreur lors du chargement des actualités.';
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> fetchThemes({bool forceRefresh = false}) async {
    try {
      final themeRes = await _api.post(
        'theme/allTheme',
        data: {},
        useCache: !forceRefresh,
        cacheDuration: const Duration(minutes: 5),
      );
      _updateServerTimeFromResponse(themeRes);
      if (themeRes.data != null && themeRes.data is List) {
        _themes = (themeRes.data as List)
            .map((item) => ThemeModel.fromJson(item as Map<String, dynamic>))
            .toList();
        notifyListeners();
      }
    } catch (_) {}
  }

  void _refreshInBackground({bool isAdmin = false}) async {
    try {
      final endpoint = isAdmin ? 'settings/allActualite' : 'settings/allActiveActualite';
      final response = await _api.post(endpoint, data: {});
      _updateServerTimeFromResponse(response);
      if (response.data != null && response.data is List) {
        final list = response.data as List;
        _allActualites = list
            .map((item) => ActualiteModel.fromJson(item as Map<String, dynamic>))
            .toList();
        _sortActualitesNewestFirst(_allActualites);
        _applyFilters();
        notifyListeners();
      }
    } catch (_) {}
  }

  // Changer l'état d'une actualité (Activer / Désactiver)
  Future<bool> changeEtatActualite(int id) async {
    try {
      final res = await _api.put('settings/changeEtatActualite/$id');
      if (res.statusCode == 200 || res.statusCode == 201) {
        // Re-fetch or update locally
        await fetchActualites(forceRefresh: true, isAdmin: _isAdminMode);
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  // Obtenir les détails d'une actualité par ID
  Future<ActualiteModel?> getActualiteById(int id) async {
    try {
      final res = await _api.post(
        'settings/getActualite',
        options: Options(headers: {'id': id}),
      );
      if (res.data != null && res.data is Map) {
        return ActualiteModel.fromJson(Map<String, dynamic>.from(res.data));
      }
    } catch (_) {}
    return null;
  }

  // Ajouter ou Modifier une actualité
  Future<bool> saveActualite({
    int? id,
    required String titre,
    required String description,
    int? idTheme,
    String? imagePath,
    String? videoPath,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final Map<String, dynamic> formMap = {
        'id': id ?? 0,
        'titre': titre,
        'description': description,
      };

      if (idTheme != null) {
        formMap['id_theme'] = idTheme;
      }

      if (imagePath != null && imagePath.isNotEmpty) {
        formMap['image'] = await MultipartFile.fromFile(
          imagePath,
          filename: imagePath.split('/').last.split(r'\').last,
        );
      }

      if (videoPath != null && videoPath.isNotEmpty) {
        formMap['video'] = await MultipartFile.fromFile(
          videoPath,
          filename: videoPath.split('/').last.split(r'\').last,
        );
      }

      final formData = FormData.fromMap(formMap);
      final response = await _api.post('settings/addActualite', data: formData);

      if (response.statusCode == 200 || response.statusCode == 201) {
        await fetchActualites(forceRefresh: true, isAdmin: _isAdminMode);
        _isLoading = false;
        notifyListeners();
        return true;
      }
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _isLoading = false;
      _errorMessage = 'Erreur lors de l\'enregistrement de l\'actualité.';
      notifyListeners();
      return false;
    }
  }

  // Ajouter une vue
  Future<void> addVue({required int id, int? idUser}) async {
    try {
      await _api.post('settings/addVueActualite', data: {
        'id': id,
        'idUser': idUser,
      });
    } catch (_) {}
  }

  void setSelectedTheme(int? themeId) {
    if (_selectedThemeId == themeId) return;
    _selectedThemeId = themeId;
    _applyFilters();
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query.trim().toLowerCase();
    _applyFilters();
    notifyListeners();
  }

  void _sortActualitesNewestFirst(List<ActualiteModel> list) {
    list.sort((a, b) {
      final dateA = parseActualiteDate(a.createdAt);
      final dateB = parseActualiteDate(b.createdAt);
      if (dateA != null && dateB != null) {
        final cmp = dateB.compareTo(dateA);
        if (cmp != 0) return cmp;
      } else if (dateB != null) {
        return 1;
      } else if (dateA != null) {
        return -1;
      }
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
  }

  void _applyFilters() {
    _sortActualitesNewestFirst(_allActualites);
    _filteredActualites = _allActualites.where((item) {
      // Theme filter
      if (_selectedThemeId != null && item.idTheme != _selectedThemeId) {
        return false;
      }
      // Search filter
      if (_searchQuery.isNotEmpty) {
        final title = (item.titre ?? '').toLowerCase();
        final desc = (item.description ?? '').toLowerCase();
        if (!title.contains(_searchQuery) && !desc.contains(_searchQuery)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  static DateTime? parseActualiteDate(String? dateStr) {
    if (dateStr == null || dateStr.trim().isEmpty) return null;
    final raw = dateStr.trim();
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return parsed.toLocal();

    final m = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})').firstMatch(raw);
    if (m != null) {
      final d = int.tryParse(m.group(1)!) ?? 1;
      final mo = int.tryParse(m.group(2)!) ?? 1;
      final y = int.tryParse(m.group(3)!) ?? 2000;
      return DateTime(y, mo, d);
    }
    return null;
  }

  String getThemeName(ActualiteModel act) {
    if (act.idTheme != null) {
      for (final t in _themes) {
        if (t.id == act.idTheme && t.nom.trim().isNotEmpty) {
          return t.nom.trim();
        }
      }
    }
    if (act.themeNom != null && act.themeNom!.trim().isNotEmpty) {
      return act.themeNom!.trim();
    }
    return 'Général';
  }

  String formatTimeAgo(String? dateStr) {
    if (dateStr == null || dateStr.isEmpty) return 'Récemment';
    try {
      final date = parseActualiteDate(dateStr);
      if (date == null) return dateStr;
      final diff = referenceNow.difference(date);
      if (diff.inDays > 365) {
        final years = (diff.inDays / 365).floor();
        return 'il y a $years an${years > 1 ? 's' : ''}';
      } else if (diff.inDays > 30) {
        final months = (diff.inDays / 30).floor();
        return 'il y a $months mois';
      } else if (diff.inDays > 0) {
        return 'il y a ${diff.inDays} jour${diff.inDays > 1 ? 's' : ''}';
      } else if (diff.inHours > 0) {
        return 'il y a ${diff.inHours} h';
      } else if (diff.inMinutes > 0) {
        return 'il y a ${diff.inMinutes} min';
      } else {
        return "À l'instant";
      }
    } catch (_) {
      return dateStr;
    }
  }

  /// Retourne la dernière actualité active de type INDUSTRIE publiée il y a moins de [maxDays] jours
  ActualiteModel? getLatestRecentOfficineActualite({int maxDays = 7}) {
    final refNow = referenceNow;
    final deviceNow = DateTime.now();

    final candidates = <MapEntry<ActualiteModel, DateTime>>[];

    for (final act in _allActualites) {
      if (act.etat != 1) continue;

      final themeName = getThemeName(act).toLowerCase();
      final rawThemeNom = (act.themeNom ?? '').toLowerCase();
      final isIndustrie = themeName.contains('industrie') || rawThemeNom.contains('industrie');
      if (!isIndustrie) continue;

      final createdDate = parseActualiteDate(act.createdAt);
      if (createdDate == null) continue;

      final diffRef = refNow.difference(createdDate);
      final diffDevice = deviceNow.difference(createdDate);

      final isRecentByRef = diffRef.inHours >= -24 && diffRef.inHours < maxDays * 24;
      final isRecentByDevice = diffDevice.inHours >= -24 && diffDevice.inHours < maxDays * 24;

      if (isRecentByRef || isRecentByDevice) {
        candidates.add(MapEntry(act, createdDate));
      }
    }

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final dateCmp = b.value.compareTo(a.value);
      if (dateCmp != 0) return dateCmp;
      return (b.key.id ?? 0).compareTo(a.key.id ?? 0);
    });

    return candidates.first.key;
  }
}
