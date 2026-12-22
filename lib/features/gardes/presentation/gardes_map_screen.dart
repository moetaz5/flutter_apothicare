import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/models/garde_model.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/garde_provider.dart';
import '../../../core/providers/locale_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import 'widgets/custom_map_marker.dart';
import 'fiche_pharmacie_screen.dart';

class GardesMapScreen extends StatefulWidget {
  const GardesMapScreen({super.key});

  @override
  State<GardesMapScreen> createState() => _GardesMapScreenState();
}

class _GardesMapScreenState extends State<GardesMapScreen> with WidgetsBindingObserver {
  Timer? _freshnessTimer;
  final Completer<GoogleMapController> _mapController = Completer();
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;

  bool _isInitialLocating = true;
  bool _isSatellite = false;
  bool _isListView = false;
  bool _filterInjection = false;
  bool _filterVeterinaire = false;
  GardeModel? _selectedPharmacy;
  Set<Marker> _markers = {};
  LatLng? _lastGpsSortLocation;
  bool _lastLocaleWasArabic = LocaleProvider.isArabicGlobal;

  LatLng _currentCameraCenter = const LatLng(34.7406, 10.7603);
  LatLng _lastSearchedCenter = const LatLng(34.7406, 10.7603);
  bool _showSearchThisAreaButton = false;
  bool _isAreaSearchActive = false;
  bool _hasLocationPermission = false;
  LatLng? _currentUserGpsLocation;
  StreamSubscription<Position>? _userGpsStreamSub;

