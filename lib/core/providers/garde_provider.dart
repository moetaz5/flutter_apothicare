import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import '../constants/app_constants.dart';
import '../models/garde_model.dart';
import '../network/api_client.dart';
import '../utils/crypto_helper.dart';
import 'locale_provider.dart';

double _fastHaversineKm(double lat1, double lon1, double lat2, double lon2) {
  const double p = 0.017453292519943295; // Math.PI / 180
  final double a = 0.5 -
      cos((lat2 - lat1) * p) / 2 +
      cos(lat1 * p) * cos(lat2 * p) * (1 - cos((lon2 - lon1) * p)) / 2;
  return 12742 * asin(sqrt(a > 0 ? a : 0));
}

({List<GardeModel> gardes, List<String> searchIndices}) _parseAndSortGardesIsolate(
  Map<String, dynamic> args,
) {
  final rawList = args['rawList'] as List;
  final refLat = (args['refLat'] as num).toDouble();
  final refLng = (args['refLng'] as num).toDouble();

  final parsed = <GardeModel>[];
  for (final item in rawList) {
    if (item is Map) {
      final map = item is Map<String, dynamic> ? item : Map<String, dynamic>.from(item);
      var garde = GardeModel.fromJson(map);
      if (garde.lat != null && garde.lng != null && garde.lat != 0) {
        final dist = _fastHaversineKm(refLat, refLng, garde.lat!, garde.lng!);
        garde = garde.copyWithDistance(dist);
      }
      parsed.add(garde);
    }
  }

  parsed.sort((a, b) => (a.distanceInKm ?? 99999).compareTo(b.distanceInKm ?? 99999));

  final indices = parsed
      .map(
        (g) =>
            '${g.nomPharmacieFr ?? ''} ${g.nomPharmacieAr ?? ''} ${g.adresseFr ?? ''} ${g.adresseAr ?? ''} ${g.tel ?? ''}'
                .toLowerCase(),
      )
      .toList(growable: false);

  return (gardes: parsed, searchIndices: indices);
}

class GardeProvider extends ChangeNotifier {
  final ApiClient _api = ApiClient();

  List<GardeModel> _allGardes = [];
  List<GardeModel> _filteredGardes = [];
  List<String> _searchIndices = []; // precomputed lowercase search strings for high performance
  final Map<int, ({String? nomAr, String? adresseAr, String? gouvernorat, String? tel, List<String> services, bool hasInjection, bool hasVeterinaire})> _detailsCache = {};
  final Set<int> _fetchingDetailsIds = {};
  bool _isEnrichingAllServices = false;
  bool _isLoading = false;
  bool _isOfflineData = false;
  DateTime? _cachedAt;
  String? _errorMessage;
  Position? _currentPosition;
  String _searchQuery = '';
  String _filterType = 'Tous'; // 'Tous', 'Jour', 'Nuit'

  // Fraîcheur des données : la liste des gardes dépend de l'heure (jour / nuit).
  // L'app peut rester ouverte en arrière-plan pendant des heures : une liste
  // chargée le jour ne doit JAMAIS être réutilisée la nuit.
  static const Duration maxDataAge = Duration(minutes: 5);
  DateTime? _lastFetchedAt;
  Future<void>? _inFlightFetch;
  double? _lastSortedLat;
  double? _lastSortedLng;
  DateTime? _lastLocationFetchAt;

  DateTime? get lastFetchedAt => _lastFetchedAt;

  /// true si la liste est vide, trop ancienne, ou chargée dans une autre heure/journée
  bool get isStale {
    if (_allGardes.isEmpty || _lastFetchedAt == null) return true;
    final now = DateTime.now();
    final last = _lastFetchedAt!;
    if (now.difference(last) > maxDataAge || now.isBefore(last)) return true;
    // Changement d'heure (ex: passage 20h -> 21h, bascule jour/nuit)
    return now.year != last.year || now.month != last.month || now.day != last.day || now.hour != last.hour;
  }

