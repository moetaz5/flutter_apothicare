import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/models/garde_model.dart';
import '../../../core/models/user_model.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers/locale_provider.dart';
import '../../../core/utils/crypto_helper.dart';
import '../../../shared/widgets/language_switcher_button.dart';

class ServiceImageItem {
  final String type;
  final String filename;

  ServiceImageItem({required this.type, required this.filename});
}

class FichePharmacieScreen extends StatefulWidget {
  final GardeModel? garde;
  final int? pharmacyId;

  const FichePharmacieScreen({
    super.key,
    this.garde,
    this.pharmacyId,
  });

  @override
  State<FichePharmacieScreen> createState() => _FichePharmacieScreenState();
}

class _FichePharmacieScreenState extends State<FichePharmacieScreen> {
  final ApiClient _api = ApiClient();
  UserModel? _user;
  List<String> _facadeImages = [];
  List<ServiceImageItem> _services = [];
  bool _mapReady = false;

  GardeModel? _resolvedGarde;

  // Pré-compilation unique des expressions régulières pour éviter tout lag dans build()
  static const Map<String, String> _delegationMap = {
    'HCHACHNA': 'BIZERTE',
    'BLAKATE': 'BIZERTE',
    'SAJNENE': 'BIZERTE',
    'SEJNANE': 'BIZERTE',
    'MATEUR': 'BIZERTE',
    'RAS JEBEL': 'BIZERTE',
    'MENZEL BOURGUIBA': 'BIZERTE',
    'GHAR EL MELH': 'BIZERTE',
    'TINJA': 'BIZERTE',
    'UTIQUE': 'BIZERTE',
    'ZARZOUNA': 'BIZERTE',
    'GHEZALA': 'BIZERTE',
    'JOUMINE': 'BIZERTE',
    'EL ALIA': 'BIZERTE',
    'ENNASR': 'ARIANA',
    'MENZAH': 'ARIANA',
    'RAOUED': 'ARIANA',
    'SOUKRA': 'ARIANA',
    'KALAAT EL ANDALOUS': 'ARIANA',
    'ETTADHAMEN': 'ARIANA',
    'MNIHLA': 'ARIANA',
    'MARSA': 'TUNIS',
    'CARTHAGE': 'TUNIS',
    'SIDI BOU SAID': 'TUNIS',
    'KRAM': 'TUNIS',
    'GOULETTE': 'TUNIS',
    'BARDO': 'TUNIS',
    'MUTUELLEVILLE': 'TUNIS',
    'BAB SOUIKA': 'TUNIS',
    'BAB BHAR': 'TUNIS',
    'LAFAYETTE': 'TUNIS',
    'MEGRINE': 'BEN AROUS',
    'RADES': 'BEN AROUS',
    'EZZAHRA': 'BEN AROUS',
    'HAMMAM LIF': 'BEN AROUS',
    'HAMMAM CHATT': 'BEN AROUS',
    'BOU MHEL': 'BEN AROUS',
    'MOHAMADIA': 'BEN AROUS',
    'FOUCHANA': 'BEN AROUS',
    'MORNAG': 'BEN AROUS',
    'DEN DEN': 'MANOUBA',
    'DOUAR HICHER': 'MANOUBA',
    'OUED ELLIL': 'MANOUBA',
    'TEBOURBA': 'MANOUBA',
    'BATTAN': 'MANOUBA',
    'JEDAIDA': 'MANOUBA',
    'HAMMAMET': 'NABEUL',
    'KELIBIA': 'NABEUL',
    'KORBA': 'NABEUL',
    'MENZEL TEMIME': 'NABEUL',
    'GROMBALIA': 'NABEUL',
    'SOLIMAN': 'NABEUL',
    'HAOUARIA': 'NABEUL',
    'BENI KHIAR': 'NABEUL',
    'DAR CHAABANE': 'NABEUL',
    'KILANI': 'SOUSSE',
    'KALAA KEBIRA': 'SOUSSE',
    'KALAA SEGHIRA': 'SOUSSE',
    'MSAKEN': 'SOUSSE',
    'ENFIDHA': 'SOUSSE',
    'HERGLA': 'SOUSSE',
    'HAMMAM SOUSSE': 'SOUSSE',
    'SAHLEL': 'SOUSSE',
    'AKOUDA': 'SOUSSE',
    'KSAR HELLAL': 'MONASTIR',
    'MOKNINE': 'MONASTIR',
    'JEMMAL': 'MONASTIR',
    'TEBOULBA': 'MONASTIR',
    'BEKALTA': 'MONASTIR',
    'SAHLINE': 'MONASTIR',
    'OUERDANINE': 'MONASTIR',
    'KSOUR ESSEF': 'MAHDIA',
    'EL JEM': 'MAHDIA',
    'CHEBBA': 'MAHDIA',
    'MELLOULECH': 'MAHDIA',
    'SIDI ALOUANE': 'MAHDIA',
    'SAKIET EZZIT': 'SFAX',
    'SAKIET EDDAIER': 'SFAX',
    'THYNA': 'SFAX',
    'AGHAREB': 'SFAX',
    'JEBENIANA': 'SFAX',
    'KERKENNAH': 'SFAX',
    'MAHRES': 'SFAX',
    'SKHIRA': 'SFAX',
    'BIR ALI': 'SFAX',
    'HENCHA': 'SFAX',
  };

