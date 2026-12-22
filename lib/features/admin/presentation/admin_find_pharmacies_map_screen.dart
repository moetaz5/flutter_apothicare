import 'dart:async';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/models/garde_model.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/garde_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_loading_indicator.dart';
import '../../gardes/presentation/fiche_pharmacie_screen.dart';
import '../../gardes/presentation/widgets/custom_map_marker.dart';

class AdminFindPharmaciesMapScreen extends StatefulWidget {
  final bool isNightMode;

  const AdminFindPharmaciesMapScreen({
    super.key,
    this.isNightMode = false,
  });

  @override
  State<AdminFindPharmaciesMapScreen> createState() => _AdminFindPharmaciesMapScreenState();
}

class _AdminFindPharmaciesMapScreenState extends State<AdminFindPharmaciesMapScreen> {
  final Completer<GoogleMapController> _mapController = Completer();

  List<Map<String, dynamic>> _options = [];
  int? _selectedOptionId;
  String? _selectedOptionLabel;

  List<GardeModel> _pharmacies = [];
  GardeModel? _selectedPharmacy;
  Set<Marker> _markers = {};
  bool _isLoadingOptions = true;
  bool _isLoadingPharmacies = false;
  bool _isSatellite = false;
  bool _showListSheet = false;

  static const LatLng _defaultCenter = LatLng(36.8065, 10.1815); // Tunis

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await CustomMapMarkerHelper.initMarkers();
      if (!mounted) return;
      await _loadSelectorOptions();
    });
  }

  Future<void> _loadSelectorOptions() async {
    setState(() {
      _isLoadingOptions = true;
    });

    final admin = context.read<AdminProvider>();
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;

    try {
      if (widget.isNightMode) {
        await admin.fetchGouvernorats();
        _options = admin.gouvernorats.map((g) {
          final id = int.tryParse((g['id'] ?? g['value'] ?? '0').toString()) ?? 0;
          final label = (g['nom'] ?? g['designation'] ?? g['label'] ?? 'Gouvernorat').toString();
          return {'id': id, 'label': label};
        }).where((o) => (o['id'] as int) > 0).toList();
      } else {
        if (user?.idRole == 4 && user?.id != null) {
          final zones = await admin.fetchUserZonesGardes(user!.id!);
          _options = zones.map((z) {
            final id = int.tryParse((z['id'] ?? z['value'] ?? '0').toString()) ?? 0;
            final label = (z['nom_zone'] ?? z['designation'] ?? z['nom'] ?? z['label'] ?? 'Zone').toString();
            return {'id': id, 'label': label};
          }).where((o) => (o['id'] as int) > 0).toList();
        } else {
          await admin.fetchTbGardes();
          _options = admin.tbGardes.map((z) {
            final id = int.tryParse((z['id'] ?? z['value'] ?? '0').toString()) ?? 0;
            final label = (z['nom_zone'] ?? z['designation'] ?? z['nom'] ?? z['label'] ?? 'Zone').toString();
            return {'id': id, 'label': label};
          }).where((o) => (o['id'] as int) > 0).toList();
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _isLoadingOptions = false;
    });
  }

  Future<void> _onOptionSelected(int id, String label) async {
    setState(() {
      _selectedOptionId = id;
      _selectedOptionLabel = label;
      _isLoadingPharmacies = true;
      _selectedPharmacy = null;
    });

    final admin = context.read<AdminProvider>();
    List<GardeModel> results = [];

    if (widget.isNightMode) {
      results = await admin.fetchPharmaciensByIdGv(id);
    } else {
      results = await admin.findGardesByZone(id);
    }

    if (!mounted) return;

    _pharmacies = results;
    _buildMarkers();

    setState(() {
      _isLoadingPharmacies = false;
    });

    if (_pharmacies.isNotEmpty) {
      _fitCameraToPharmacies();
    } else {
      AppToast.showInfo('Aucune pharmacie trouvée pour $label', context);
    }
  }

  void _buildMarkers() {
    final Set<Marker> markers = {};
    for (int i = 0; i < _pharmacies.length; i++) {
      final ph = _pharmacies[i];
      if (ph.lat == null || ph.lng == null || ph.lat == 0 || ph.lng == 0) continue;

      final isSelected = _selectedPharmacy != null &&
          ((_selectedPharmacy!.id != null && _selectedPharmacy!.id == ph.id) ||
              _selectedPharmacy!.nomPharmacie == ph.nomPharmacie);

      final isNight = widget.isNightMode || ph.typeGarde?.toLowerCase() == 'nuit';
      final markerIcon = isSelected
          ? (CustomMapMarkerHelper.selectedMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure))
          : (isNight
              ? (CustomMapMarkerHelper.nightMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueViolet))
              : (CustomMapMarkerHelper.dayMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen)));

      markers.add(
        Marker(
          markerId: MarkerId('ph_${ph.id ?? i}_${ph.lat}_${ph.lng}'),
          position: LatLng(ph.lat!, ph.lng!),
          icon: markerIcon,
          onTap: () async {
            setState(() {
              _selectedPharmacy = ph;
              _buildMarkers();
            });
            _animateTo(ph.lat!, ph.lng!, zoom: 16);
            if (ph.nomPharmacieAr == null || ph.adresseAr == null) {
              try {
                final enriched = await context.read<GardeProvider>().enrichGardeWithDetails(ph, notify: false);
                if (mounted && _selectedPharmacy?.id == ph.id) {
                  setState(() {
                    _selectedPharmacy = enriched;
                    for (int idx = 0; idx < _pharmacies.length; idx++) {
                      if (_pharmacies[idx].id == ph.id) {
                        _pharmacies[idx] = enriched;
                      }
                    }
                  });
                }
              } catch (_) {}
            }
          },
        ),
      );
    }
    _markers = markers;
  }

  Future<void> _animateTo(double lat, double lng, {double zoom = 15}) async {
    try {
      final controller = await _mapController.future;
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(target: LatLng(lat, lng), zoom: zoom),
        ),
      );
    } catch (_) {}
  }

  Future<void> _fitCameraToPharmacies() async {
    final valid = _pharmacies.where((p) => p.lat != null && p.lng != null && p.lat != 0 && p.lng != 0).toList();
    if (valid.isEmpty) return;

    if (valid.length == 1) {
      await _animateTo(valid.first.lat!, valid.first.lng!, zoom: 15);
      return;
    }

    double minLat = valid.first.lat!;
    double maxLat = valid.first.lat!;
    double minLng = valid.first.lng!;
    double maxLng = valid.first.lng!;

    for (final p in valid) {
      if (p.lat! < minLat) minLat = p.lat!;
      if (p.lat! > maxLat) maxLat = p.lat!;
      if (p.lng! < minLng) minLng = p.lng!;
      if (p.lng! > maxLng) maxLng = p.lng!;
    }

    try {
      final controller = await _mapController.future;
      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat, minLng),
            northeast: LatLng(maxLat, maxLng),
          ),
          70,
        ),
      );
    } catch (_) {
      await _animateTo(valid.first.lat!, valid.first.lng!, zoom: 13);
    }
  }

  void _showOptionPickerModal() {
    String filterQuery = '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final filtered = _options.where((o) {
            if (filterQuery.trim().isEmpty) return true;
            return (o['label'] ?? '').toString().toLowerCase().contains(filterQuery.trim().toLowerCase());
          }).toList();

          return Container(
            height: MediaQuery.of(context).size.height * 0.68,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      widget.isNightMode
                          ? 'Sélectionner un gouvernorat'
                          : 'Sélectionner un TB de garde',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.forestGreen,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (v) => setModalState(() => filterQuery = v),
                  decoration: InputDecoration(
                    hintText: widget.isNightMode
                        ? 'Rechercher un gouvernorat...'
                        : 'Rechercher un TB de garde...',
                    hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                    prefixIcon: const Icon(LucideIcons.search, size: 18, color: AppColors.primaryGreen),
                    filled: true,
                    fillColor: const Color(0xFFF1F5F9),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text(
                            'Aucun résultat trouvé',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                        )
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          itemBuilder: (_, i) {
                            final item = filtered[i];
                            final id = item['id'] as int;
                            final label = item['label'] as String;
                            final isSelected = id == _selectedOptionId;

                            return ListTile(
                              onTap: () {
                                Navigator.pop(ctx);
                                _onOptionSelected(id, label);
                              },
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              tileColor: isSelected ? AppColors.primaryGreen.withValues(alpha: 0.1) : null,
                              leading: Icon(
                                widget.isNightMode ? LucideIcons.building2 : LucideIcons.mapPin,
                                size: 18,
                                color: isSelected ? AppColors.primaryGreen : AppColors.textSecondary,
                              ),
                              title: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                  color: isSelected ? AppColors.forestGreen : AppColors.textPrimary,
                                ),
                              ),
                              trailing: isSelected
                                  ? const Icon(LucideIcons.checkCircle2, size: 18, color: AppColors.primaryGreen)
                                  : const Icon(LucideIcons.chevronRight, size: 16, color: AppColors.textMuted),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showEditPharmacyModal(GardeModel ph) async {
    if (ph.id == null) {
      AppToast.showError('Identifiant de la pharmacie introuvable', context);
      return;
    }

    final admin = context.read<AdminProvider>();
    final details = await admin.fetchUserDetailsById(ph.id!);
    if (!mounted) return;

    final userMap = details?['user'] is Map
        ? Map<String, dynamic>.from(details!['user'] as Map)
        : (details ?? <String, dynamic>{});

    final nomController = TextEditingController(text: (userMap['nom'] ?? ph.nomPharmacie ?? '').toString());
    final nomArController = TextEditingController(text: (userMap['nom_ar'] ?? userMap['nomAr'] ?? '').toString());
    final emailController = TextEditingController(text: (userMap['email'] ?? userMap['login'] ?? '').toString());
    final telController = TextEditingController(text: (userMap['tel'] ?? ph.tel ?? '').toString());
    final cnoptController = TextEditingController(text: (userMap['tva'] ?? userMap['num_cnopt'] ?? ph.tva ?? '').toString());
    final adresseController = TextEditingController(text: (userMap['adresse'] ?? ph.adresse ?? '').toString());
    final adresseArController = TextEditingController(text: (userMap['adresse_ar'] ?? userMap['adresseAr'] ?? '').toString());
    final latController = TextEditingController(text: (userMap['lat'] ?? ph.lat ?? '').toString());
    final lngController = TextEditingController(text: (userMap['lng'] ?? ph.lng ?? '').toString());
    final passwordController = TextEditingController();
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => Container(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 24,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(LucideIcons.pencil, color: Color(0xFFD97706), size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Modifier la pharmacie',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.forestGreen,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nomController,
                  decoration: InputDecoration(
                    labelText: 'Nom et prénom *',
                    filled: true,
                    fillColor: AppColors.scaffoldBackground,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nomArController,
                  decoration: InputDecoration(
                    labelText: 'Nom en arabe',
                    filled: true,
                    fillColor: AppColors.scaffoldBackground,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: cnoptController,
                        decoration: InputDecoration(
                          labelText: 'Numéro CNOPT *',
                          filled: true,
                          fillColor: AppColors.scaffoldBackground,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: telController,
                        decoration: InputDecoration(
                          labelText: 'Téléphone *',
                          filled: true,
                          fillColor: AppColors.scaffoldBackground,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: adresseController,
                  decoration: InputDecoration(
                    labelText: 'Adresse',
                    filled: true,
                    fillColor: AppColors.scaffoldBackground,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: adresseArController,
                  decoration: InputDecoration(
                    labelText: 'Adresse en arabe',
                    filled: true,
                    fillColor: AppColors.scaffoldBackground,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: latController,
                        decoration: InputDecoration(
                          labelText: 'Latitude *',
                          filled: true,
                          fillColor: AppColors.scaffoldBackground,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: lngController,
                        decoration: InputDecoration(
                          labelText: 'Longitude *',
                          filled: true,
                          fillColor: AppColors.scaffoldBackground,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (emailController.text.isNotEmpty) ...[
                  TextField(
                    controller: emailController,
                    decoration: InputDecoration(
                      labelText: 'E-mail / Login *',
                      filled: true,
                      fillColor: AppColors.scaffoldBackground,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: passwordController,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Nouveau mot de passe (optionnel)',
                    filled: true,
                    fillColor: AppColors.scaffoldBackground,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: isSubmitting
                        ? null
                        : () async {
                            setModalState(() => isSubmitting = true);
                            final res = await admin.updateUser({
                              ...userMap,
                              'id': ph.id,
                              'id_user': ph.id,
                              'role': 2,
                              'id_role': 2,
                              'nom': nomController.text.trim(),
                              'nomAr': nomArController.text.trim(),
                              'nom_ar': nomArController.text.trim(),
                              if (emailController.text.trim().isNotEmpty) 'email': emailController.text.trim(),
                              if (emailController.text.trim().isNotEmpty) 'login': emailController.text.trim(),
                              'tel': telController.text.trim(),
                              'tva': cnoptController.text.trim(),
                              'num_cnopt': cnoptController.text.trim(),
                              'adresse': adresseController.text.trim(),
                              'adresseAr': adresseArController.text.trim(),
                              'adresse_ar': adresseArController.text.trim(),
                              'lat': latController.text.trim(),
                              'lng': lngController.text.trim(),
                              if (passwordController.text.trim().isNotEmpty) 'password': passwordController.text.trim(),
                            });
                            if (modalCtx.mounted) Navigator.pop(modalCtx);
                            if (!mounted) return;
                            if (res.success) {
                              AppToast.showSuccess(res.message, context);
                              if (_selectedOptionId != null && _selectedOptionLabel != null) {
                                _onOptionSelected(_selectedOptionId!, _selectedOptionLabel!);
                              }
                            } else {
                              AppToast.showError(res.message, context);
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          )
                        : const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openInGoogleMaps(GardeModel ph) async {
    if (ph.lat == null || ph.lng == null) return;
    final uri = Uri.parse('https://www.google.com/maps?q=${ph.lat},${ph.lng}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _callPhone(String tel) async {
    final cleaned = tel.replaceAll(RegExp(r'[^0-9+]'), '');
    if (cleaned.isEmpty) return;
    final uri = Uri.parse('tel:$cleaned');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  void _onBottomNavTapped(int index) {
    final user = context.read<AuthProvider>().currentUser;
    if (index == 0) {
      Navigator.pushNamedAndRemoveUntil(context, user?.homeRoute ?? AppRoutes.homeRegional, (r) => false);
    } else if (index == 1) {
      Navigator.pushNamed(context, AppRoutes.rechercheGarde);
    } else if (index == 2) {
      Navigator.pushNamed(context, user?.profileRoute ?? AppRoutes.adminProfile);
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
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: Column(
        children: [
          // Hero Top Bar + Selector Bar (Style Apothicare Pharmacien/Patient)
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              image: DecorationImage(
                image: AssetImage('assets/images/back-mobile.png'),
                fit: BoxFit.cover,
              ),
            ),
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xD9FFFFFF),
                    Color(0xC4F0F8EB),
                    Color(0x3871A246),
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(30),
                                border: Border.all(
                                  color: AppColors.primaryGreen.withValues(alpha: 0.5),
                                  width: 1.3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.undo2, size: 15, color: AppColors.primaryGreen),
                                  SizedBox(width: 6),
                                  Text(
                                    'Retour',
                                    style: TextStyle(
                                      color: AppColors.primaryGreen,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.isNightMode ? 'Pharmacies de Nuit' : 'Recherche Pharmacies',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppColors.forestGreen,
                                fontWeight: FontWeight.w900,
                                fontSize: 17,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                          if (_pharmacies.isNotEmpty) ...[
                            GestureDetector(
                              onTap: () => setState(() => _showListSheet = !_showListSheet),
                              child: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Icon(
                                  _showListSheet ? LucideIcons.map : LucideIcons.list,
                                  color: AppColors.primaryGreen,
                                  size: 18,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          GestureDetector(
                            onTap: () => setState(() => _isSatellite = !_isSatellite),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Icon(
                                _isSatellite ? LucideIcons.layers : LucideIcons.globe,
                                color: AppColors.forestGreen,
                                size: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  widget.isNightMode ? LucideIcons.moon : LucideIcons.mapPin,
                                  size: 15,
                                  color: AppColors.primaryGreen,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  widget.isNightMode
                                      ? 'RECHERCHER PAR GOUVERNORAT'
                                      : 'RECHERCHER PAR TB DE GARDE',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.forestGreen,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                const Spacer(),
                                if (_pharmacies.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.primaryGreen.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '${_pharmacies.length} pharmacie(s)',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: _isLoadingOptions ? null : _showOptionPickerModal,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _selectedOptionId != null
                                        ? AppColors.primaryGreen
                                        : const Color(0xFFCBD5E1),
                                    width: 1.4,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      LucideIcons.search,
                                      size: 18,
                                      color: _selectedOptionId != null
                                          ? AppColors.primaryGreen
                                          : AppColors.textMuted,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _isLoadingOptions
                                            ? 'Chargement des options...'
                                            : (_selectedOptionLabel ??
                                                (widget.isNightMode
                                                    ? 'Sélectionner un gouvernorat...'
                                                    : 'Sélectionner un TB de garde...')),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: _selectedOptionId != null
                                              ? FontWeight.w800
                                              : FontWeight.w500,
                                          color: _selectedOptionId != null
                                              ? AppColors.textPrimary
                                              : AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                    const Icon(LucideIcons.chevronDown, size: 18, color: AppColors.forestGreen),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Map or List Content
          Expanded(
            child: Stack(
              children: [
                GoogleMap(
                  initialCameraPosition: const CameraPosition(
                    target: _defaultCenter,
                    zoom: 11,
                  ),
                  mapType: _isSatellite ? MapType.hybrid : MapType.normal,
                  markers: _markers,
                  myLocationEnabled: true,
                  myLocationButtonEnabled: true,
                  zoomControlsEnabled: false,
                  onMapCreated: (controller) {
                    if (!_mapController.isCompleted) {
                      _mapController.complete(controller);
                    }
                  },
                  onTap: (_) {
                    if (_selectedPharmacy != null) {
                      setState(() {
                        _selectedPharmacy = null;
                        _buildMarkers();
                      });
                    }
                  },
                ),

                if (_isLoadingPharmacies)
                  AppLoadingIndicator.fullScreen(message: 'Chargement des pharmacies...'),

                // Optional List View Overlay
                if (_showListSheet && _pharmacies.isNotEmpty)
                  Positioned.fill(
                    child: Container(
                      color: AppColors.scaffoldBackground,
                      child: ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: _pharmacies.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (ctx, i) {
                          final ph = _pharmacies[i];
                          return _buildPharmacyInfoCard(ph, isFromList: true);
                        },
                      ),
                    ),
                  ),

                // Selected Marker InfoWindow Card at Bottom (Identique FindMaps.jsx InfoWindow)
                if (!_showListSheet && _selectedPharmacy != null)
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 16,
                    child: _buildPharmacyInfoCard(_selectedPharmacy!, isFromList: false),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: 0,
        notifCount: auth.unreadNotifications,
        secondIcon: LucideIcons.search,
        secondLabel: 'Gardes',
        onTap: _onBottomNavTapped,
      ),
    );
  }

  Widget _buildPharmacyInfoCard(GardeModel ph, {required bool isFromList}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Name + Modifier + Close
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primaryGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  widget.isNightMode ? LucideIcons.moon : LucideIcons.shieldPlus,
                  color: AppColors.primaryGreen,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ph.nomPharmacie ?? 'Pharmacie',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.forestGreen,
                      ),
                    ),
                    if (ph.tva != null && ph.tva!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        'Numéro CNOPT : ${ph.tva}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // Modifier Button (Identique FindMaps.jsx)
              if (ph.id != null)
                InkWell(
                  onTap: () => _showEditPharmacyModal(ph),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.pencil, size: 13, color: Color(0xFFB45309)),
                        SizedBox(width: 4),
                        Text(
                          'Modifier',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!isFromList) ...[
                const SizedBox(width: 4),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(LucideIcons.x, size: 18, color: AppColors.textMuted),
                  onPressed: () {
                    setState(() {
                      _selectedPharmacy = null;
                      _buildMarkers();
                    });
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 10),

          // Tel & Adresse
          if (ph.tel != null && ph.tel!.isNotEmpty) ...[
            InkWell(
              onTap: () => _callPhone(ph.tel!),
              child: Row(
                children: [
                  const Icon(LucideIcons.phone, size: 14, color: AppColors.primaryGreen),
                  const SizedBox(width: 8),
                  Text(
                    'Téléphone : ${ph.tel}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
          ],
          if (ph.adresse != null && ph.adresse!.isNotEmpty) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.mapPin, size: 14, color: AppColors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Adresse : ${ph.adresse}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF475569),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // Action Buttons: Consulter la fiche + Ouvrir dans Google Maps (Identique FindMaps.jsx)
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => FichePharmacieScreen(garde: ph),
                      ),
                    );
                  },
                  icon: const Icon(LucideIcons.eye, size: 15),
                  label: const Text('Consulter la fiche'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => _openInGoogleMaps(ph),
                  icon: const Icon(LucideIcons.externalLink, size: 15),
                  label: const Text('Google Maps'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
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