  List<GardeModel> get gardes => _filteredGardes;
  List<GardeModel> get allGardes => _allGardes;
  bool get isLoading => _isLoading;
  bool get isOfflineData => _isOfflineData;
  DateTime? get cachedAt => _cachedAt;
  String? get errorMessage => _errorMessage;
  Position? get currentPosition => _currentPosition;
  String get filterType => _filterType;

  bool _matchesFilters(GardeModel g, int index) {
    if (_filterType != 'Tous') {
      final gType = g.typeGarde?.toLowerCase() ?? 'jour';
      if (gType != _filterType.toLowerCase()) return false;
    }

    if (_searchQuery.isNotEmpty) {
      if (index < _searchIndices.length) {
        if (!_searchIndices[index].contains(_searchQuery)) return false;
      } else {
        final name = (g.nomPharmacieFr ?? '').toLowerCase();
        final nameAr = (g.nomPharmacieAr ?? '').toLowerCase();
        final addr = (g.adresseFr ?? '').toLowerCase();
        final addrAr = (g.adresseAr ?? '').toLowerCase();
        final tel = (g.tel ?? '').toLowerCase();
        if (!name.contains(_searchQuery) &&
            !nameAr.contains(_searchQuery) &&
            !addr.contains(_searchQuery) &&
            !addrAr.contains(_searchQuery) &&
            !tel.contains(_searchQuery)) {
          return false;
        }
      }
    }

    return true;
  }

  // Calculate distance between coordinates
  double _calculateDistance(double lat1, double lon1, double lat2, double lon2) {
    return _fastHaversineKm(lat1, lon1, lat2, lon2);
  }

  void _rebuildSearchIndices() {
    _searchIndices = _allGardes
        .map(
          (g) =>
              '${g.nomPharmacieFr ?? ''} ${g.nomPharmacieAr ?? ''} ${g.adresseFr ?? ''} ${g.adresseAr ?? ''} ${g.tel ?? ''}'
                  .toLowerCase(),
        )
        .toList(growable: false);
  }

  // Fetch Duty Pharmacies (Gardes) with fast caching
  Future<void> fetchGardes({
    bool isNightOnly = false,
    bool forceRefresh = false,
    Position? position,
    bool fetchLocation = true,
  }) async {
    if (position != null) {
      _currentPosition = position;
    }
    // Réutiliser la mémoire UNIQUEMENT si les données sont fraîches
    if (!forceRefresh && !isStale) {
      if (position != null) {
        resetToProximity(limit: 20, position: position);
      } else {
        _isLoading = false;
        notifyListeners();
      }
      return;
    }

    // Éviter les appels concurrents (carte + reprise de l'app en même temps)
    if (_inFlightFetch != null) return _inFlightFetch;
    _inFlightFetch = _doFetchGardes(isNightOnly: isNightOnly, fetchLocation: fetchLocation);
    try {
      await _inFlightFetch;
    } finally {
      _inFlightFetch = null;
    }
  }

  Future<File?> _getGardesCacheFile({bool isNightOnly = false}) async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final name = isNightOnly ? 'cached_gardes_night.json' : 'cached_gardes_all.json';
      return File('${dir.path}${Platform.pathSeparator}$name');
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveGardesCache(List rawList, {bool isNightOnly = false}) async {
    try {
      final file = await _getGardesCacheFile(isNightOnly: isNightOnly);
      if (file == null) return;
      final payload = jsonEncode({
        'savedAt': DateTime.now().toIso8601String(),
        'data': rawList,
      });
      await file.writeAsString(payload, flush: true);
    } catch (e) {
      debugPrint('GardeProvider _saveGardesCache error: $e');
    }
  }

