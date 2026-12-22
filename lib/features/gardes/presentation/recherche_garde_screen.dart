import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/patient_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_logout_dialog.dart';
import '../../../shared/widgets/wave_clipper.dart';
import '../services/tableau_garde_pdf_service.dart';

/// Recherche Garde — identique à React `views/Gardes/SearchGarde.jsx`
/// Design aligné avec le reste de l'application Apothicare.
class RechercheGardeScreen extends StatefulWidget {
  const RechercheGardeScreen({super.key});

  @override
  State<RechercheGardeScreen> createState() => _RechercheGardeScreenState();
}

class _ZoneOption {
  final int id;
  final String label;
  final int? idGouvernorat;
  const _ZoneOption(this.id, this.label, {this.idGouvernorat});
}

class _RechercheGardeScreenState extends State<RechercheGardeScreen> {
  static const Color _navy = Color(0xFF163820);
  static const Color _green = Color(0xFF71A246);
  static const Color _greenDark = Color(0xFF558332);
  static const Color _bgGrey = Color(0xFFF0F4F8);

  final ApiClient _api = ApiClient();

  List<_ZoneOption> _zones = [];
  _ZoneOption? _selectedZone;
  List<Map<String, dynamic>> _entities = [];
  List<Map<String, dynamic>> _joursFeries = [];
  bool _loadingZones = true;
  bool _loadingTable = false;
  bool _isPrinting = false;

  // Quota journalier patient (max 3 tableaux de gardes distincts par jour)
  int _consultationCount = 0;
  int _maxLimit = 3;
  bool _limitReached = false;
  List<int> _consultedIds = [];
  String? _limitErrorMessage;

