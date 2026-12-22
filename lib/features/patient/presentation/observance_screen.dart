import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/patient_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/services/treatment_alarm_service.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import 'widgets/medicament_education_sheet.dart';
import '../../../shared/widgets/wave_clipper.dart';

class ObservanceScreen extends StatefulWidget {
  const ObservanceScreen({super.key});

  @override
  State<ObservanceScreen> createState() => _ObservanceScreenState();
}

class _ObservanceScreenState extends State<ObservanceScreen> {
  final TextEditingController _searchController = TextEditingController();
  Map<String, dynamic>? _searchedPatient;
  List<dynamic> _patientMedicaments = [];
  bool _isSearching = false;
  bool _notFound = false;
  bool _isLoadingMedicaments = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshSelfTreatmentsIfNeeded();
    });
  }

  Future<void> _refreshSelfTreatmentsIfNeeded() async {
    if (!mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    final isPharmacist = user != null &&
        (user.isPharmacien == true ||
            user.isJeunePharmacie == true ||
            (user.idRole != null && user.idRole != 3));
    if (!isPharmacist) {
      await context.read<PatientProvider>().fetchMedicamentsByPatient(
            user?.id,
            forceRefresh: true,
          );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isSearching = true;
      _notFound = false;
      _searchedPatient = null;
      _patientMedicaments = [];
    });

    final patientProvider = context.read<PatientProvider>();
    final patient = await patientProvider.getFichePatient(query);

    if (!mounted) return;

    if (patient == null) {
      setState(() {
        _isSearching = false;
        _notFound = true;
      });
    } else {
      setState(() {
        _isSearching = false;
        _notFound = false;
        _searchedPatient = patient;
        _isLoadingMedicaments = true;
      });

      // Fetch patient medications
      final patientId = patient['id'];
      await patientProvider.fetchMedicamentsByPatient(patientId, forceRefresh: true);

      if (mounted) {
        setState(() {
          _patientMedicaments = patientProvider.medicaments;
          _isLoadingMedicaments = false;
        });
      }
    }
  }

  void _handleClear() {
    setState(() {
      _searchController.clear();
      _searchedPatient = null;
      _patientMedicaments = [];
      _notFound = false;
    });
  }

  void _onBottomNavTapped(int index) {
    final user = context.read<AuthProvider>().currentUser;
    if (index == 0) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        user?.homeRoute ?? AppRoutes.homePatient,
        (r) => false,
      );
    } else if (index == 1) {
      Navigator.pushNamed(context, AppRoutes.actualites);
    } else if (index == 2) {
      Navigator.pushNamed(context, user?.profileRoute ?? AppRoutes.profile);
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
    final user = auth.currentUser;
    final topPadding = MediaQuery.of(context).padding.top;
    final isPharmacist = user != null &&
        (user.isPharmacien == true ||
            user.isJeunePharmacie == true ||
            (user.idRole != null && user.idRole != 3));

    return Scaffold(
      backgroundColor: const Color(0xFFF0F4F8),
      body: RefreshIndicator(
        color: AppColors.primaryGreen,
        onRefresh: () async {
          if (isPharmacist) {
            if (_searchedPatient != null) {
              await _handleSearch();
            }
          } else {
            await _refreshSelfTreatmentsIfNeeded();
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
  // Section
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
                    padding: EdgeInsets.only(top: topPadding + 14, bottom: 26, left: 18, right: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Back Button
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: InkWell(
                            onTap: () => Navigator.pop(context),
                            borderRadius: BorderRadius.circular(30),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(30),
                                border: Border.all(color: const Color(0xFF70BA8E), width: 1.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.undo2, size: 15, color: Color(0xFF22C55E)),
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

                        // Icon in green container
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF71A246), Color(0xFF558332)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF71A246).withValues(alpha: 0.40),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Icon(LucideIcons.briefcaseMedical, color: Colors.white, size: 28),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Title
                        const Text(
                          'Observance',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF163820),
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isPharmacist
                              ? 'Consultez et gérez l\'observance de vos patients'
                              : 'Suivez vos traitements et votre observance quotidienne',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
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

            // ─── MAIN CONTENT ───
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
              child: Column(
                children: [
                  if (isPharmacist) ...[
                    // ─── PHARMACIST SEARCH CARD ───
                    _buildSearchPatientCard(),

                    // ─── PATIENT DETAILS CARD ───
                    if (_searchedPatient != null) ...[
                      const SizedBox(height: 16),
                      _buildPatientDetailsCard(),
                      const SizedBox(height: 16),
                      _buildPatientMedicamentsCard(),
                    ],
                  ] else ...[
                    // ─── PATIENT OWN TREATMENTS VIEW ───
                    _buildPatientSelfTreatmentsView(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: 0,
        notifCount: auth.unreadNotifications,
        onTap: _onBottomNavTapped,
      ),
    );
  }

  // ─── SEARCH PATIENT CARD ───
  Widget _buildSearchPatientCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'INSÉRER L\'IDENTIFIANT POUR AFFICHER LE DP',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF163820),
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 14),

          // Search Field
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _notFound ? const Color(0xFFEF4444) : const Color(0xFFE5E7EB),
                width: 1.5,
              ),
            ),
            child: TextField(
              controller: _searchController,
              keyboardType: TextInputType.text,
              onSubmitted: (_) => _handleSearch(),
              decoration: InputDecoration(
                hintText: 'Ex: 31051999812',
                hintStyle: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 14),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                border: InputBorder.none,
                isDense: true,
                prefixIcon: const Icon(LucideIcons.search, size: 18, color: Color(0xFF9CA3AF)),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(LucideIcons.x, size: 18, color: Color(0xFF9CA3AF)),
                        onPressed: _handleClear,
                      )
                    : null,
              ),
              onChanged: (v) => setState(() {}),
            ),
          ),
          const SizedBox(height: 14),

          // Rechercher Button
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton(
              onPressed: _isSearching ? null : _handleSearch,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF71A246),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _isSearching
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                    )
                  : const Text(
                      'Rechercher',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
            ),
          ),

          if (_notFound) ...[
            const SizedBox(height: 12),
            const Center(
              child: Text(
                'Aucun patient trouvé avec ce numéro.',
                style: TextStyle(
                  color: Color(0xFFEF4444),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─── PATIENT DETAILS CARD ───
  Widget _buildPatientDetailsCard() {
    final patient = _searchedPatient!;
    final name = patient['nom']?.toString() ?? 'Patient';
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'P';
    final birthDate = patient['date_naissance']?.toString() ?? '-';
    final identifiant = patient['cin']?.toString() ?? patient['identifiant']?.toString() ?? '-';
    final allergie = patient['allergie']?.toString() ?? 'Aucune';
    final adresse = patient['adresse']?.toString() ?? '-';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Patient Header: Avatar + Nom
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF71A246), Color(0xFF3A5A22)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF163820),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Dossier Patient (DP)',
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          const SizedBox(height: 16),

          // Info Grid
          Row(
            children: [
              Expanded(child: _buildInfoItem('DATE DE NAISSANCE', birthDate)),
              const SizedBox(width: 12),
              Expanded(child: _buildInfoItem('CIN / IDENTIFIANT', identifiant)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _buildInfoItem('ALLERGIE', allergie, isAlert: allergie != 'Aucune' && allergie != '-')),
              const SizedBox(width: 12),
              Expanded(child: _buildInfoItem('ADRESSE', adresse)),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(duration: 300.ms).slideY(begin: 0.05, end: 0);
  }

  Widget _buildInfoItem(String label, String value, {bool isAlert = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF3F4F6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF6B7280),
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: isAlert ? const Color(0xFFEF4444) : const Color(0xFF163820),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  String _sanitizeText(String text) {
    return text
        .replaceAll('æg', 'µg')
        .replaceAll('G,l.', 'Gél.')
        .replaceAll('Comp.S,c.', 'Comp. Séc.')
        .replaceAll('Comp.Enr.', 'Comp. Enr.')
        .replaceAll('Gastro-r,sist.', 'Gastro-résist.')
        .replaceAll('r,sist.', 'résist.')
        .replaceAll(',sist.', 'ésist.');
  }

  // Section
  Widget _buildPatientMedicamentsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
  // Section
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Médicaments du patient',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF163820),
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_patientMedicaments.length} traitement${_patientMedicaments.length > 1 ? 's' : ''} enregistré${_patientMedicaments.length > 1 ? 's' : ''}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: const Color(0xFF71A246),
                borderRadius: BorderRadius.circular(30),
                elevation: 0,
                child: InkWell(
                  onTap: () async {
                    if (_searchedPatient != null) {
                      final patientId = _searchedPatient!['id'] ??
                          _searchedPatient!['id_patient'] ??
                          _searchedPatient!['patientId'];
                      await Navigator.pushNamed(
                        context,
                        AppRoutes.ajouterDispensation,
                        arguments: {
                          'patient': _searchedPatient,
                          'patientId': patientId,
                        },
                      );
                      if (!mounted) return;
                      setState(() => _isLoadingMedicaments = true);
                      final patientProvider = context.read<PatientProvider>();
                      await patientProvider.fetchMedicamentsByPatient(
                        patientId,
                        forceRefresh: true,
                      );
                      if (mounted) {
                        setState(() {
                          _patientMedicaments = patientProvider.medicaments;
                          _isLoadingMedicaments = false;
                        });
                      }
                    }
                  },
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF71A246).withValues(alpha: 0.28),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.plus, size: 14, color: Colors.white),
                        SizedBox(width: 5),
                        Text(
                          'Nouvelle dispensation',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          if (_isLoadingMedicaments)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF71A246), strokeWidth: 3),
              ),
            )
          else if (_patientMedicaments.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFF3F4F6)),
              ),
              child: const Column(
                children: [
                  Icon(LucideIcons.pill, size: 36, color: Color(0xFFCBD5E1)),
                  SizedBox(height: 10),
                  Text(
                    'Aucun médicament enregistré',
                    style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF64748B), fontSize: 13.5),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Cliquez sur "Nouvelle dispensation" pour en ajouter.',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _patientMedicaments.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) {
                final item = _patientMedicaments[i];
                final medicament = item['medicaments'] is Map ? item['medicaments'] as Map<String, dynamic> : {};
                final rawProduit = medicament['produit']?.toString() ?? item['produit']?.toString() ?? 'Médicament';
                final produit = _sanitizeText(rawProduit);
                final posologie = item['posologie']?.toString() ?? '-';
                final duree = item['duree']?.toString() ?? '-';
                final dateDebut = item['date_debut']?.toString() ?? '-';
                final dateFin = item['date_fin']?.toString() ?? '-';
                final reste = PatientProvider.calculerReste(item['date_debut']?.toString(), item['duree']);
                final bool isEnCours = reste is int && reste > 0;

                return Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isEnCours ? const Color(0xFF86EFAC) : const Color(0xFFF1F5F9),
                      width: isEnCours ? 1.2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Ligne 1 : Nom du produit + Badge statut
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              produit,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF163820),
                                height: 1.25,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (isEnCours)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCFCE7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFF86EFAC), width: 0.8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF16A34A),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$reste j restants',
                                    style: const TextStyle(
                                      color: Color(0xFF15803D),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Terminé',
                                style: TextStyle(
                                  color: Color(0xFF64748B),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Ligne 2 : Badges Posologie & Durée (Wrap pour flexibilité sans overflow)
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (posologie != '-' && posologie.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF71A246).withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.clock, size: 12, color: Color(0xFF5D8A38)),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Posologie: $posologie',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF2E6028),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (duree != '-' && duree.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE2E8F0).withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '$duree jours',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ),
                        ],
                      ),

  // Section
                      if ((dateDebut != '-' && dateDebut.isNotEmpty) || (dateFin != '-' && dateFin.isNotEmpty)) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(LucideIcons.calendar, size: 12, color: Color(0xFF94A3B8)),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                (dateDebut != '-' && dateFin != '-')
                                    ? 'Du $dateDebut au $dateFin'
                                    : dateDebut != '-'
                                        ? 'Début: $dateDebut'
                                        : 'Fin: $dateFin',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w500,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    ).animate().fadeIn(duration: 350.ms, delay: 100.ms).slideY(begin: 0.05, end: 0);
  }

  // ─── PATIENT SELF TREATMENTS VIEW ───
  Widget _buildPatientSelfTreatmentsView() {
    final patient = context.watch<PatientProvider>();
    final activeList = patient.activeMedicaments;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E3A8A).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Mes Traitements Actifs',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFF163820),
            ),
          ),
          const SizedBox(height: 14),

          if (patient.isLoadingMedicaments)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(
                child: CircularProgressIndicator(color: Color(0xFF71A246), strokeWidth: 3),
              ),
            )
          else if (activeList.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'Aucun traitement actif en cours.',
                  style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: activeList.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, i) => _buildPatientTreatmentTile(activeList[i], isActif: true),
            ),
        ],
      ),
    );
  }

  Future<void> _openTreatmentAlarmSheet(Map<String, dynamic> item) async {
    final patientProvider = context.read<PatientProvider>();
    final auth = context.read<AuthProvider>();
    final userId = auth.currentUser?.id;

    final medicament = item['medicaments'] is Map
        ? Map<String, dynamic>.from(item['medicaments'] as Map)
        : <String, dynamic>{};
    final produit = _sanitizeText(
      medicament['produit']?.toString() ?? item['produit']?.toString() ?? 'Médicament',
    );
    final posologie = item['posologie']?.toString() ?? '-';

    final currentConfig = TreatmentAlarmService.getAlarmConfigForTreatment(
      item,
      userId: userId,
    );
    bool alarmEnabled = currentConfig.enabled;
    List<String> alarmTimes = List<String>.from(currentConfig.times);
    bool isSaving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          Future<void> pickTime({int? editIndex}) async {
            int selectedHour = 8;
            int selectedMinute = 0;
            if (editIndex != null && editIndex < alarmTimes.length) {
              final parts = alarmTimes[editIndex].split(':');
              if (parts.length == 2) {
                selectedHour = (int.tryParse(parts[0]) ?? 8).clamp(0, 23);
                selectedMinute = (int.tryParse(parts[1]) ?? 0).clamp(0, 59);
              }
            }

            final hourCtrl = FixedExtentScrollController(initialItem: selectedHour);
            final minCtrl = FixedExtentScrollController(initialItem: selectedMinute);

            final picked = await showDialog<TimeOfDay>(
              context: context,
              builder: (dlgCtx) => StatefulBuilder(
                builder: (dCtx, setDlgState) => Dialog(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Choisir l\'heure',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF163820),
                          ),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 170,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 78,
                                child: ListWheelScrollView.useDelegate(
                                  controller: hourCtrl,
                                  itemExtent: 42,
                                  perspective: 0.003,
                                  physics: const FixedExtentScrollPhysics(),
                                  onSelectedItemChanged: (idx) =>
                                      setDlgState(() => selectedHour = idx),
                                  childDelegate: ListWheelChildBuilderDelegate(
                                    childCount: 24,
                                    builder: (_, idx) {
                                      final active = idx == selectedHour;
                                      return Center(
                                        child: Text(
                                          idx.toString().padLeft(2, '0'),
                                          style: TextStyle(
                                            fontSize: active ? 24 : 17,
                                            fontWeight: active
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: active
                                                ? const Color(0xFF163820)
                                                : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              const Text(
                                ':',
                                style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF71A246),
                                ),
                              ),
                              SizedBox(
                                width: 78,
                                child: ListWheelScrollView.useDelegate(
                                  controller: minCtrl,
                                  itemExtent: 42,
                                  perspective: 0.003,
                                  physics: const FixedExtentScrollPhysics(),
                                  onSelectedItemChanged: (idx) =>
                                      setDlgState(() => selectedMinute = idx),
                                  childDelegate: ListWheelChildBuilderDelegate(
                                    childCount: 60,
                                    builder: (_, idx) {
                                      final active = idx == selectedMinute;
                                      return Center(
                                        child: Text(
                                          idx.toString().padLeft(2, '0'),
                                          style: TextStyle(
                                            fontSize: active ? 24 : 17,
                                            fontWeight: active
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: active
                                                ? const Color(0xFF163820)
                                                : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextButton(
                                onPressed: () => Navigator.pop(dlgCtx),
                                child: const Text(
                                  'Annuler',
                                  style: TextStyle(
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => Navigator.pop(
                                  dlgCtx,
                                  TimeOfDay(
                                    hour: selectedHour,
                                    minute: selectedMinute,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF71A246),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'Valider',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            hourCtrl.dispose();
            minCtrl.dispose();
            if (picked == null) return;
            final formatted =
                '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
            setSheetState(() {
              if (editIndex != null && editIndex < alarmTimes.length) {
                alarmTimes[editIndex] = formatted;
              } else if (!alarmTimes.contains(formatted)) {
                alarmTimes.add(formatted);
              }
              alarmTimes = TreatmentAlarmService.parseTimes(alarmTimes);
            });
          }

          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              MediaQuery.of(ctx).padding.bottom + 18,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        LucideIcons.bellRing,
                        color: Color(0xFF15803D),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Alarme Apothicare',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF163820),
                            ),
                          ),
                          Text(
                            '$produit • Posologie: $posologie',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: alarmEnabled,
                      activeColor: const Color(0xFF71A246),
                      onChanged: (v) => setSheetState(() => alarmEnabled = v),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Heures de rappel personnalisées',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF163820),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (int i = 0; i < alarmTimes.length; i++)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: alarmEnabled
                              ? const Color(0xFFF0FDF4)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: alarmEnabled
                                ? const Color(0xFF71A246)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => pickTime(editIndex: i),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    LucideIcons.alarmClock,
                                    size: 14,
                                    color: alarmEnabled
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    alarmTimes[i],
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: alarmEnabled
                                          ? const Color(0xFF163820)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (alarmTimes.length > 1) ...[
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: () => setSheetState(() => alarmTimes.removeAt(i)),
                                child: const Icon(
                                  LucideIcons.x,
                                  size: 14,
                                  color: Color(0xFFEF4444),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    InkWell(
                      onTap: () => pickTime(),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF93C5FD)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.plus, size: 14, color: Color(0xFF1D4ED8)),
                            SizedBox(width: 4),
                            Text(
                              'Ajouter une heure',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final sampleTime =
                              alarmTimes.isNotEmpty ? alarmTimes.first : '08:00';
                          await TreatmentAlarmService.showTestAlarm(
                            item: item,
                            timeStr: sampleTime,
                          );
                        },
                        icon: const Icon(LucideIcons.volume2, size: 16),
                        label: const Text(
                          'Tester l\'alarme',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF163820),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isSaving
                            ? null
                            : () async {
                                setSheetState(() => isSaving = true);
                                await TreatmentAlarmService.saveAlarmConfigForTreatment(
                                  item: item,
                                  enabled: alarmEnabled,
                                  times: alarmTimes,
                                  allMedicaments: patientProvider.medicaments,
                                  userId: userId,
                                );
                                if (item['id'] != null) {
                                  patientProvider.updateMedicamentTimes(
                                    id: item['id'],
                                    times: alarmTimes,
                                  );
                                }
                                if (!sheetCtx.mounted) return;
                                Navigator.pop(sheetCtx);
                                if (mounted) {
                                  setState(() {});
                                  AppToast.showSuccess(
                                    alarmEnabled
                                        ? 'Alarme Apothicare enregistrée !'
                                        : 'Alarme désactivée pour ce traitement',
                                    context,
                                  );
                                }
                              },
                        icon: isSaving
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(LucideIcons.check, size: 16),
                        label: const Text(
                          'Enregistrer',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF71A246),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPatientTreatmentTile(dynamic rawItem, {required bool isActif}) {
    final item = rawItem is Map ? Map<String, dynamic>.from(rawItem) : <String, dynamic>{};
    final medicament = item['medicaments'] is Map ? item['medicaments'] as Map<String, dynamic> : {};
    final rawProduit = medicament['produit']?.toString() ?? item['produit']?.toString() ?? 'Médicament';
    final produit = _sanitizeText(rawProduit);
    final posologie = item['posologie']?.toString() ?? '-';
    final duree = item['duree']?.toString() ?? '-';
    final dateDebut = item['date_debut']?.toString();
    final dateFin = item['date_fin']?.toString();
    final reste = PatientProvider.calculerReste(dateDebut, item['duree'], dateFin);
    final alarmConfig = TreatmentAlarmService.getAlarmConfigForTreatment(item);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => showMedicamentEducationSheet(context, item),
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isActif ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    LucideIcons.pill,
                    color: isActif ? const Color(0xFF15803D) : const Color(0xFF64748B),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        produit,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: Color(0xFF163820),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Posologie: $posologie (${duree}j)',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                      if (dateDebut != null && dateDebut.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Du $dateDebut${dateFin != null && dateFin.isNotEmpty ? ' → $dateFin' : ''}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isActif ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isActif ? '$reste j' : 'Terminé',
                    style: TextStyle(
                      color: isActif ? const Color(0xFF15803D) : const Color(0xFF991B1B),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (isActif) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => _openTreatmentAlarmSheet(item),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: alarmConfig.enabled
                      ? const Color(0xFFF0FDF4)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: alarmConfig.enabled
                        ? const Color(0xFF86EFAC)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      alarmConfig.enabled ? LucideIcons.bellRing : LucideIcons.bellOff,
                      size: 14,
                      color: alarmConfig.enabled
                          ? const Color(0xFF15803D)
                          : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        alarmConfig.enabled
                            ? 'Alarme : ${alarmConfig.times.join(' • ')}'
                            : 'Alarme désactivée',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: alarmConfig.enabled
                              ? const Color(0xFF15803D)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    const Text(
                      'Personnaliser',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF71A246),
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: 14,
                      color: Color(0xFF71A246),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