  Future<({List<dynamic> data, DateTime? savedAt})?> _loadGardesCache({
    bool isNightOnly = false,
  }) async {
    try {
      File? file = await _getGardesCacheFile(isNightOnly: isNightOnly);
      if (file == null || !await file.exists()) {
        if (isNightOnly) {
          file = await _getGardesCacheFile(isNightOnly: false);
        }
      }
      if (file == null || !await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;
      final decoded = jsonDecode(content);
      if (decoded is Map && decoded['data'] is List) {
        final savedAt = DateTime.tryParse(decoded['savedAt']?.toString() ?? '');
        return (data: decoded['data'] as List, savedAt: savedAt);
      }
      if (decoded is List) {
        return (data: decoded, savedAt: null);
      }
    } catch (e) {
      debugPrint('GardeProvider _loadGardesCache error: $e');
    }
    return null;
  }

  Future<void> _applyParsedGardesList(
    List rawList, {
    required bool isOffline,
    DateTime? savedAt,
  }) async {
    final currLat = _currentPosition?.latitude;
    final currLng = _currentPosition?.longitude;
    final hasLocation = currLat != null && currLng != null && currLat != 0 && currLng != 0;

    final refLat = hasLocation ? currLat : 34.7406; // Default Sfax / Tunisia center
    final refLng = hasLocation ? currLng : 10.7603;

    final parsed = await compute(_parseAndSortGardesIsolate, {
      'rawList': rawList,
      'refLat': refLat,
      'refLng': refLng,
    });

    _allGardes = parsed.gardes;
    _searchIndices = parsed.searchIndices;
    _lastSortedLat = refLat;
    _lastSortedLng = refLng;

    if (_detailsCache.isNotEmpty) {
      for (int i = 0; i < _allGardes.length; i++) {
        final garde = _allGardes[i];
        final cached = garde.id != null ? _detailsCache[garde.id!] : null;
        if (cached != null) {
          _allGardes[i] = garde.copyWithArabicDetails(
            nomAr: cached.nomAr,
            adresseAr: cached.adresseAr,
            gouvernorat: cached.gouvernorat,
            tel: cached.tel,
            services: cached.services,
            hasInjection: cached.hasInjection,
            hasVeterinaire: cached.hasVeterinaire,
            detailsLoaded: true,
          );
        }
      }
      _rebuildSearchIndices();
    }

    _isOfflineData = isOffline;
    _cachedAt = savedAt ?? DateTime.now();
    _errorMessage = null;
    _applyFilters(notify: false);
    if (!isOffline) {
      _lastFetchedAt = DateTime.now();
    }
  }

  Future<void> _doFetchGardes({bool isNightOnly = false, bool fetchLocation = true}) async {
    final previousGardes = List<GardeModel>.from(_allGardes);
    final previousIndices = List<String>.from(_searchIndices);

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // 1. Get last known location instantly without waiting
      if (fetchLocation && _currentPosition == null) {
        Geolocator.getLastKnownPosition().then((pos) {
          if (pos != null) {
            _currentPosition = pos;
            if (_allGardes.isNotEmpty) {
              _recomputeDistancesAndSort();
            }
          }
        }).catchError((_) {});
      }

      // 2. Fetch API data immediately
      final endpoint = isNightOnly
          ? 'garde/allGardes'
          : 'garde/getGardesForPatientRecupereGarde';
      final response = await _api.post(
        endpoint,
        data: {},
        options: isNightOnly
            ? Options(receiveTimeout: const Duration(seconds: 45))
            : Options(
                receiveTimeout: const Duration(seconds: 45),
                headers: const {
                  'Accept': 'application/json',
                  'Content-Type': 'application/json',
                  'x-api-token': AppConstants.gardeApiToken,
                },
              ),
        useCache: false,
        forceRefresh: true,
        timeout: const Duration(seconds: 45),
      );

      if (response.statusCode == 200 && response.data != null && response.data is List) {
        final rawList = response.data as List;
        await _applyParsedGardesList(rawList, isOffline: false, savedAt: DateTime.now());
        unawaited(_saveGardesCache(rawList, isNightOnly: isNightOnly));
      } else {
        throw Exception('Invalid response status ${response.statusCode}');
      }
      _isLoading = false;
      notifyListeners();

      // 3. Request fresh GPS coordinates in background without blocking UI
      if (fetchLocation) {
        final now = DateTime.now();
        if (_lastLocationFetchAt == null ||
            now.difference(_lastLocationFetchAt!) > const Duration(seconds: 30)) {
          _updateLocationInBackground();
        }
      }
    } catch (e) {
      // Fallback hors-ligne : charger le cache fichier local (accessible patients + pharmaciens)
      final cached = await _loadGardesCache(isNightOnly: isNightOnly);
      if (cached != null && cached.data.isNotEmpty) {
        await _applyParsedGardesList(
          cached.data,
          isOffline: true,
          savedAt: cached.savedAt,
        );
      } else if (previousGardes.isNotEmpty) {
        _allGardes = previousGardes;
        _searchIndices = previousIndices;
        _isOfflineData = true;
        _errorMessage = null;
        _applyFilters(notify: false);
      } else {
        _errorMessage = 'Impossible de charger la liste des pharmacies.';
      }
      _isLoading = false;
      notifyListeners();
    }
  }