  static const LatLng _tunisiaDefaultLocation = LatLng(34.7406, 10.7603); // Sfax / Tunisie
  static const int _maxVisibleMarkers = 20;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialPos = context.read<GardeProvider>().currentPosition;
    if (initialPos != null && (initialPos.latitude != 0 || initialPos.longitude != 0)) {
      final initLatLng = LatLng(initialPos.latitude, initialPos.longitude);
      _currentUserGpsLocation = initLatLng;
      _currentCameraCenter = initLatLng;
      _lastSearchedCenter = initLatLng;
    }
    // Vérifie régulièrement la fraîcheur des gardes tant que la carte est ouverte
    _freshnessTimer = Timer.periodic(const Duration(minutes: 1), (_) => _refreshIfStale());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initLocationAndClosestPharmacies();
    });
  }

  Future<void> _initLocationAndClosestPharmacies() async {
    unawaited(_hidePharmacyInfoWindow(_selectedPharmacy));
    setState(() {
      _isInitialLocating = true;
      _isAreaSearchActive = false;
      _showSearchThisAreaButton = false;
      _selectedPharmacy = null;
      _filterInjection = false;
      _filterVeterinaire = false;
    });
    _searchController.clear();

    final provider = context.read<GardeProvider>();
    provider.setSearchQuery('');

    // Lancer chargement des marqueurs, API gardes et localisation en parallèle
    final markersFuture = CustomMapMarkerHelper.initMarkers();
    final fetchFuture = provider.fetchGardes(fetchLocation: false);

    Position? userPos = provider.currentPosition;
    bool hasPerm = false;

    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      hasPerm = permission == LocationPermission.always || permission == LocationPermission.whileInUse;

      if (hasPerm) {
        // 1. Rapide : utiliser immédiatement la dernière position connue
        final lastKnown = await Geolocator.getLastKnownPosition();
        if (lastKnown != null && (lastKnown.latitude != 0 || lastKnown.longitude != 0)) {
          userPos = lastKnown;
        }

        // 2. N'attendre le fix GPS que s'il n'y a aucune position en cache ;
        //    sinon rafraîchir le GPS précis en arrière-plan sans bloquer l'écran.
        if (userPos == null) {
          try {
            userPos = await Geolocator.getCurrentPosition(
              desiredAccuracy: LocationAccuracy.medium,
              timeLimit: const Duration(milliseconds: 1800),
            );
          } catch (_) {}
        } else {
          unawaited(() async {
            try {
              final fresh = await Geolocator.getCurrentPosition(
                desiredAccuracy: LocationAccuracy.high,
                timeLimit: const Duration(seconds: 4),
              );
              if (!mounted || (fresh.latitude == 0 && fresh.longitude == 0)) return;
              final newPos = LatLng(fresh.latitude, fresh.longitude);
              final prev = _currentUserGpsLocation;
              _currentUserGpsLocation = newPos;
              if (!_isAreaSearchActive &&
                  (prev == null ||
                      _calculateDistanceKm(prev.latitude, prev.longitude, newPos.latitude, newPos.longitude) > 0.08)) {
                _currentCameraCenter = newPos;
                _lastSearchedCenter = newPos;
                _lastGpsSortLocation = newPos;
                provider.resetToProximity(limit: 20, position: fresh);
                _buildMarkers(provider.gardes, isProximityOnly: true);
                _animateToLocation(newPos.latitude, newPos.longitude, zoom: 13.5);
              }
            } catch (_) {}
          }());
        }
      }
    } catch (_) {}

    if (!mounted) return;

    setState(() {
      _hasLocationPermission = hasPerm;
    });

    // Live GPS tracking stream avec distanceFilter 15 m pour éviter les rebuilds sur bruit GPS
    if (hasPerm) {
      _userGpsStreamSub?.cancel();
      _userGpsStreamSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 15,
        ),
      ).listen((pos) {
        if (!mounted) return;
        final newPos = LatLng(pos.latitude, pos.longitude);
        final wasNull = _currentUserGpsLocation == null;
        _currentUserGpsLocation = newPos;

        if (wasNull) {
          _currentCameraCenter = newPos;
          _lastSearchedCenter = newPos;
          _lastGpsSortLocation = newPos;
          provider.resetToProximity(position: pos);
          _buildMarkers(provider.gardes, isProximityOnly: true);
          _animateToLocation(newPos.latitude, newPos.longitude, zoom: 13.5);
          setState(() {});
        } else if (!_isAreaSearchActive &&
            (_lastGpsSortLocation == null ||
                _calculateDistanceKm(
                      _lastGpsSortLocation!.latitude,
                      _lastGpsSortLocation!.longitude,
                      newPos.latitude,
                      newPos.longitude,
                    ) >=
                    0.1)) {
          _lastGpsSortLocation = newPos;
          provider.resetToProximity(position: pos);
          _buildMarkers(provider.gardes, isProximityOnly: true);
        } else {
          _updateUserDotMarkerOnly(newPos);
        }
      });
    }

    // Attendre uniquement que les marqueurs et la liste API soient prêts
    await Future.wait([markersFuture, fetchFuture]);
    if (!mounted) return;

    LatLng targetCenter = _tunisiaDefaultLocation;
    if (userPos != null) {
      targetCenter = LatLng(userPos.latitude, userPos.longitude);
      _currentUserGpsLocation = targetCenter;
    } else if (provider.currentPosition != null) {
      targetCenter = LatLng(provider.currentPosition!.latitude, provider.currentPosition!.longitude);
      _currentUserGpsLocation = targetCenter;
    }

    _currentCameraCenter = targetCenter;
    _lastSearchedCenter = targetCenter;
    _lastGpsSortLocation = targetCenter;

    // Reset and compute closest pharmacies to the user
    provider.resetToProximity(position: userPos);

    if (!mounted) return;

    _buildMarkers(provider.gardes, isProximityOnly: true);

    setState(() {
      _isInitialLocating = false;
      if (provider.isOfflineData && provider.allGardes.isNotEmpty) {
        _isListView = true;
      }
    });

    // Saut instantané de la caméra sans bloquer l'affichage
    unawaited(() async {
      try {
        final controller = await _mapController.future;
        await controller.moveCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: targetCenter,
              zoom: 13.5,
            ),
          ),
        );
      } catch (_) {}
    }());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Retour au premier plan après un long moment en arrière-plan
    if (state == AppLifecycleState.resumed) _refreshIfStale();
  }

  Future<void> _refreshIfStale() async {
    if (!mounted) return;
    final provider = context.read<GardeProvider>();
    if (!provider.isStale || provider.isLoading) return;
    final wasSearch = _isAreaSearchActive;
    await provider.fetchGardes();
    if (!mounted) return;
    if (wasSearch) {
      setState(() {
        _isAreaSearchActive = false;
        _showSearchThisAreaButton = false;
      });
    }
    // Position courante deja memorisee par le provider
    provider.resetToProximity();
    _buildMarkers(provider.gardes, isProximityOnly: true);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _freshnessTimer?.cancel();
    _debounceTimer?.cancel();
    _searchController.dispose();
    _userGpsStreamSub?.cancel();
    super.dispose();
  }

  void _syncMarkersAndLocation(GardeProvider provider) {
    _buildMarkers(provider.gardes, isProximityOnly: !_isAreaSearchActive);
  }

  void _triggerServiceEnrichmentIfNeeded(GardeProvider provider) {
    if (!(_filterInjection || _filterVeterinaire) || !provider.hasUnenrichedGardes) {
      return;
    }
    unawaited(
      provider.enrichServicesForGardes(
        onBatchCompleted: () {
          if (!mounted) return;
          _buildMarkers(
            (_filterInjection || _filterVeterinaire) ? provider.allGardes : provider.gardes,
          );
        },
      ),
    );
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      final provider = context.read<GardeProvider>();
      provider.setSearchQuery(val);
      _buildMarkers(provider.gardes);
    });
  }

  void _onSearchSubmitted(String val) {
    FocusScope.of(context).unfocus();
    _debounceTimer?.cancel();
    if (!mounted) return;
    final provider = context.read<GardeProvider>();
    provider.setSearchQuery(val);
    _buildMarkers(provider.gardes);

    // Only move camera when user explicitly presses Search on keyboard
    if (val.trim().isNotEmpty && provider.gardes.isNotEmpty) {
      final first = provider.gardes.first;
      if (first.lat != null && first.lng != null && first.lat != 0) {
        _animateToLocation(first.lat!, first.lng!, zoom: 15.5);
      }
    }
  }

  void _onCameraMove(CameraPosition position) {
    _currentCameraCenter = position.target;

    final double dist = _calculateDistanceKm(
      _lastSearchedCenter.latitude,
      _lastSearchedCenter.longitude,
      position.target.latitude,
      position.target.longitude,
    );

    if (dist > 0.25 && !_showSearchThisAreaButton) {
      setState(() {
        _showSearchThisAreaButton = true;
      });
    }
  }

  void _onCameraIdle() {
    final double dist = _calculateDistanceKm(
      _lastSearchedCenter.latitude,
      _lastSearchedCenter.longitude,
      _currentCameraCenter.latitude,
      _currentCameraCenter.longitude,
    );

    if (dist > 0.25 && !_showSearchThisAreaButton) {
      setState(() {
        _showSearchThisAreaButton = true;
      });
    }
  }

  Future<void> _searchInThisArea() async {
    FocusScope.of(context).unfocus();
    final provider = context.read<GardeProvider>();
    _isAreaSearchActive = true;
    try {
      final controller = await _mapController.future;
      final LatLngBounds visibleRegion = await controller.getVisibleRegion();

      _lastSearchedCenter = _currentCameraCenter;
      provider.searchInBounds(
        minLat: visibleRegion.southwest.latitude,
        maxLat: visibleRegion.northeast.latitude,
        minLng: visibleRegion.southwest.longitude,
        maxLng: visibleRegion.northeast.longitude,
        centerLat: _currentCameraCenter.latitude,
        centerLng: _currentCameraCenter.longitude,
        limit: 20,
      );

      _buildMarkers(provider.gardes, isProximityOnly: false);

      if (mounted) {
        unawaited(_hidePharmacyInfoWindow(_selectedPharmacy));
        setState(() {
          _showSearchThisAreaButton = false;
          _selectedPharmacy = null;
        });
      }
    } catch (_) {
      _lastSearchedCenter = _currentCameraCenter;
      provider.searchInArea(_currentCameraCenter.latitude, _currentCameraCenter.longitude, limit: 20);
      _buildMarkers(provider.gardes, isProximityOnly: false);

      if (mounted) {
        unawaited(_hidePharmacyInfoWindow(_selectedPharmacy));
        setState(() {
          _showSearchThisAreaButton = false;
          _selectedPharmacy = null;
        });
      }
    }
  }

  double _calculateDistanceKm(double lat1, double lon1, double lat2, double lon2) {
    const double p = 0.017453292519943295;
    final double a = 0.5 -
        math.cos((lat2 - lat1) * p) / 2 +
        math.cos(lat1 * p) * math.cos(lat2 * p) * (1 - math.cos((lon2 - lon1) * p)) / 2;
    return 12742 * math.asin(math.sqrt(a > 0 ? a : 0));
  }

  void _updateUserDotMarkerOnly(LatLng newPos) {
    if (CustomMapMarkerHelper.userLocationMarker == null) return;
    final updated = Set<Marker>.of(_markers)
      ..removeWhere((m) => m.markerId.value == 'live_user_blue_dot')
      ..add(
        Marker(
          markerId: const MarkerId('live_user_blue_dot'),
          position: newPos,
          icon: CustomMapMarkerHelper.userLocationMarker!,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 9999,
          flat: true,
          infoWindow: const InfoWindow(title: 'Votre position'),
        ),
      );
    setState(() {
      _markers = updated;
    });
  }

  MarkerId _markerIdFor(GardeModel ph) =>
      MarkerId(ph.id?.toString() ?? '${ph.lat}_${ph.lng}');

  Future<void> _hidePharmacyInfoWindow(GardeModel? ph) async {
    if (ph == null || !_mapController.isCompleted) return;
    try {
      final controller = await _mapController.future;
      await controller.hideMarkerInfoWindow(_markerIdFor(ph));
    } catch (_) {}
  }

  void _buildMarkers(List<GardeModel> pharmacies, {bool? isProximityOnly}) {
    final Set<Marker> newMarkers = {};

    // ─── GUARANTEED USER BLUE LOCATION DOT ───
    if (_currentUserGpsLocation != null && CustomMapMarkerHelper.userLocationMarker != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('live_user_blue_dot'),
          position: _currentUserGpsLocation!,
          icon: CustomMapMarkerHelper.userLocationMarker!,
          anchor: const Offset(0.5, 0.5),
          zIndexInt: 9999,
          flat: true,
          infoWindow: const InfoWindow(title: 'Votre position'),
        ),
      );
    }

    // ─── SERVICE FILTERING (Injection / Vétérinaire) ───
    final provider = context.read<GardeProvider>();
    final bool hasServiceFilter = _filterInjection || _filterVeterinaire;

    final List<GardeModel> sourceList = hasServiceFilter ? provider.allGardes : pharmacies;

    final List<GardeModel> activeFiltered = sourceList.where((ph) {
      if (_filterInjection && !ph.hasInjection) return false;
      if (_filterVeterinaire && !ph.hasVeterinaire) return false;
      return true;
    }).toList();

    // Sort by proximity to user GPS location or camera center so the 20 closest matching are displayed
    final refLat = _currentUserGpsLocation?.latitude ?? _currentCameraCenter.latitude;
    final refLng = _currentUserGpsLocation?.longitude ?? _currentCameraCenter.longitude;
    activeFiltered.sort((a, b) {
      final distA = (a.lat != null && a.lng != null && a.lat != 0)
          ? _calculateDistanceKm(refLat, refLng, a.lat!, a.lng!)
          : 99999.0;
      final distB = (b.lat != null && b.lng != null && b.lat != 0)
          ? _calculateDistanceKm(refLat, refLng, b.lat!, b.lng!)
          : 99999.0;
      return distA.compareTo(distB);
    });

    if (_selectedPharmacy != null) {
      final stillVisible = activeFiltered.any((p) => p.id == _selectedPharmacy!.id);
      if (!stillVisible) {
        unawaited(_hidePharmacyInfoWindow(_selectedPharmacy));
        _selectedPharmacy = null;
      } else if (_selectedPharmacy!.lat != null && _selectedPharmacy!.lng != null) {
        final selectedIndex = activeFiltered.indexWhere((p) => p.id == _selectedPharmacy!.id);
        if (selectedIndex >= _maxVisibleMarkers) {
          activeFiltered.removeAt(selectedIndex);
          activeFiltered.insert(0, _selectedPharmacy!);
        }
      }
    }

    // ─── STRICT MAXIMUM 20 PHARMACIES IN ALL CASES ───
    final int limit = activeFiltered.length > _maxVisibleMarkers ? _maxVisibleMarkers : activeFiltered.length;

    for (int i = 0; i < limit; i++) {
      final ph = activeFiltered[i];
      if (ph.lat != null && ph.lng != null && ph.lat != 0 && ph.lng != 0) {
        final isNight = ph.typeGarde?.toLowerCase().contains('nuit') ?? false;
        final isSelected = _selectedPharmacy?.id == ph.id;

        BitmapDescriptor icon = isNight
            ? (CustomMapMarkerHelper.nightMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet))
            : (CustomMapMarkerHelper.dayMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen));

        if (isSelected && CustomMapMarkerHelper.selectedMarker != null) {
          icon = CustomMapMarkerHelper.selectedMarker!;
        }

        newMarkers.add(
          Marker(
            markerId: _markerIdFor(ph),
            position: LatLng(ph.lat!, ph.lng!),
            icon: icon,
            infoWindow: InfoWindow(
              title: ph.nomPharmacie ?? AppTranslations.tr('Pharmacie'),
              snippet: '${AppTranslations.tr(ph.typeGarde ?? "Garde")} • ${ph.adresse ?? ""}',
            ),
            onTap: () async {
              FocusScope.of(context).unfocus();
              setState(() {
                _selectedPharmacy = ph;
              });
              final prov = context.read<GardeProvider>();
              _buildMarkers(prov.gardes);
              _animateToLocation(ph.lat!, ph.lng!, zoom: 15.5);
              if (!ph.detailsLoaded ||
                  (LocaleProvider.isArabicGlobal &&
                      (ph.nomPharmacieAr == null || ph.adresseAr == null)) ||
                  (ph.tel == null || ph.tel!.isEmpty)) {
                final enriched = await prov.enrichGardeWithDetails(ph);
                if (mounted && _selectedPharmacy?.id == ph.id) {
                  setState(() {
                    _selectedPharmacy = enriched;
                  });
                  _buildMarkers(prov.gardes);
                }
              }
            },
          ),
        );
      }
    }
    setState(() {
      _markers = newMarkers;
    });
  }

  int _getFilteredCount(GardeProvider provider) {
    final bool hasServiceFilter = _filterInjection || _filterVeterinaire;
    final list = hasServiceFilter ? provider.allGardes : provider.gardes;
    int count;
    if (!hasServiceFilter) {
      count = list.length;
    } else {
      count = list.where((ph) {
        if (_filterInjection && !ph.hasInjection) return false;
        if (_filterVeterinaire && !ph.hasVeterinaire) return false;
        return true;
      }).length;
    }
    return count > _maxVisibleMarkers ? _maxVisibleMarkers : count;
  }

  Future<void> _animateToLocation(double lat, double lng, {double zoom = 15.2, double tilt = 0.0, double bearing = 0.0}) async {
    try {
      final controller = await _mapController.future;
      controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(lat, lng),
            zoom: zoom,
            tilt: tilt,
            bearing: bearing,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _flyToUserLocation() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      Position? pos;
      if (permission == LocationPermission.always || permission == LocationPermission.whileInUse) {
        try {
          pos = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.high,
            timeLimit: const Duration(seconds: 3),
          );
        } catch (_) {
          pos = await Geolocator.getLastKnownPosition();
        }
      } else {
        pos = await Geolocator.getLastKnownPosition();
      }

      LatLng targetPos;
      if (pos != null) {
        targetPos = LatLng(pos.latitude, pos.longitude);
        _currentUserGpsLocation = targetPos;
      } else {
        if (!mounted) return;
        final provider = context.read<GardeProvider>();
        final curr = provider.currentPosition;
        if (curr != null) {
          targetPos = LatLng(curr.latitude, curr.longitude);
          _currentUserGpsLocation = targetPos;
        } else {
          targetPos = _tunisiaDefaultLocation;
        }
      }

      _currentCameraCenter = targetPos;
      if (mounted) {
        unawaited(_hidePharmacyInfoWindow(_selectedPharmacy));
        setState(() {
          _isAreaSearchActive = false;
          _showSearchThisAreaButton = false;
          _selectedPharmacy = null;
        });
        final provider = context.read<GardeProvider>();
        provider.resetToProximity(limit: 20, position: pos);
        _buildMarkers(provider.gardes, isProximityOnly: true);
      }
      final controller = await _mapController.future;
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: targetPos,
            zoom: 14.0,
            tilt: 0,
            bearing: 0,
          ),
        ),
      );
    } catch (_) {}
  }

  

  void _callPharmacy(String? phone) async {
    if (phone == null || phone.trim().isEmpty) return;
    final Uri uri = Uri.parse('tel:${phone.trim()}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _openGoogleMapsRoute(GardeModel ph) async {
    final lat = ph.lat;
    final lng = ph.lng;
    if (lat == null || lng == null || lat == 0 || lng == 0) {
      if (mounted) {
        AppToast.showError('Coordonnées GPS de cette pharmacie non disponibles.', context);
      }
      return;
    }

    final Uri uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&dir_action=navigate');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(uri);
      }
    } catch (_) {
      try {
        await launchUrl(uri);
      } catch (_) {
        if (mounted) {
          AppToast.showError('Impossible d\'ouvrir Google Maps.', context);
        }
      }
    }
  }

  void _onBottomNavTapped(int index) {
    final user = context.read<AuthProvider>().currentUser;


    if (index == 0) {
      Navigator.pushReplacementNamed(context, user?.homeRoute ?? AppRoutes.homePatient);
    } else if (index == 1) {
      Navigator.pushReplacementNamed(context, AppRoutes.actualites);
    } else if (index == 2) {
      Navigator.pushReplacementNamed(context, user?.profileRoute ?? AppRoutes.profile);
    } else if (index == 3) {
      _showLogoutDialog();
    }
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Déconnexion', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.forestGreen)),
        content: const Text('Êtes-vous sûr de vouloir vous déconnecter ?'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await context.read<AuthProvider>().logout();
              if (mounted) {
                Navigator.pushNamedAndRemoveUntil(context, AppRoutes.signIn, (route) => false);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Déconnexion', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<GardeProvider>();
    final isAr = context.watch<LocaleProvider>().isArabic;
    if (isAr && !_lastLocaleWasArabic) {
      _lastLocaleWasArabic = true;
      Future.microtask(() => provider.enrichVisibleGardes());
    } else if (!isAr && _lastLocaleWasArabic) {
      _lastLocaleWasArabic = false;
    }
    if (_selectedPharmacy?.id != null) {
      for (final g in provider.gardes) {
        if (g.id == _selectedPharmacy!.id) {
          _selectedPharmacy = g;
          break;
        }
      }
    }
    final topPadding = MediaQuery.of(context).padding.top;
    final isAuth = context.watch<AuthProvider>().isAuthenticated;
    final bottomInset = isAuth ? 0.0 : MediaQuery.of(context).padding.bottom;

    final initialTarget = _currentUserGpsLocation ??
        (provider.currentPosition != null
            ? LatLng(provider.currentPosition!.latitude, provider.currentPosition!.longitude)
            : _tunisiaDefaultLocation);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.scaffoldBackground,
        body: Stack(
          children: [
            // ─── HARDWARE-ACCELERATED MAP VIEW ───
            if (!_isListView)
              Positioned.fill(
                child: GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: initialTarget,
                    zoom: 13.5,
                  ),
                  mapType: _isSatellite ? MapType.hybrid : MapType.normal,
                  myLocationEnabled: _hasLocationPermission,
                  myLocationButtonEnabled: false,
                  zoomControlsEnabled: false,
                  mapToolbarEnabled: false,
                  compassEnabled: true,
                  rotateGesturesEnabled: true,
                  tiltGesturesEnabled: true,
                  markers: _markers,
                  onCameraMoveStarted: () {
                    FocusScope.of(context).unfocus();
                  },
                  onCameraMove: _onCameraMove,
                  onCameraIdle: _onCameraIdle,
                  onTap: (pos) async {
                    FocusScope.of(context).unfocus();
                    if (_selectedPharmacy != null) {
                      final prevSelected = _selectedPharmacy;
                      await _hidePharmacyInfoWindow(prevSelected);
                      if (!mounted) return;
                      setState(() {
                        _selectedPharmacy = null;
                      });
                      _buildMarkers(provider.gardes);
                    }
                  },
                  onMapCreated: (controller) {
                    if (!_mapController.isCompleted) {
                      _mapController.complete(controller);
                    }
                    if (_currentUserGpsLocation != null) {
                      controller.moveCamera(
                        CameraUpdate.newCameraPosition(
                          CameraPosition(
                            target: _currentUserGpsLocation!,
                            zoom: 13.5,
                          ),
                        ),
                      );
                    }
                    _syncMarkersAndLocation(provider);
                  },
                ),
              )
          else
            // ─── LIST VIEW ALTERNATIVE ───
            Positioned.fill(
              top: topPadding + 115,
              child: provider.isLoading
                  ? const Center(child: AppLoadingIndicator.page(message: 'Recherche des pharmacies de garde...'))
                  : provider.gardes.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(LucideIcons.mapPinOff, size: 48, color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              const Text(
                                'Aucune pharmacie trouvée dans cette zone.',
                                style: TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        )
                      : Builder(
                          builder: (context) {
                            final hasServiceFilter = _filterInjection || _filterVeterinaire;
                            final sourceList = hasServiceFilter ? provider.allGardes : provider.gardes;
                            final listFiltered = sourceList.where((ph) {
                              if (_filterInjection && !ph.hasInjection) return false;
                              if (_filterVeterinaire && !ph.hasVeterinaire) return false;
                              return true;
                            }).take(_maxVisibleMarkers).toList();

                            return ListView.separated(
                              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + bottomInset),
                              itemCount: listFiltered.length,
                              separatorBuilder: (ctx, i) => const SizedBox(height: 12),
                              itemBuilder: (ctx, i) {
                                final ph = listFiltered[i];
                                return _buildListPharmacyCard(ph);
                              },
                            );
                          },
                        ),
            ),

          // ─── TOP BAR: NORMAL HEADER ───
          Positioned(
            top: topPadding + 6,
            left: 10,
            right: 10,
            child: RepaintBoundary(
              child: _buildNormalHeader(provider),
            ),
          ),

          // ─── USER LOCATION BUTTON (Bottom Left) ───
          if (!_isListView)
            Positioned(
              bottom: _selectedPharmacy != null ? (295 + bottomInset) : (16 + bottomInset),
              left: 14,
              child: FloatingActionButton.small(
                heroTag: 'fab_user_location',
                onPressed: _flyToUserLocation,
                backgroundColor: Colors.white,
                foregroundColor: AppColors.forestGreen,
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: const Icon(LucideIcons.crosshair, size: 20),
              ),
            ),

          // ─── SELECTED PHARMACY BOTTOM PREVIEW CARD ───
          if (!_isListView && _selectedPharmacy != null)
            Positioned(
              bottom: 14 + bottomInset,
              left: 14,
              right: 14,
              child: RepaintBoundary(
                child: _buildSelectedPharmacyCard(
                  provider.allGardes.firstWhere(
                    (g) => g.id == _selectedPharmacy!.id,
                    orElse: () => provider.gardes.firstWhere(
                      (g) => g.id == _selectedPharmacy!.id,
                      orElse: () => _selectedPharmacy!,
                    ),
                  ),
                ),
              ),
            ),

          // ─── INITIAL LOADING OVERLAY (Finding user location & 20 closest pharmacies) ───
          if (_isInitialLocating)
            Positioned.fill(
              child: Container(
                color: Colors.white.withValues(alpha: 0.90),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 18,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 36,
                          height: 36,
                          child: CircularProgressIndicator(
                            strokeWidth: 3.5,
                            color: AppColors.primaryGreen,
                          ),
                        ),
                        SizedBox(height: 14),
                        Text(
                          'Localisation en cours…',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.forestGreen,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Recherche des 20 pharmacies les plus proches',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      // ─── BOTTOM NAVIGATION BAR (Only when logged in) ───
      bottomNavigationBar: context.watch<AuthProvider>().isAuthenticated
          ? AppBottomNavBar(
              currentIndex: 0,
              notifCount: context.watch<AuthProvider>().unreadNotifications,
              onTap: _onBottomNavTapped,
            )
          : null,
    ),
  );
  }

  Widget _buildNormalHeader(GardeProvider provider) {
    final auth = context.watch<AuthProvider>();
    final isAuth = auth.isAuthenticated;

    return Column(
      children: [
        Row(
          children: [
            // Accueil / Login button
            InkWell(
              onTap: () {
                if (Navigator.canPop(context)) {
                  Navigator.pop(context);
                } else {
                  final user = context.read<AuthProvider>().currentUser;


                  if (!isAuth) {
                    Navigator.pushReplacementNamed(context, AppRoutes.signIn);
                  } else {
                    Navigator.pushReplacementNamed(context, user?.homeRoute ?? AppRoutes.homePatient);
                  }
                }
              },
              borderRadius: BorderRadius.circular(30),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.arrowLeft, size: 15, color: AppColors.forestGreen),
                    const SizedBox(width: 4),
                    Text(
                      isAuth ? 'Accueil' : 'Login',
                      style: const TextStyle(
                        color: AppColors.forestGreen,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),

            // Center count pill
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.primaryGreen,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        (_filterInjection || _filterVeterinaire)
                            ? (_isAreaSearchActive
                                ? '${_getFilteredCount(provider)} dans cette zone'
                                : '${_getFilteredCount(provider)} avec ce service')
                            : (_isAreaSearchActive
                                ? '${_getFilteredCount(provider)} dans cette zone'
                                : '${_getFilteredCount(provider)} à proximité'),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.forestGreen,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),

            // Right Toggle Buttons (Refresh, Satellite & Mode)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () async {
                    setState(() {
                      _isAreaSearchActive = false;
                      _showSearchThisAreaButton = false;
                    });
                    await provider.fetchGardes(forceRefresh: true);
                    if (!mounted) return;
                    _buildMarkers(provider.gardes, isProximityOnly: true);
                    if (provider.isOfflineData) {
                      setState(() => _isListView = true);
                      AppToast.showInfo('Mode hors-ligne : données en cache affichées', context);
                    } else {
                      AppToast.showSuccess('Pharmacies de garde actualisées', context);
                    }
                  },
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Icon(
                      LucideIcons.refreshCw,
                      size: 15,
                      color: AppColors.forestGreen,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () => setState(() => _isSatellite = !_isSatellite),
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    decoration: BoxDecoration(
                      color: _isSatellite ? AppColors.forestGreen : Colors.white,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(
                      LucideIcons.globe,
                      size: 15,
                      color: _isSatellite ? Colors.white : AppColors.forestGreen,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (provider.isOfflineData) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFF59E0B), width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.wifiOff, size: 14, color: Color(0xFFB45309)),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    provider.cachedAt != null
                        ? 'Mode hors-ligne • Données du ${provider.cachedAt!.day.toString().padLeft(2, '0')}/${provider.cachedAt!.month.toString().padLeft(2, '0')} à ${provider.cachedAt!.hour.toString().padLeft(2, '0')}:${provider.cachedAt!.minute.toString().padLeft(2, '0')}'
                        : 'Mode hors-ligne • Données en cache',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),

        // Search Bar with Service Filters on the right
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.search, size: 16, color: AppColors.primaryGreen),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  onSubmitted: _onSearchSubmitted,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Rechercher pharmacie…',
                    hintStyle: TextStyle(fontSize: 12.0, color: AppColors.textMuted),
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, value, _) {
                  if (value.text.isEmpty) return const SizedBox.shrink();
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 2),
                      InkWell(
                        onTap: () {
                          _searchController.clear();
                          _onSearchChanged('');
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(LucideIcons.x, size: 14, color: AppColors.textMuted),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                  );
                },
              ),
              _buildRightFilterPill(
                icon: LucideIcons.syringe,
                label: 'Injection',
                isActive: _filterInjection,
                onTap: () {
                  setState(() {
                    _filterInjection = !_filterInjection;
                    if (_filterInjection) {
                      _filterVeterinaire = false;
                    }
                  });
                  final prov = context.read<GardeProvider>();
                  _buildMarkers(_filterInjection ? prov.allGardes : prov.gardes);
                  _triggerServiceEnrichmentIfNeeded(prov);
                },
              ),
              const SizedBox(width: 4),
              _buildRightFilterPill(
                icon: LucideIcons.pawPrint,
                label: 'Produit vét.',
                isActive: _filterVeterinaire,
                onTap: () {
                  setState(() {
                    _filterVeterinaire = !_filterVeterinaire;
                    if (_filterVeterinaire) {
                      _filterInjection = false;
                    }
                  });
                  final prov = context.read<GardeProvider>();
                  _buildMarkers(_filterVeterinaire ? prov.allGardes : prov.gardes);
                  _triggerServiceEnrichmentIfNeeded(prov);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightFilterPill({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: () {
        FocusScope.of(context).unfocus();
        onTap();
      },
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primaryGreen : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isActive ? AppColors.primaryGreen : const Color(0xFFE2E8F0),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isActive ? Colors.white : AppColors.forestGreen,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                color: isActive ? Colors.white : const Color(0xFF334155),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedPharmacyCard(GardeModel ph) {
    final isNight = ph.typeGarde?.toLowerCase().contains('nuit') ?? false;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon Badge
              Container(
                width: 44,
                height: 44,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: isNight ? const Color(0xFFF3E8FF) : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isNight ? LucideIcons.moon : LucideIcons.sun,
                  color: isNight ? const Color(0xFF7C3AED) : AppColors.primaryGreen,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ph.nomPharmacie ?? 'Pharmacie',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.forestGreen,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ph.adresse?.isNotEmpty == true ? ph.adresse! : 'Adresse non spécifiée',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Close card button
              InkWell(
                onTap: () async {
                  await _hidePharmacyInfoWindow(ph);
                  if (!mounted) return;
                  setState(() => _selectedPharmacy = null);
                  _buildMarkers(context.read<GardeProvider>().gardes);
                },
                child: const Icon(LucideIcons.x, size: 18, color: Colors.grey),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Distance & Tel Row
          Row(
            children: [
              if (ph.distanceInKm != null) ...[
                const Icon(LucideIcons.navigation, size: 14, color: AppColors.primaryGreen),
                const SizedBox(width: 4),
                Text(
                  '${ph.distanceInKm!.toStringAsFixed(1)} km',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.forestGreen),
                ),
                const SizedBox(width: 14),
              ],
              if (ph.tel != null && ph.tel!.isNotEmpty) ...[
                const Icon(LucideIcons.phone, size: 14, color: AppColors.primaryGreen),
                const SizedBox(width: 4),
                Text(
                  ph.tel!,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF374151)),
                ),
              ],
            ],
          ),
          if (ph.hasInjection || ph.hasVeterinaire) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (ph.hasInjection)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.syringe, size: 12, color: AppColors.primaryGreen),
                        SizedBox(width: 4),
                        Text(
                          "Salle d'injection",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.forestGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (ph.hasVeterinaire)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.pawPrint, size: 12, color: AppColors.primaryGreen),
                        SizedBox(width: 4),
                        Text(
                          "Produits vétérinaires",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppColors.forestGreen,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),

          // Bouton Consulter la fiche (Identique React)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _navigateToFiche(ph),
              icon: const Icon(LucideIcons.fileText, size: 16),
              label: const Text(
                'Consulter la fiche',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Action Buttons: Appeler & Itinéraire
          Row(
            children: [
              if (ph.tel != null && ph.tel!.isNotEmpty)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _callPharmacy(ph.tel),
                    icon: const Icon(LucideIcons.phoneCall, size: 14),
                    label: const Text('Appeler', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.forestGreen,
                      side: const BorderSide(color: AppColors.forestGreen, width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              if (ph.tel != null && ph.tel!.isNotEmpty) const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  onPressed: () => _openGoogleMapsRoute(ph),
                  icon: const Icon(LucideIcons.navigation, size: 14),
                  label: const Text('Itinéraire', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryGreen,
                    side: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _navigateToFiche(GardeModel ph) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FichePharmacieScreen(garde: ph),
      ),
    );
  }

  Widget _buildListPharmacyCard(GardeModel ph) {
    final isNight = ph.typeGarde?.toLowerCase().contains('nuit') ?? false;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isNight ? const Color(0xFFF3E8FF) : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isNight ? LucideIcons.moon : LucideIcons.sun,
                      size: 13,
                      color: isNight ? const Color(0xFF7C3AED) : AppColors.primaryGreen,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isNight ? 'Garde Nuit' : 'Garde Jour',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isNight ? const Color(0xFF7C3AED) : const Color(0xFF15803D),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (ph.distanceInKm != null)
                Text(
                  '${ph.distanceInKm!.toStringAsFixed(1)} km',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primaryGreen),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            ph.nomPharmacie ?? 'Pharmacie',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.forestGreen,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            ph.adresse?.isNotEmpty == true ? ph.adresse! : 'Adresse non spécifiée',
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _navigateToFiche(ph),
                  icon: const Icon(LucideIcons.fileText, size: 14),
                  label: const Text('Fiche', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (ph.tel != null && ph.tel!.isNotEmpty) ...[
                OutlinedButton(
                  onPressed: () => _callPharmacy(ph.tel),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.forestGreen,
                    side: const BorderSide(color: AppColors.forestGreen),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Icon(LucideIcons.phone, size: 14),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _openGoogleMapsRoute(ph),
                  icon: const Icon(LucideIcons.navigation, size: 14),
                  label: const Text('Itinéraire', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.forestGreen,
                    side: const BorderSide(color: AppColors.forestGreen),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