  static final List<MapEntry<RegExp, String>> _delegationMatchers = _delegationMap.entries
      .map((e) => MapEntry(
            RegExp('(?:^|[^A-Z0-9À-ÖØ-Ý])${RegExp.escape(e.key)}(?:\$|[^A-Z0-9À-ÖØ-Ý])'),
            e.value,
          ))
      .toList(growable: false);

  static const List<String> _knownGouvernorats = [
    'TUNIS', 'ARIANA', 'BEN AROUS', 'MANOUBA', 'NABEUL', 'ZAGHOUAN',
    'BIZERTE', 'BEJA', 'BÉJA', 'JENDOUBA', 'KEF', 'LE KEF', 'SILIANA',
    'SOUSSE', 'MONASTIR', 'MAHDIA', 'SFAX', 'KAIROUAN', 'KASSERINE',
    'SIDI BOUZID', 'GABES', 'GABÈS', 'MEDENINE', 'MÉDENINE', 'TATAOUINE',
    'GAFSA', 'TOZEUR', 'KEBILI'
  ];

  static final List<MapEntry<RegExp, String>> _gouvernoratMatchers = _knownGouvernorats
      .map((g) {
        String normalized = g;
        if (g == 'BÉJA') normalized = 'BEJA';
        if (g == 'LE KEF') normalized = 'KEF';
        if (g == 'GABÈS') normalized = 'GABES';
        if (g == 'MÉDENINE') normalized = 'MEDENINE';
        return MapEntry(
          RegExp('(?:^|[^A-Z0-9À-ÖØ-Ý])${RegExp.escape(g)}(?:\$|[^A-Z0-9À-ÖØ-Ý])'),
          normalized,
        );
      })
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _resolvedGarde = widget.garde;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_resolvedGarde == null) {
        final args = ModalRoute.of(context)?.settings.arguments;
        if (args is GardeModel) {
          setState(() {
            _resolvedGarde = args;
          });
        }
      }
      _fetchPharmacyDetails();
      // Différer l'initialisation de la PlatformView GoogleMap après la transition de page
      Future.delayed(const Duration(milliseconds: 280), () {
        if (mounted) {
          setState(() => _mapReady = true);
        }
      });
    });
  }

  int? get _targetId => _resolvedGarde?.id ?? widget.pharmacyId;

  Future<void> _fetchPharmacyDetails() async {
    final id = _targetId;
    if (id == null || id <= 0) return;

    try {
      final results = await Future.wait([
        _fetchUserById(id),
        _fetchServicesAndImages(id),
      ]);

      final fetchedUser = results[0] as UserModel?;
      final imgResult = results[1] as ({List<ServiceImageItem> services, List<String> facades});

      if (mounted) {
        setState(() {
          if (fetchedUser != null) _user = fetchedUser;
          _services = imgResult.services;
          _facadeImages = imgResult.facades;
        });
      }
    } catch (_) {}
  }

  Future<({List<ServiceImageItem> services, List<String> facades})> _fetchServicesAndImages(int id) async {
    final List<ServiceImageItem> loaded = [];
    final List<String> facades = [];
    try {
      final res = await _api.post(
        'image/allImages',
        data: {'id': id},
        options: Options(headers: {'id': id.toString()}),
      );

      if (res.data != null && res.data is List) {
        for (final item in res.data as List) {
          if (item is Map) {
            final type = item['type']?.toString() ?? 'Service';
            final lowerType = type.toLowerCase();
            final isFacade = lowerType.contains('façade') || lowerType.contains('facade');
            final files = item['files'];
            if (files is List) {
              for (final f in files) {
                final fn = f['filename']?.toString();
                if (fn != null && fn.isNotEmpty) {
                  loaded.add(ServiceImageItem(type: type, filename: fn));
                  if (isFacade) {
                    facades.add(fn);
                  }
                }
              }
            }
          }
        }
      }
    } catch (_) {}
    return (services: loaded, facades: facades);
  }

  Future<UserModel?> _fetchUserById(int id) async {
    // Le backend peut renvoyer l'utilisateur connecté (token) au lieu de la cible :
    // on n'accepte qu'un résultat dont l'id correspond à la pharmacie demandée.
    bool isTarget(UserModel u) => u.id == null || u.id == id;

    // 1. Priorité 1 : user/getPharmacie avec header 'code' (Identique React pharmacieGetById)
    String? code = _resolvedGarde?.rawCode;
    if ((code == null || code.isEmpty) && _resolvedGarde != null) {
      final rawVal = '${_resolvedGarde!.id ?? id}-${_resolvedGarde!.tva ?? "undefined"}-${_resolvedGarde!.nomPharmacieFr ?? ""}';
      code = CryptoHelper.encryptCryptoJS(rawVal);
    }

    if (code != null && code.isNotEmpty) {
      try {
        final res = await _api.post(
          'user/getPharmacie',
          options: Options(headers: {'code': code}),
          useCache: false,
          forceRefresh: true,
        );
        if (res.data != null && res.data is Map<String, dynamic>) {
          final parsed = UserModel.fromJson(res.data as Map<String, dynamic>);
          if ((parsed.id != null || (parsed.nom?.isNotEmpty ?? false)) && isTarget(parsed)) {
            return parsed;
          }
        }
      } catch (_) {}
    }

    // 2. Priorité 2 : user/getUser avec header 'id' (Identique React userGetById)
    try {
      final res = await _api.post(
        'user/getUser',
        data: {'id': id},
        options: Options(headers: {'id': id.toString()}),
        useCache: false,
        forceRefresh: true,
      );
      if (res.data != null && res.data is Map<String, dynamic>) {
        final parsed = UserModel.fromJson(res.data as Map<String, dynamic>);
        if (parsed.id == id) {
          return parsed;
        }
      }
    } catch (_) {}

    return null;
  }

  String _resolveGouvernorat(String adresse, [String? tel]) {
    // 1. Récupération directe depuis l'objet retourné par l'API backend (comme React: user.top_gouvernorat?.nom)
    if (_user?.gouvernoratNom != null && _user!.gouvernoratNom!.trim().isNotEmpty) {
      return _user!.gouvernoratNom!.trim().toUpperCase();
    }

    // 2. Si le modèle garde contenait le gouvernorat
    if (_resolvedGarde?.gouvernorat != null && _resolvedGarde!.gouvernorat!.trim().isNotEmpty) {
      return _resolvedGarde!.gouvernorat!.trim().toUpperCase();
    }

    final upper = adresse.toUpperCase();

    // 3. Délégations et communes tunisiennes avec expressions régulières pré-compilées
    for (final entry in _delegationMatchers) {
      if (entry.key.hasMatch(upper)) {
        return entry.value;
      }
    }

    // 4. Détection par présence explicite d'un des 24 gouvernorats dans l'adresse
    for (final entry in _gouvernoratMatchers) {
      if (entry.key.hasMatch(upper)) {
        return entry.value;
      }
    }

    // 5. Indicatif régional téléphonique tunisien fixe (Plan de numérotation TT)
    if (tel != null && tel.isNotEmpty) {
      var cleanTel = tel.replaceAll(RegExp(r'\s+|-'), '');
      if (cleanTel.startsWith('+216')) cleanTel = cleanTel.substring(4);
      if (cleanTel.startsWith('00216')) cleanTel = cleanTel.substring(5);
      if (cleanTel.startsWith('216') && cleanTel.length == 11) cleanTel = cleanTel.substring(3);

      if (cleanTel.startsWith('724')) {
        return 'BIZERTE'; // 724 = Région Bizerte
      } else if (cleanTel.startsWith('722') || cleanTel.startsWith('723')) {
        return 'NABEUL'; // 722, 723 = Cap Bon / Nabeul
      } else if (cleanTel.startsWith('71')) {
        return 'TUNIS'; // Grand Tunis
      } else if (cleanTel.startsWith('74')) {
        return 'SFAX'; // Sfax
      } else if (cleanTel.startsWith('734')) {
        return 'MONASTIR';
      } else if (cleanTel.startsWith('736')) {
        return 'MAHDIA';
      } else if (cleanTel.startsWith('73')) {
        return 'SOUSSE';
      } else if (cleanTel.startsWith('75')) {
        return 'GABES';
      } else if (cleanTel.startsWith('76')) {
        return 'GAFSA';
      } else if (cleanTel.startsWith('77')) {
        return 'KAIROUAN';
      } else if (cleanTel.startsWith('78')) {
        return 'BEJA';
      }
    }

    // 6. Délégation ou non renseigné (jamais de gouvernorat par défaut forcé)
    if (_user?.delegation != null && _user!.delegation!.trim().isNotEmpty) {
      return _user!.delegation!.trim().toUpperCase();
    }

    return 'Non renseigné';
  }

  Future<void> _callNumber(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return;
    final uri = Uri.parse('tel:$cleaned');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _openGoogleMaps(double lat, double lng) async {
    final uri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&dir_action=navigate');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(uri);
      }
    } catch (_) {
      try {
        await launchUrl(uri);
      } catch (_) {}
    }
  }

  void _openImageFullScreen(
    BuildContext context,
    List<_GalleryPhotoItem> items, {
    int initialIndex = 0,
  }) {
    if (items.isEmpty) return;
    final safeIndex = initialIndex.clamp(0, items.length - 1);
    showDialog(
      context: context,
      barrierColor: Colors.black87,
      builder: (_) => _FullScreenImageGalleryDialog(
        items: items,
        initialIndex: safeIndex,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double bottomPadding = MediaQuery.of(context).padding.bottom;
    final bool isAr = context.watch<LocaleProvider>().isArabic;

    final g = _resolvedGarde;
    final u = _user;

    final String nomFr = (u?.nom?.isNotEmpty == true
            ? u!.nom!
            : (g?.nomPharmacieFr?.isNotEmpty == true ? g!.nomPharmacieFr! : 'Pharmacie'))
        .trim();
    final String? nomAr = (u?.nomAr?.trim().isNotEmpty == true)
        ? u!.nomAr!.trim()
        : ((g?.nomPharmacieAr?.trim().isNotEmpty == true) ? g!.nomPharmacieAr!.trim() : null);
    final String nomPharmacie = (isAr && nomAr != null && nomAr.isNotEmpty) ? nomAr : nomFr;

    final String adresseFr = (u?.adresse?.isNotEmpty == true
            ? u!.adresse!
            : (g?.adresseFr?.isNotEmpty == true ? g!.adresseFr! : ''))
        .trim();
    final String? adresseAr = (u?.adresseAr?.trim().isNotEmpty == true)
        ? u!.adresseAr!.trim()
        : ((g?.adresseAr?.trim().isNotEmpty == true) ? g!.adresseAr!.trim() : null);
    final String adresse = (isAr && adresseAr != null && adresseAr.isNotEmpty) ? adresseAr : adresseFr;

    final String tel = (u?.tel?.isNotEmpty == true
            ? u!.tel!
            : (g?.tel?.isNotEmpty == true ? g!.tel! : ''))
        .trim();

    final double? lat = u?.lat ?? g?.lat;
    final double? lng = u?.lng ?? g?.lng;

    final String gouvernorat = _resolveGouvernorat(adresseFr, tel);
    final bool isJeune = u?.isJeunePharmacie == true;

    final ImageProvider bgImage = _facadeImages.isNotEmpty
        ? CachedNetworkImageProvider(
            '${AppConstants.backBaseUrl}${_facadeImages.first.startsWith('/') ? _facadeImages.first.substring(1) : _facadeImages.first}',
          ) as ImageProvider
        : ResizeImage(
            AssetImage(
              isJeune ? 'assets/images/back-details-jeune.png' : 'assets/images/back-details.png',
            ),
            width: 1080,
          );

    return Scaffold(
      backgroundColor: const Color(0xFF1E293B),
      body: Stack(
        children: [
          // ─── BACKGROUND IMAGE + OVERLAY (Isolés dans un RepaintBoundary pour éviter les repaints au scroll) ───
          Positioned.fill(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image(
                    image: bgImage,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    filterQuality: FilterQuality.low,
                    errorBuilder: (_, __, ___) => Image.asset(
                      'assets/images/back-details.png',
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      cacheWidth: 1080,
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.35),
                          Colors.black.withValues(alpha: 0.15),
                          Colors.black.withValues(alpha: 0.45),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ─── SCROLLABLE CONTENT ───
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.only(bottom: bottomPadding + 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ─── TOP BAR WITH BACK BUTTON & LANGUAGE SWITCHER ───
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        InkWell(
                          onTap: () => Navigator.pop(context),
                          borderRadius: BorderRadius.circular(24),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.25),
                                width: 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.arrowLeft, size: 16, color: Colors.white),
                                SizedBox(width: 6),
                                Text(
                                  'Retour',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const LanguageSwitcherButton(compact: true),
                      ],
                    ),
                  ),

                  // ─── HERO TITLE OVER STOREFRONT ───
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                    child: Text(
                      nomPharmacie.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 0.2,
                        shadows: [
                          Shadow(
                            color: Colors.black87,
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // ─── CARD 1: INFORMATIONS (Identique React .info-card) ───
                  _buildSectionCard(
                    icon: LucideIcons.user,
                    title: 'Informations',
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Item 1: NOM COMPLET
                          _buildInfoItem(
                            label: 'NOM COMPLET',
                            icon: LucideIcons.user,
                            value: nomPharmacie.toUpperCase(),
                          ),

                          // Item 2: ADRESSE
                          _buildInfoItem(
                            label: 'ADRESSE',
                            icon: LucideIcons.mapPin,
                            value: adresse.isNotEmpty ? adresse : 'Non renseignée',
                          ),

                          // Item 3: GOUVERNORAT
                          _buildInfoItem(
                            label: 'GOUVERNORAT',
                            icon: LucideIcons.building2,
                            value: gouvernorat,
                          ),

                          // Item 4: TÉLÉPHONE (Lien cliquable bleu)
                          _buildInfoItem(
                            label: 'TÉLÉPHONE',
                            icon: LucideIcons.phone,
                            value: tel.isNotEmpty ? tel : 'Non renseigné',
                            isPhone: true,
                          ),

                          // Si jeune pharmacien (rôle 7) : afficher détails supplémentaires
                          if (isJeune) ...[
                            if (u?.login != null && u!.login!.isNotEmpty)
                              _buildInfoItem(
                                label: 'E-MAIL',
                                icon: LucideIcons.mail,
                                value: u.login!,
                              ),
                            if (u?.identifiant != null && u!.identifiant!.isNotEmpty)
                              _buildInfoItem(
                                label: 'NUM ORDRE',
                                icon: LucideIcons.hash,
                                value: u.identifiant!,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // ─── CARD 2: LOCALISATION (Identique React .info-card) ───
                  _buildSectionCard(
                    icon: LucideIcons.map,
                    title: 'Localisation',
                    child: (lat != null && lng != null && lat != 0)
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: 260,
                                width: double.infinity,
                                child: _mapReady
                                    ? RepaintBoundary(
                                        child: GoogleMap(
                                          initialCameraPosition: CameraPosition(
                                            target: LatLng(lat, lng),
                                            zoom: 15,
                                          ),
                                          markers: {
                                            Marker(
                                              markerId: MarkerId('loc_${_targetId ?? 0}'),
                                              position: LatLng(lat, lng),
                                              infoWindow: InfoWindow(title: nomPharmacie),
                                            ),
                                          },
                                          liteModeEnabled: true,
                                          myLocationButtonEnabled: false,
                                          zoomControlsEnabled: false,
                                          mapToolbarEnabled: false,
                                        ),
                                      )
                                    : const ColoredBox(
                                        color: Color(0xFFE2E8F0),
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            color: AppColors.primaryGreen,
                                            strokeWidth: 2.5,
                                          ),
                                        ),
                                      ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _openGoogleMaps(lat, lng),
                                    icon: const Icon(LucideIcons.navigation, size: 16),
                                    label: const Text(
                                      'Ouvrir dans Google Maps',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryGreen,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Container(
                            height: 240,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.all(16),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(LucideIcons.mapPinOff, size: 44, color: Color(0xFF6C757D)),
                                SizedBox(height: 10),
                                Text(
                                  'Localisation indisponible',
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: Color(0xFF6C757D),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),

                  // ─── CARD 3: LISTE DES SERVICES (À part des photos) ───
                  _buildServicesListSection(),

                  // ─── CARD 4: PHOTOS (Façade, salle d'injection, etc.) ───
                  _buildSectionCard(
                    icon: LucideIcons.image,
                    title: 'Photos',
                    child: _services.isNotEmpty
                        ? Builder(
                            builder: (context) {
                              final galleryItems = _services.map((srv) {
                                final fn = srv.filename.startsWith('/')
                                    ? srv.filename.substring(1)
                                    : srv.filename;
                                return _GalleryPhotoItem(
                                  imageUrl: '${AppConstants.backBaseUrl}uploads/$fn',
                                  title: srv.type,
                                );
                              }).toList();

                              return Container(
                                padding: const EdgeInsets.all(16),
                                height: 290,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _services.length,
                                  separatorBuilder: (_, __) => const SizedBox(width: 14),
                                  itemBuilder: (ctx, i) {
                                    final s = _services[i];
                                    final imgUrl = galleryItems[i].imageUrl;

                                    return InkWell(
                                      onTap: () => _openImageFullScreen(
                                        context,
                                        galleryItems,
                                        initialIndex: i,
                                      ),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.center,
                                    children: [
                                      Stack(
                                        children: [
                                          Container(
                                            width: 200,
                                            height: 190,
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: const Color(0xFF89C998),
                                                width: 1.5,
                                              ),
                                              borderRadius: BorderRadius.circular(10),
                                              color: Colors.white,
                                            ),
                                            padding: const EdgeInsets.all(4),
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(8),
                                              child: CachedNetworkImage(
                                                imageUrl: imgUrl,
                                                fit: BoxFit.cover,
                                                placeholder: (_, __) => const Center(
                                                  child: CircularProgressIndicator(
                                                    color: AppColors.primaryGreen,
                                                    strokeWidth: 2.5,
                                                  ),
                                                ),
                                                errorWidget: (_, __, ___) => Image.network(
                                                  imgUrl,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) => Container(
                                                    color: Colors.grey.shade100,
                                                    child: const Center(
                                                      child: Icon(LucideIcons.image, color: Colors.grey, size: 40),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          // Zoom Indicator Badge
                                          Positioned(
                                            bottom: 10,
                                            right: 10,
                                            child: Container(
                                              padding: const EdgeInsets.all(5),
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(alpha: 0.65),
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: const Icon(
                                                LucideIcons.maximize2,
                                                color: Colors.white,
                                                size: 13,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      SizedBox(
                                        width: 200,
                                        child: Text(
                                          s.type,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF2C3E50),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          );
                          },
                        )
                        : Container(
                            height: 180,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.all(16),
                            child: const Text(
                              'Aucune photo disponible',
                              style: TextStyle(
                                fontSize: 15,
                                color: Color(0xFF6C757D),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _collectResolvedServiceNames() {
    final result = <String>[];
    final seen = <String>{};

    void addName(String? raw) {
      final clean = raw?.trim() ?? '';
      if (clean.isEmpty || clean.toLowerCase() == 'null') return;
      if (seen.add(clean.toLowerCase())) {
        result.add(clean);
      }
    }

    if (_user != null) {
      for (final s in _user!.services) {
        addName(s.nom);
      }
    }
    if (_resolvedGarde != null) {
      for (final s in _resolvedGarde!.services) {
        addName(s);
      }
    }
    return result;
  }

  IconData _iconForServiceName(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('injection') || lower.contains('حقن')) {
      return LucideIcons.syringe;
    }
    if (lower.contains('vét') || lower.contains('vet') || lower.contains('بيطر')) {
      return LucideIcons.pawPrint;
    }
    if (lower.contains('orthop') || lower.contains('matériel')) {
      return LucideIcons.accessibility;
    }
    if (lower.contains('test') || lower.contains('dépist') || lower.contains('tension')) {
      return LucideIcons.activity;
    }
    return LucideIcons.checkCircle2;
  }

  Widget _buildServicesListSection() {
    final serviceNames = _collectResolvedServiceNames();
    return _buildSectionCard(
      icon: LucideIcons.settings,
      title: 'Services',
      child: serviceNames.isNotEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: serviceNames.map((name) {
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFA7F3D0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _iconForServiceName(name),
                          size: 15,
                          color: AppColors.primaryGreen,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.forestGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            )
          : Container(
              height: 90,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(16),
              child: const Text(
                'Aucun service renseigné',
                style: TextStyle(
                  fontSize: 15,
                  color: Color(0xFF6C757D),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
    );
  }

  // ─── REUSABLE SECTION CARD (.info-card Identique React) ───
  Widget _buildSectionCard({
    required IconData icon,
    required String title,
    required Widget child,
  }) {
    return RepaintBoundary(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.90),
          border: Border.all(color: const Color(0xFFE9ECEF), width: 1),
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header (.info-card .card-header Identique React)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
                gradient: LinearGradient(
                  colors: [Color(0xFFFDFDFD), Color(0xFFE6E1EB)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border(
                  bottom: BorderSide(color: Color(0xFFE9ECEF), width: 1),
                ),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: const Color(0xFF212529)),
                  const SizedBox(width: 10),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF212529),
                    ),
                  ),
                ],
              ),
            ),
            // Body
            child,
          ],
        ),
      ),
    );
  }

  // ─── BULLE INFO ITEM (Identique React .info-item) ───
  Widget _buildInfoItem({
    required String label,
    required IconData icon,
    required String value,
    bool isPhone = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: const Color(0xFF28A745), // Vert React identique
          width: 1.8,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFF333333),
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Icon(
                icon,
                size: 19,
                color: const Color(0xFF28A745),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: isPhone && value != 'Non renseigné'
                    ? InkWell(
                        onTap: () => _callNumber(value),
                        child: Text(
                          value,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF007BFF), // Bleu lien React identique
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      )
                    : Text(
                        value,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF2C3E50),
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

class _GalleryPhotoItem {
  final String imageUrl;
  final String title;

  const _GalleryPhotoItem({
    required this.imageUrl,
    required this.title,
  });
}

class _FullScreenImageGalleryDialog extends StatefulWidget {
  final List<_GalleryPhotoItem> items;
  final int initialIndex;

  const _FullScreenImageGalleryDialog({
    required this.items,
    required this.initialIndex,
  });

  @override
  State<_FullScreenImageGalleryDialog> createState() =>
      _FullScreenImageGalleryDialogState();
}

class _FullScreenImageGalleryDialogState
    extends State<_FullScreenImageGalleryDialog> {
  late final PageController _pageController;
  late final TransformationController _transformationController;
  late int _currentIndex;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    _transformationController = TransformationController()
      ..addListener(_handleTransformChanged);
  }

  void _handleTransformChanged() {
    final zoomed = _transformationController.value.getMaxScaleOnAxis() > 1.02;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _toggleDoubleTapZoom() {
    if (_isZoomed) {
      _transformationController.value = Matrix4.identity();
    } else {
      _transformationController.value = Matrix4.diagonal3Values(2.5, 2.5, 1.0);
    }
  }

  void _goToPage(int index) {
    if (index < 0 || index >= widget.items.length) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _transformationController.removeListener(_handleTransformChanged);
    _transformationController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentItem = widget.items[_currentIndex];
    final hasMultiple = widget.items.length > 1;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  currentItem.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasMultiple) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_currentIndex + 1} / ${widget.items.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(LucideIcons.x, color: Colors.white, size: 24),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                PageView.builder(
                  controller: _pageController,
                  itemCount: widget.items.length,
                  physics: _isZoomed
                      ? const NeverScrollableScrollPhysics()
                      : const BouncingScrollPhysics(),
                  onPageChanged: (index) {
                    _transformationController.value = Matrix4.identity();
                    setState(() {
                      _isZoomed = false;
                      _currentIndex = index;
                    });
                  },
                  itemBuilder: (ctx, i) {
                    final item = widget.items[i];
                    return Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: GestureDetector(
                          onDoubleTap: i == _currentIndex ? _toggleDoubleTapZoom : null,
                          child: InteractiveViewer(
                            transformationController:
                                i == _currentIndex ? _transformationController : null,
                            panEnabled: _isZoomed,
                            scaleEnabled: true,
                            minScale: 1.0,
                            maxScale: 4.0,
                            child: CachedNetworkImage(
                              imageUrl: item.imageUrl,
                              fit: BoxFit.contain,
                              placeholder: (_, __) => const Center(
                                child: CircularProgressIndicator(
                                  color: AppColors.primaryGreen,
                                ),
                              ),
                              errorWidget: (_, __, ___) => Image.network(
                                item.imageUrl,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Center(
                                  child: Icon(
                                    LucideIcons.imageOff,
                                    color: Colors.white70,
                                    size: 48,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (hasMultiple && _currentIndex > 0)
                  Positioned(
                    left: 6,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        onPressed: () => _goToPage(_currentIndex - 1),
                        icon: const Icon(
                          LucideIcons.chevronLeft,
                          color: Colors.white,
                          size: 24,
                        ),
                        tooltip: 'Précédent',
                      ),
                    ),
                  ),
                if (hasMultiple && _currentIndex < widget.items.length - 1)
                  Positioned(
                    right: 6,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: IconButton(
                        onPressed: () => _goToPage(_currentIndex + 1),
                        icon: const Icon(
                          LucideIcons.chevronRight,
                          color: Colors.white,
                          size: 24,
                        ),
                        tooltip: 'Suivant',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (hasMultiple) ...[
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(widget.items.length, (i) {
                final isActive = i == _currentIndex;
                return GestureDetector(
                  onTap: () => _goToPage(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: isActive ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: isActive
                          ? AppColors.primaryGreen
                          : Colors.white.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                );
              }),
            ),
          ],
          const SizedBox(height: 10),
          const Center(
            child: Text(
              'Pincez pour zoomer',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
