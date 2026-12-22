import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../network/api_client.dart';
import '../services/video_cache_service.dart';
import 'locale_provider.dart';

class TraitementProvider extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  List<dynamic> _traitements = [];
  bool _isLoading = false;
  String? _selectedCategory;
  String _searchQuery = '';
  Future<void>? _inFlightFetch;

  List<dynamic> get traitements => _traitements;
  bool get isLoading => _isLoading;
  String? get selectedCategory => _selectedCategory;
  String get searchQuery => _searchQuery;

  void clearCache() {
    _traitements = [];
    _isLoading = false;
    _selectedCategory = null;
    _searchQuery = '';
    _inFlightFetch = null;
    VideoCacheService.clearMemoryPool();
    notifyListeners();
  }

  List<Map<String, dynamic>> get categories {
    final List<Map<String, dynamic>> cats = [];
    final Set<dynamic> seenIds = {};

    for (final item in _traitements) {
      if (item is Map && item['categories'] is Map) {
        final cat = item['categories'] as Map<String, dynamic>;
        final id = cat['id'];
        if (id != null && !seenIds.contains(id)) {
          seenIds.add(id);
          cats.add(cat);
        }
      }
    }
    return cats;
  }

  List<dynamic> get filteredTraitements {
    return _traitements.where((item) {
      if (item is! Map) return false;
      final nom = (item['nom'] ?? '').toString().toLowerCase();
      final doctor = (item['doctor'] ?? '').toString().toLowerCase();
      final catName = (item['categories'] is Map ? item['categories']['nom'] ?? '' : '').toString().toLowerCase();

      final matchesQuery = _searchQuery.isEmpty ||
          nom.contains(_searchQuery.toLowerCase()) ||
          doctor.contains(_searchQuery.toLowerCase()) ||
          catName.contains(_searchQuery.toLowerCase());

      final catId = item['categories'] is Map ? item['categories']['id']?.toString() : null;
      final matchesCategory = _selectedCategory == null || _selectedCategory!.isEmpty || catId == _selectedCategory;

      return matchesQuery && matchesCategory;
    }).toList();
  }

  void setCategory(String? catId) {
    _selectedCategory = catId;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  Future<void> fetchTraitements({int? annee, dynamic patientId, int? idRole, bool forceRefresh = false}) async {
    if (_traitements.isNotEmpty && !forceRefresh) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    if (_inFlightFetch != null) {
      if (!forceRefresh) return _inFlightFetch;
      try {
        await _inFlightFetch;
      } catch (_) {}
    }
    _inFlightFetch = _doFetchTraitements(
      annee: annee,
      patientId: patientId,
      idRole: idRole,
      forceRefresh: forceRefresh,
    );
    try {
      await _inFlightFetch;
    } finally {
      _inFlightFetch = null;
    }
  }

  Future<void> _doFetchTraitements({
    int? annee,
    dynamic patientId,
    int? idRole,
    bool forceRefresh = false,
  }) async {
    if (_traitements.isEmpty) {
      _isLoading = true;
      notifyListeners();
    }

    final currentYear = annee ?? DateTime.now().year;

    try {
      if (idRole == 1) {
        final response = await _api.post(
          'traitement/allTraitement',
          data: {'annee': currentYear},
          useCache: !forceRefresh,
          forceRefresh: forceRefresh,
        );
        if (response.data is List) {
          _traitements = response.data;
        } else {
          _traitements = [];
        }
      } else {
        final response = await _api.post(
          'traitement/getTraitementsByPatient',
          data: {'annee': currentYear, 'id_patient': patientId},
          useCache: !forceRefresh,
          forceRefresh: forceRefresh,
        );
        if (response.data is List) {
          _traitements = response.data;
        } else {
          _traitements = [];
        }
      }
      _warmUpFirstVideo();
    } catch (e) {
      // Conserver la liste déjà chargée en cas d'erreur réseau passagère
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Retourne le fichier vidéo correspondant à la langue active (`video_ar` en arabe si disponible,
  /// sinon fallback sur `video` en français).
  static String? resolveVideoForLocale(
    Map<String, dynamic>? item, {
    bool? isArabic,
  }) {
    if (item == null) return null;
    final useAr = isArabic ?? LocaleProvider.isArabicGlobal;
    final rawAr = (item['video_ar'] ?? item['videoAr'] ?? '').toString().trim();
    final rawFr = (item['video'] ?? '').toString().trim();
    if (useAr && rawAr.isNotEmpty && rawAr.toLowerCase() != 'null') {
      return rawAr;
    }
    if (rawFr.isNotEmpty && rawFr.toLowerCase() != 'null') {
      return rawFr;
    }
    if (rawAr.isNotEmpty && rawAr.toLowerCase() != 'null') {
      return rawAr;
    }
    return null;
  }

  void _warmUpFirstVideo() {
    for (final item in _traitements) {
      if (item is Map) {
        final rawVideo = resolveVideoForLocale(Map<String, dynamic>.from(item));
        if (rawVideo != null && rawVideo.isNotEmpty) {
          VideoCacheService.warmUpVideo(rawVideo);
          break;
        }
      }
    }
  }

  Future<Map<String, dynamic>?> getTraitementById(dynamic id) async {
    try {
      final response = await _api.post(
        'traitement/getTraitement',
        options: Options(headers: {'id': id.toString()}),
      );
      if (response.data is Map) {
        return Map<String, dynamic>.from(response.data);
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<bool> sendQuizResponse({
    required dynamic patientId,
    required int point,
    required dynamic traitementId,
  }) async {
    try {
      final response = await _api.post(
        'traitement/sendResponse',
        data: {
          'id_patient': patientId,
          'point': point,
          'id_traitement': traitementId,
        },
      );
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }
}