  void _updateLocationInBackground() async {
    _lastLocationFetchAt = DateTime.now();
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.always || permission == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 4),
        );
        if (pos.latitude != 0 && pos.longitude != 0) {
          _currentPosition = pos;
          _recomputeDistancesAndSort();
        }
      }
    } catch (_) {}
  }

  void _recomputeDistancesAndSort() {
    if (_currentPosition == null || _allGardes.isEmpty) return;
    final currLat = _currentPosition!.latitude;
    final currLng = _currentPosition!.longitude;
    if (currLat == 0 && currLng == 0) return;

    if (_lastSortedLat != null &&
        _lastSortedLng != null &&
        _fastHaversineKm(_lastSortedLat!, _lastSortedLng!, currLat, currLng) < 0.05) {
      _applyFilters(notify: true);
      return;
    }

    for (int i = 0; i < _allGardes.length; i++) {
      final garde = _allGardes[i];
      if (garde.lat != null && garde.lng != null && garde.lat != 0) {
        final dist = _calculateDistance(currLat, currLng, garde.lat!, garde.lng!);
        _allGardes[i] = garde.copyWithDistance(dist);
      }
    }

    _allGardes.sort((a, b) => (a.distanceInKm ?? 99999).compareTo(b.distanceInKm ?? 99999));
    _rebuildSearchIndices();
    _lastSortedLat = currLat;
    _lastSortedLng = currLng;
    _applyFilters(notify: true);
  }

  int get totalOpenCount => _allGardes.length;

  void clearCache() {
    _allGardes = [];
    _filteredGardes = [];
    _searchIndices = [];
    _detailsCache.clear();
    _fetchingDetailsIds.clear();
    _lastFetchedAt = null;
    _lastSortedLat = null;
    _lastSortedLng = null;
    _lastLocationFetchAt = null;
    _inFlightFetch = null;
    _searchQuery = '';
    _filterType = 'Tous';
    _isLoading = false;
    _errorMessage = null;
    notifyListeners();
  }

  void resetToProximity({int limit = 20, Position? position}) {
    if (position != null) {
      _currentPosition = position;
    }
    _searchQuery = '';
    _filterType = 'Tous';

    if (_allGardes.isEmpty) return;

    final currLat = _currentPosition?.latitude;
    final currLng = _currentPosition?.longitude;
    final hasLocation = currLat != null && currLng != null && currLat != 0 && currLng != 0;

    final refLat = hasLocation ? currLat : 34.7406;
    final refLng = hasLocation ? currLng : 10.7603;

    if (_lastSortedLat != null &&
        _lastSortedLng != null &&
        _fastHaversineKm(_lastSortedLat!, _lastSortedLng!, refLat, refLng) < 0.05) {
      _applyFilters(notify: true, limit: limit);
      return;
    }

    for (int i = 0; i < _allGardes.length; i++) {
      final g = _allGardes[i];
      if (g.lat != null && g.lng != null && g.lat != 0) {
        final dist = _calculateDistance(refLat, refLng, g.lat!, g.lng!);
        _allGardes[i] = g.copyWithDistance(dist);
      }
    }

    _allGardes.sort((a, b) => (a.distanceInKm ?? 99999).compareTo(b.distanceInKm ?? 99999));
    _rebuildSearchIndices();
    _lastSortedLat = refLat;
    _lastSortedLng = refLng;
    _applyFilters(notify: true, limit: limit);
  }

  void searchInArea(double centerLat, double centerLng, {int limit = 20}) {
    if (_allGardes.isEmpty) return;

    for (int i = 0; i < _allGardes.length; i++) {
      final garde = _allGardes[i];
      if (garde.lat != null && garde.lng != null && garde.lat != 0) {
        final dist = _calculateDistance(centerLat, centerLng, garde.lat!, garde.lng!);
        _allGardes[i] = garde.copyWithDistance(dist);
      }
    }

    _allGardes.sort((a, b) => (a.distanceInKm ?? 99999).compareTo(b.distanceInKm ?? 99999));
    _rebuildSearchIndices();
    _lastSortedLat = centerLat;
    _lastSortedLng = centerLng;
    _applyFilters(notify: true, limit: limit);
  }

  void searchInBounds({
    required double minLat,
    required double maxLat,
    required double minLng,
    required double maxLng,
    double? centerLat,
    double? centerLng,
    int limit = 20,
  }) {
    if (_allGardes.isEmpty) return;

    final double cLat = centerLat ?? ((minLat + maxLat) / 2);
    final double cLng = centerLng ?? ((minLng + maxLng) / 2);

    final List<GardeModel> inBounds = [];

    // Add 4% padding around screen bounds so edge markers are not cut off
    final latPad = (maxLat - minLat).abs() * 0.04;
    final lngPad = (maxLng - minLng).abs() * 0.04;
    final effectiveMinLat = (minLat < maxLat ? minLat : maxLat) - latPad;
    final effectiveMaxLat = (minLat < maxLat ? maxLat : minLat) + latPad;
    final effectiveMinLng = (minLng < maxLng ? minLng : maxLng) - lngPad;
    final effectiveMaxLng = (minLng < maxLng ? maxLng : minLng) + lngPad;

    for (int i = 0; i < _allGardes.length; i++) {
      final g = _allGardes[i];
      if (g.lat == null || g.lng == null || g.lat == 0 || g.lng == 0) continue;

      if (g.lat! >= effectiveMinLat &&
          g.lat! <= effectiveMaxLat &&
          g.lng! >= effectiveMinLng &&
          g.lng! <= effectiveMaxLng) {
        if (!_matchesFilters(g, i)) continue;

        final dist = _calculateDistance(cLat, cLng, g.lat!, g.lng!);
        inBounds.add(g.copyWithDistance(dist));
      }
    }

    inBounds.sort((a, b) => (a.distanceInKm ?? 99999).compareTo(b.distanceInKm ?? 99999));

    _filteredGardes = inBounds.take(limit).toList();
    notifyListeners();
    enrichVisibleGardes();
  }

  void setSearchQuery(String query) {
    final clean = query.trim().toLowerCase();
    if (_searchQuery == clean) return;
    _searchQuery = clean;
    _applyFilters(notify: true, limit: 20);
  }

  void setFilterType(String type) {
    if (_filterType == type) return;
    _filterType = type;
    _applyFilters(notify: true, limit: 20);
  }

  void _applyFilters({bool notify = true, int limit = 20}) {
    if (_allGardes.isEmpty) {
      _filteredGardes = [];
      if (notify) notifyListeners();
      return;
    }

    final List<GardeModel> results = [];
    final count = _allGardes.length;

    for (int i = 0; i < count; i++) {
      final g = _allGardes[i];
      if (!_matchesFilters(g, i)) continue;

      results.add(g);
      if (results.length >= limit) break;
    }

    _filteredGardes = results;
    if (notify) notifyListeners();
    enrichVisibleGardes();
  }

  bool get hasUnenrichedGardes => _allGardes.any(
        (g) =>
            g.id != null &&
            g.id! > 0 &&
            !g.detailsLoaded &&
            !_detailsCache.containsKey(g.id!),
      );

  /// Fetches `services`, `tel`, `nom_ar`, `adresse_ar`, and `top_gouvernorat` via `user/getPharmacie`
  /// for visible pharmacies in all languages.
  Future<void> enrichVisibleGardes() async {
    final needArabic = LocaleProvider.isArabicGlobal;
    final toFetch = _filteredGardes
        .where((g) =>
            g.id != null &&
            g.id! > 0 &&
            (!g.detailsLoaded ||
                (needArabic && (g.nomPharmacieAr == null || g.adresseAr == null))) &&
            !_detailsCache.containsKey(g.id!) &&
            !_fetchingDetailsIds.contains(g.id!))
        .take(30)
        .toList();

    if (toFetch.isEmpty) return;

    bool anyUpdated = false;
    for (int i = 0; i < toFetch.length; i += 6) {
      final batch = toFetch.skip(i).take(6);
      final results = await Future.wait(batch.map((g) => enrichGardeWithDetails(g, notify: false)));
      for (int j = 0; j < results.length; j++) {
        if (results[j].detailsLoaded ||
            results[j].nomPharmacieAr != null ||
            results[j].adresseAr != null) {
          anyUpdated = true;
        }
      }
    }

    if (anyUpdated) {
      notifyListeners();
    }
  }

  /// Enriches pharmacies' real `services` from `user/getPharmacie` (scoped to visible bounds if provided,
  /// or proximity order across `_allGardes`) so `Injection` / `Produit vét.` filtering uses real backend data.
  Future<void> enrichServicesForGardes({
    double? minLat,
    double? maxLat,
    double? minLng,
    double? maxLng,
    VoidCallback? onBatchCompleted,
  }) async {
    if (_isEnrichingAllServices || _allGardes.isEmpty) return;
    _isEnrichingAllServices = true;
    try {
      final List<GardeModel> candidates = [];
      final bool hasBounds =
          minLat != null && maxLat != null && minLng != null && maxLng != null;
      final double effectiveMinLat =
          hasBounds ? (minLat < maxLat ? minLat : maxLat) - (maxLat - minLat).abs() * 0.04 : 0;
      final double effectiveMaxLat =
          hasBounds ? (minLat < maxLat ? maxLat : minLat) + (maxLat - minLat).abs() * 0.04 : 0;
      final double effectiveMinLng =
          hasBounds ? (minLng < maxLng ? minLng : maxLng) - (maxLng - minLng).abs() * 0.04 : 0;
      final double effectiveMaxLng =
          hasBounds ? (minLng < maxLng ? maxLng : minLng) + (maxLng - minLng).abs() * 0.04 : 0;

      for (final g in _allGardes) {
        final id = g.id;
        if (id == null || id <= 0) continue;
        if (g.detailsLoaded || _detailsCache.containsKey(id) || _fetchingDetailsIds.contains(id)) {
          continue;
        }
        if (hasBounds) {
          if (g.lat == null || g.lng == null || g.lat == 0 || g.lng == 0) continue;
          if (g.lat! < effectiveMinLat ||
              g.lat! > effectiveMaxLat ||
              g.lng! < effectiveMinLng ||
              g.lng! > effectiveMaxLng) {
            continue;
          }
        }
        candidates.add(g);
      }

      if (candidates.isEmpty) return;

      for (int i = 0; i < candidates.length; i += 10) {
        final batch = candidates.skip(i).take(10);
        await Future.wait(batch.map((g) => enrichGardeWithDetails(g, notify: false)));
        onBatchCompleted?.call();
      }
    } finally {
      _isEnrichingAllServices = false;
    }
  }

  Future<GardeModel> enrichGardeWithDetails(GardeModel ph, {bool notify = true}) async {
    final id = ph.id;
    if (id == null || id <= 0) return ph;

    if (_detailsCache.containsKey(id)) {
      final cached = _detailsCache[id]!;
      return ph.copyWithArabicDetails(
        nomAr: cached.nomAr,
        adresseAr: cached.adresseAr,
        gouvernorat: cached.gouvernorat,
        tel: cached.tel,
        services: cached.services,
        hasInjection: cached.hasInjection,
        hasVeterinaire: cached.hasVeterinaire,
        detailsLoaded: true,
      );
    }

    if (_fetchingDetailsIds.contains(id)) return ph;
    _fetchingDetailsIds.add(id);

    try {
      String? code = ph.rawCode;
      if (code == null || code.isEmpty) {
        final rawVal = '$id-${ph.tva ?? "undefined"}-${ph.nomPharmacieFr ?? ""}';
        code = CryptoHelper.encryptCryptoJS(rawVal);
      }

      Map<String, dynamic>? data;
      if (code != null && code.isNotEmpty) {
        try {
          final res = await _api.post(
            'user/getPharmacie',
            options: Options(headers: {'code': code}),
          );
          if (res.data is Map<String, dynamic>) {
            data = res.data as Map<String, dynamic>;
          }
        } catch (_) {}
      }

      if (data != null) {
        final nomAr = (data['nom_ar'] ?? data['nomAr'])?.toString().trim();
        final adresseAr = (data['adresse_ar'] ?? data['adresseAr'])?.toString().trim();
        String? gouvNom;
        if (data['top_gouvernorat'] is Map) {
          gouvNom = data['top_gouvernorat']['nom']?.toString().trim();
        } else if (data['gouvernorat'] is Map) {
          gouvNom = data['gouvernorat']['nom']?.toString().trim();
        }
        final tel = data['tel']?.toString().trim();
        final parsedSvc = GardeModel.parseServicesFromData(data);

        _detailsCache[id] = (
          nomAr: (nomAr != null && nomAr.isNotEmpty) ? nomAr : null,
          adresseAr: (adresseAr != null && adresseAr.isNotEmpty) ? adresseAr : null,
          gouvernorat: (gouvNom != null && gouvNom.isNotEmpty) ? gouvNom : null,
          tel: (tel != null && tel.isNotEmpty) ? tel : null,
          services: parsedSvc.services,
          hasInjection: parsedSvc.hasInjection,
          hasVeterinaire: parsedSvc.hasVeterinaire,
        );

        final c = _detailsCache[id]!;
        final updated = ph.copyWithArabicDetails(
          nomAr: c.nomAr,
          adresseAr: c.adresseAr,
          gouvernorat: c.gouvernorat,
          tel: c.tel,
          services: c.services,
          hasInjection: c.hasInjection,
          hasVeterinaire: c.hasVeterinaire,
          detailsLoaded: true,
        );

        for (int i = 0; i < _allGardes.length; i++) {
          if (_allGardes[i].id == id) {
            _allGardes[i] = _allGardes[i].copyWithArabicDetails(
              nomAr: c.nomAr,
              adresseAr: c.adresseAr,
              gouvernorat: c.gouvernorat,
              tel: c.tel,
              services: c.services,
              hasInjection: c.hasInjection,
              hasVeterinaire: c.hasVeterinaire,
              detailsLoaded: true,
            );
          }
        }
        for (int i = 0; i < _filteredGardes.length; i++) {
          if (_filteredGardes[i].id == id) {
            _filteredGardes[i] = _filteredGardes[i].copyWithArabicDetails(
              nomAr: c.nomAr,
              adresseAr: c.adresseAr,
              gouvernorat: c.gouvernorat,
              tel: c.tel,
              services: c.services,
              hasInjection: c.hasInjection,
              hasVeterinaire: c.hasVeterinaire,
              detailsLoaded: true,
            );
          }
        }

        if (notify) notifyListeners();
        return updated;
      }
    } catch (_) {
    } finally {
      _fetchingDetailsIds.remove(id);
    }

    return ph;
  }

  Future<List<dynamic>> fetchGardesByCnopt({required String annee, required dynamic numCnopt}) async {
    try {
      final response = await _api.post('garde/fetchGardesByCnopt', data: {
        'annee': annee,
        'num_cnopt': numCnopt,
      });
      if (response.data is List) {
        return response.data as List<dynamic>;
      }
      return [];
    } catch (e) {
      debugPrint('Error fetching gardes by cnopt: $e');
      return [];
    }
  }

  Future<void> logPdfDownloadHistory() async {
    try {
      await _api.post('historique/update', data: {});
    } catch (_) {}
  }
}