  bool _isPatientUser() {
    final user = context.read<AuthProvider>().currentUser;
    return user?.isPatient == true || user?.idRole == 3;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final patientProv = context.read<PatientProvider>();
      final user = auth.currentUser;
      final isPatient = user?.isPatient == true || user?.idRole == 3;
      if (isPatient) {
        patientProv.loadLocalGardeConsultations(user?.id);
        setState(() {
          _consultedIds = List<int>.from(patientProv.consultedGardeIdsToday);
          _maxLimit = patientProv.maxDailyGardeConsultations;
          _consultationCount = _consultedIds.length;
          _limitReached = _consultationCount >= _maxLimit;
        });
      } else {
        _loadTableau();
      }
    });
    _loadZones();
  }

  Future<void> _handleSelectZone(_ZoneOption zone) async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    final isPatient = user?.isPatient == true || user?.idRole == 3;

    if (!isPatient) {
      setState(() {
        _selectedZone = zone;
        _limitErrorMessage = null;
      });
      await _loadTableau();
      return;
    }

    setState(() {
      _loadingTable = true;
      _limitErrorMessage = null;
    });

    final patientProv = context.read<PatientProvider>();
    final res = await patientProv.checkAndRecordConsultationGarde(
      idGarde: zone.id,
      userId: user?.id,
      idRole: user?.idRole,
    );

    if (!mounted) return;

    final allowed = res['allowed'] == true;
    final count = int.tryParse(res['count']?.toString() ?? '') ??
        patientProv.gardeConsultationCountToday;
    final maxLimit = int.tryParse(res['maxLimit']?.toString() ?? '') ??
        patientProv.maxDailyGardeConsultations;
    final consulted = (res['consultedIds'] is List)
        ? (res['consultedIds'] as List)
            .map((e) => int.tryParse(e.toString()) ?? 0)
            .where((id) => id > 0)
            .toList()
        : List<int>.from(patientProv.consultedGardeIdsToday);
    final limitReached = res['limitReached'] == true || count >= maxLimit;

    if (!allowed) {
      final msg = res['message']?.toString() ??
          "Vous avez atteint la limite de $maxLimit tableaux de gardes par jour. Vous pouvez uniquement consulter les $maxLimit tableaux de gardes choisis aujourd'hui.";
      setState(() {
        _consultationCount = count;
        _maxLimit = maxLimit;
        _consultedIds = consulted;
        _limitReached = limitReached;
        _limitErrorMessage = msg;
        _loadingTable = false;
      });
      AppToast.showError(msg, context);
      return;
    }

    setState(() {
      _selectedZone = zone;
      _consultationCount = count;
      _maxLimit = maxLimit;
      _consultedIds = consulted;
      _limitReached = limitReached;
      _limitErrorMessage = null;
    });
    await _loadTableau();
  }

  Future<void> _loadZones() async {
    try {
      final res = await _api.post(
        'zone/fetchActiveZone',
        timeout: const Duration(seconds: 20),
      );
      final data = res.data;
      final List<_ZoneOption> list = [];
      if (data is List) {
        for (final e in data) {
          if (e is Map) {
            final id = int.tryParse(e['id']?.toString() ?? '');
            if (id != null) {
              final idGv = int.tryParse(e['id_gouvernorat']?.toString() ?? '');
              list.add(
                _ZoneOption(
                  id,
                  (e['designation'] ?? '').toString().trim(),
                  idGouvernorat: idGv,
                ),
              );
            }
          }
        }
      }
      if (mounted) setState(() => _zones = list);
    } catch (e) {
      debugPrint('fetchActiveZone error: $e');
    } finally {
      if (mounted) setState(() => _loadingZones = false);
    }
  }

  Future<void> _loadTableau() async {
    if (_isPatientUser() && _selectedZone == null) {
      if (mounted) {
        setState(() {
          _entities = [];
          _joursFeries = [];
          _loadingTable = false;
        });
      }
      return;
    }
    setState(() => _loadingTable = true);
    try {
      final res = await _api.post(
        'garde/getTableauGardes',
        data: {'id_garde': _selectedZone?.id},
        timeout: const Duration(seconds: 20),
      );
      final data = res.data;
      List<Map<String, dynamic>> users = [];
      List<Map<String, dynamic>> feries = [];
      if (data is Map) {
        if (data['users'] is List) {
          users = (data['users'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
        if (data['joursFeries'] is List) {
          feries = (data['joursFeries'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList();
        }
      }
      if (mounted) {
        setState(() {
          _entities = users;
          _joursFeries = feries;
        });
      }
    } catch (e) {
      debugPrint('getTableauGardes error: $e');
      if (mounted) {
        setState(() {
          _entities = [];
          _joursFeries = [];
        });
      }
    } finally {
      if (mounted) setState(() => _loadingTable = false);
    }
  }

  Future<void> _handlePrintTableau() async {
    final zone = _selectedZone;
    if (_isPrinting || zone == null || _entities.isEmpty) return;

    final user = context.read<AuthProvider>().currentUser;
    setState(() => _isPrinting = true);
    try {
      await TableauGardePdfService.printOrOpenTableau(
        zoneId: zone.id,
        zoneName: zone.label,
        idGouvernorat: zone.idGouvernorat,
        entities: List<Map<String, dynamic>>.from(_entities),
        joursFeries: List<Map<String, dynamic>>.from(_joursFeries),
        currentUser: user,
      );
    } catch (e) {
      debugPrint('printOrOpenTableau error: $e');
      if (mounted) {
        AppToast.showError('Erreur lors de l\'ouverture du PDF', context);
      }
    } finally {
      if (mounted) {
        setState(() => _isPrinting = false);
      }
    }
  }

  void _onBottomNavTapped(int index) {
    final user = context.read<AuthProvider>().currentUser;
    if (index == 0) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        user?.homeRoute ?? AppRoutes.homePharmacien,
        (r) => false,
      );
    } else if (index == 1) {
      return; // Déjà sur Recherche garde
    } else if (index == 2) {
      Navigator.pushNamed(context, user?.profileRoute ?? AppRoutes.profile);
    } else if (index == 3) {
      showAppLogoutDialog(context);
    }
  }

  Future<void> _call(String tel) async {
    final cleaned = tel.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return;
    final uri = Uri.parse('tel:$cleaned');
    if (await canLaunchUrl(uri)) await launchUrl(uri);
  }

  void _showZoneSelectorModal() {
    if (_loadingZones && _zones.isEmpty) {
      _loadZones();
    }
    final searchCtrl = TextEditingController();
    String currentQuery = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final filtered = currentQuery.isEmpty
              ? _zones
              : _zones
                  .where(
                    (z) => z.label
                        .toLowerCase()
                        .contains(currentQuery.toLowerCase()),
                  )
                  .toList();

          return Container(
            height: MediaQuery.of(context).size.height * 0.75,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: SafeArea(
              top: false,
              bottom: true,
              child: Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _green.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            LucideIcons.mapPin,
                            size: 18,
                            color: _green,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Sélectionner un tableau de garde',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: _navy,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(modalCtx),
                          icon: const Icon(
                            LucideIcons.x,
                            size: 20,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: TextField(
                        controller: searchCtrl,
                        onChanged: (q) {
                          setModalState(() {
                            currentQuery = q.trim();
                          });
                        },
                        decoration: InputDecoration(
                          hintText: 'Rechercher une zone (ex: La Marsa, Manar…)',
                          hintStyle: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF94A3B8),
                          ),
                          prefixIcon: const Icon(
                            LucideIcons.search,
                            size: 18,
                            color: _green,
                          ),
                          suffixIcon: currentQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    LucideIcons.x,
                                    size: 16,
                                    color: Color(0xFF94A3B8),
                                  ),
                                  onPressed: () {
                                    searchCtrl.clear();
                                    setModalState(() => currentQuery = '');
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_selectedZone != null && currentQuery.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 4,
                      ),
                      child: InkWell(
                        onTap: () {
                          setState(() => _selectedZone = null);
                          Navigator.pop(modalCtx);
                          _loadTableau();
                        },
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              Icon(
                                LucideIcons.rotateCcw,
                                size: 16,
                                color: Color(0xFF64748B),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Réinitialiser la sélection',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: _loadingZones && _zones.isEmpty
                        ? const Center(
                            child: CircularProgressIndicator(color: _green),
                          )
                        : filtered.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      LucideIcons.mapPinOff,
                                      size: 38,
                                      color: Color(0xFFCBD5E1),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      currentQuery.isEmpty
                                          ? 'Aucune zone disponible.'
                                          : 'Aucune zone trouvée pour "$currentQuery".',
                                      style: const TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) => const Divider(
                                  height: 1,
                                  color: Color(0xFFF1F5F9),
                                ),
                                itemBuilder: (c, i) {
                                  final item = filtered[i];
                                  final isSelected =
                                      _selectedZone?.id == item.id;
                                  final isPatient = _isPatientUser();
                                  final isAlreadyConsulted =
                                      _consultedIds.contains(item.id);
                                  final isLockedForToday = isPatient &&
                                      _limitReached &&
                                      !isAlreadyConsulted;

                                  return ListTile(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    tileColor: isSelected
                                        ? _green.withValues(alpha: 0.08)
                                        : null,
                                    leading: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? _green.withValues(alpha: 0.16)
                                            : (isLockedForToday
                                                ? const Color(0xFFFEF2F2)
                                                : const Color(0xFFF1F5F9)),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        isLockedForToday
                                            ? LucideIcons.lock
                                            : LucideIcons.mapPin,
                                        color: isSelected
                                            ? _green
                                            : (isLockedForToday
                                                ? const Color(0xFFEF4444)
                                                : const Color(0xFF64748B)),
                                        size: 18,
                                      ),
                                    ),
                                    title: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.label,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: isSelected
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              color: isSelected
                                                  ? _green
                                                  : (isLockedForToday
                                                      ? const Color(0xFF94A3B8)
                                                      : _navy),
                                            ),
                                          ),
                                        ),
                                        if (isPatient && isAlreadyConsulted)
                                          Container(
                                            margin: const EdgeInsets.only(left: 6),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: _green.withValues(alpha: 0.14),
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: const Text(
                                              'Choisi',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: _greenDark,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    trailing: isSelected
                                        ? const Icon(
                                            LucideIcons.check,
                                            color: _green,
                                            size: 18,
                                          )
                                        : Icon(
                                            isLockedForToday
                                                ? LucideIcons.lock
                                                : LucideIcons.chevronRight,
                                            color: isLockedForToday
                                                ? const Color(0xFFF87171)
                                                : const Color(0xFFCBD5E1),
                                            size: 16,
                                          ),
                                    onTap: () {
                                      Navigator.pop(modalCtx);
                                      _handleSelectZone(item);
                                    },
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    return Scaffold(
      backgroundColor: _bgGrey,
      body: RefreshIndicator(
        color: _green,
        onRefresh: () async {
          await Future.wait([_loadZones(), _loadTableau()]);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          child: Column(
            children: [
              // ─── HERO HEADER (Style unifié Apothicare) ───
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  image: DecorationImage(
                    image: AssetImage('assets/images/back-mobile.png'),
                    repeat: ImageRepeat.repeat,
                    opacity: 0.16,
                    scale: 1.5,
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0xD9FFFFFF),
                              Color(0xC4F0F8EB),
                              Color(0x2871A246),
                            ],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        top: topPadding + 14,
                        bottom: 26,
                        left: 18,
                        right: 18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Bouton Retour
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: InkWell(
                              onTap: () {
                                if (Navigator.canPop(context)) {
                                  Navigator.pop(context);
                                } else {
                                  Navigator.pushNamedAndRemoveUntil(
                                    context,
                                    user?.homeRoute ?? AppRoutes.homePharmacien,
                                    (r) => false,
                                  );
                                }
                              },
                              borderRadius: BorderRadius.circular(30),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(30),
                                  border: Border.all(
                                    color: const Color(0xFF70BA8E),
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.04,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.undo2,
                                      size: 15,
                                      color: Color(0xFF22C55E),
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      'Retour',
                                      style: TextStyle(
                                        color: Color(0xFF22C55E),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),

                          // Badge Icône
                          Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [_green, _greenDark],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(18),
                              boxShadow: [
                                BoxShadow(
                                  color: _green.withValues(alpha: 0.40),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: const Center(
                              child: Icon(
                                LucideIcons.search,
                                color: Colors.white,
                                size: 27,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Titre
                          const Text(
                            'Recherche garde',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: _navy,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Consultez les tableaux et pharmacies de garde par zone',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4B6A3A),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: CustomPaint(
                        size: const Size(double.infinity, 22),
                        painter: WavePainter(),
                      ),
                    ),
                  ],
                ),
              ),

              // ─── CONTENU ───
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                child: Column(
                  children: [
                    // ═══ CARTE 1 : SÉLECTEUR DE ZONE ═══
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1E3A8A).withValues(
                              alpha: 0.06,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(LucideIcons.mapPin, size: 16, color: _green),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'SÉLECTIONNER UN TABLEAU DE GARDE',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _navy,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              if (user?.isPatient == true || user?.idRole == 3)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _limitReached
                                        ? const Color(0xFFFEF3C7)
                                        : _green.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _limitReached
                                          ? const Color(0xFFF59E0B)
                                          : _green.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Text(
                                    '$_consultationCount / $_maxLimit aujourd\'hui',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: _limitReached
                                          ? const Color(0xFFB45309)
                                          : _greenDark,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _buildZoneSelector(),
                          if ((user?.isPatient == true || user?.idRole == 3) &&
                              _consultedIds.isNotEmpty &&
                              _zones.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            const Text(
                              'Tableaux consultés aujourd\'hui :',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: _consultedIds.map((cid) {
                                final match = _zones.where((z) => z.id == cid).toList();
                                if (match.isEmpty) return const SizedBox.shrink();
                                final z = match.first;
                                final isCurrent = _selectedZone?.id == z.id;
                                return InkWell(
                                  onTap: () => _handleSelectZone(z),
                                  borderRadius: BorderRadius.circular(16),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isCurrent
                                          ? _green
                                          : _green.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isCurrent
                                            ? _green
                                            : _green.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          LucideIcons.check,
                                          size: 12,
                                          color: isCurrent ? Colors.white : _greenDark,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          z.label,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: isCurrent ? Colors.white : _navy,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          if (_limitErrorMessage != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFFECACA)),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    LucideIcons.circleAlert,
                                    size: 18,
                                    color: Color(0xFFDC2626),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _limitErrorMessage!,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF991B1B),
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ═══ CARTE 2 : TABLEAU DE GARDE & QR CODE ═══
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF1E3A8A).withValues(
                              alpha: 0.06,
                            ),
                            blurRadius: 18,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // En-tête de la carte avec logo Apothicare
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 14,
                            ),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(color: Color(0xFFF1F5F9)),
                              ),
                            ),
                            child: Builder(
                              builder: (context) {
                                final showPrintButton =
                                    user?.isPharmacien == true &&
                                    _selectedZone != null &&
                                    _entities.isNotEmpty &&
                                    !_loadingTable;
                                return Row(
                                  children: [
                                    Image.asset(
                                      'assets/images/logo1.png',
                                      width: 38,
                                      height: 38,
                                      errorBuilder: (_, __, ___) => Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: _green.withValues(alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                          LucideIcons.shieldPlus,
                                          color: _green,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            'Tableau de Garde',
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: _navy,
                                            ),
                                          ),
                                          if (_selectedZone != null)
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    _selectedZone!.label,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: _green,
                                                    ),
                                                  ),
                                                ),
                                                if (showPrintButton) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: _green.withValues(
                                                        alpha: 0.12,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        12,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      '${_entities.length}',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: _greenDark,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (showPrintButton) ...[
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: _isPrinting
                                            ? null
                                            : _handlePrintTableau,
                                        borderRadius: BorderRadius.circular(12),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [
                                                Color(0xFFEF4444),
                                                Color(0xFFDC2626),
                                              ],
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(0xFFDC2626)
                                                    .withValues(alpha: 0.28),
                                                blurRadius: 8,
                                                offset: const Offset(0, 3),
                                              ),
                                            ],
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_isPrinting)
                                                const SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: Colors.white,
                                                  ),
                                                )
                                              else
                                                const Icon(
                                                  LucideIcons.printer,
                                                  color: Colors.white,
                                                  size: 15,
                                                ),
                                              const SizedBox(width: 6),
                                              const Text(
                                                'Imprimer',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ] else if (_entities.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _green.withValues(alpha: 0.12),
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          '${_entities.length}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: _greenDark,
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ),

                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // En-tête des colonnes du tableau
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEEF6E8),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _green.withValues(alpha: 0.22),
                                    ),
                                  ),
                                  child: const Row(
                                    children: [
                                      Expanded(
                                        flex: 5,
                                        child: Text(
                                          'PHARMACIE / ADRESSE',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: _navy,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 4,
                                        child: Text(
                                          'TÉLÉPHONE',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: _navy,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        flex: 4,
                                        child: Text(
                                          'الصيدلية / العنوان',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: _navy,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Lignes ou État Vide
                                if (_loadingTable)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 36),
                                    child: Center(
                                      child: CircularProgressIndicator(
                                        color: _green,
                                      ),
                                    ),
                                  )
                                else if (_entities.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 28,
                                      horizontal: 12,
                                    ),
                                    child: Column(
                                      children: [
                                        Container(
                                          width: 54,
                                          height: 54,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF1F5F9),
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                          ),
                                          child: const Icon(
                                            LucideIcons.calendarSearch,
                                            size: 26,
                                            color: Color(0xFF94A3B8),
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        const Text(
                                          'Aucune donnée disponible',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w700,
                                            color: _navy,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _selectedZone == null
                                              ? 'Sélectionnez un tableau de garde ci-dessus pour afficher les pharmacies.'
                                              : 'Aucune pharmacie trouvée pour cette zone.',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  ..._entities.asMap().entries.map(
                                        (entry) => _buildRow(
                                          entry.value,
                                          isLast:
                                              entry.key == _entities.length - 1,
                                        ),
                                      ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: 1,
        onTap: _onBottomNavTapped,
        secondIcon: LucideIcons.search,
        secondLabel: 'Gardes',
        showSecondBadge: false,
        notifCount: auth.unreadNotifications,
      ),
    );
  }

  Widget _buildZoneSelector() {
    final hasSelection = _selectedZone != null;
    return InkWell(
      onTap: _showZoneSelectorModal,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasSelection
                ? _green.withValues(alpha: 0.45)
                : const Color(0xFFE2E8F0),
            width: hasSelection ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: hasSelection
                    ? _green.withValues(alpha: 0.14)
                    : const Color(0xFFEEF2F6),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                LucideIcons.search,
                size: 16,
                color: hasSelection ? _green : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _selectedZone?.label ??
                    (_loadingZones ? 'Chargement des zones…' : 'Tb de garde'),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: hasSelection ? FontWeight.w700 : FontWeight.w600,
                  color: hasSelection ? _navy : const Color(0xFF94A3B8),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (hasSelection)
              GestureDetector(
                onTap: () {
                  setState(() => _selectedZone = null);
                  _loadTableau();
                },
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    LucideIcons.x,
                    size: 17,
                    color: Colors.grey.shade500,
                  ),
                ),
              ),
            const Icon(LucideIcons.chevronDown, size: 18, color: _green),
          ],
        ),
      ),
    );
  }

  String _formatPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^\d{8}$').hasMatch(digits)) {
      return '${digits.substring(0, 2)} ${digits.substring(2, 5)} ${digits.substring(5, 8)}';
    }
    return raw.trim();
  }

  Widget _buildRow(Map<String, dynamic> e, {bool isLast = false}) {
    final nom = (e['nom'] ?? '').toString().toUpperCase();
    final adresse = (e['adresse'] ?? '').toString();
    final tel = (e['tel'] ?? '').toString();
    final formattedTel = _formatPhone(tel);
    final nomAr = (e['nom_ar'] ?? '').toString();
    final adresseAr = (e['adresse_ar'] ?? '').toString();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Colonne FR
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nom,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                  ),
                ),
                if (adresse.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    adresse,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),

          // Colonne Téléphone (toujours sur une seule ligne)
          Expanded(
            flex: 4,
            child: Center(
              child: formattedTel.isEmpty
                  ? const Text(
                      '-',
                      style: TextStyle(color: Color(0xFF94A3B8)),
                    )
                  : InkWell(
                      onTap: () => _call(tel),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFFBFDBFE),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.phone,
                                size: 12,
                                color: Color(0xFF2563EB),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                formattedTel,
                                maxLines: 1,
                                softWrap: false,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF2563EB),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 6),

          // Colonne AR
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  nomAr,
                  textAlign: TextAlign.right,
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _navy,
                  ),
                ),
                if (adresseAr.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    adresseAr,
                    textAlign: TextAlign.right,
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
