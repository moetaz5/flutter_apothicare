import '../../home_jeune/presentation/home_jeune_screen.dart';
import '../../actualites/presentation/actualite_detail_screen.dart';
import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/call_service.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/models/actualite_model.dart';
import '../../../core/providers/actualite_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/garde_provider.dart';
import '../../../core/providers/messagerie_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/services/calendar_sync_service.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_logout_dialog.dart';
import '../../../shared/widgets/language_switcher_button.dart';
import '../../../shared/widgets/rotating_glowing_avatar.dart';

class HomePharmacienScreen extends StatefulWidget {
  const HomePharmacienScreen({super.key});

  @override
  State<HomePharmacienScreen> createState() => _HomePharmacienScreenState();
}

class _HomePharmacienScreenState extends State<HomePharmacienScreen> {
  final ScrollController _scrollController = ScrollController();
  int _currentTabIndex = 0;
  bool _isOfficineDialogShowing = false;
  static String? _shownOfficinePopupKey;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    if (auth.currentUser?.isJeunePharmacie == true ||
        auth.currentUser?.idRole == 7 ||
        auth.currentUser?.idRole == 8) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.pushReplacementNamed(context, AppRoutes.homeJeune);
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      auth.fetchUnreadNotifications();
      auth.fetchCurrentUserProfile();
      AppUpdateService.checkForUpdate(context);
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) {
          CallService.instance.ensureCallPermissionsReady(
            promptFullScreenIfMissing: true,
            context: context,
          );
        }
      });
      _checkAndShowOfficineActualitePopup();
      
      final currentUserId = auth.currentUser?.id;
      if (currentUserId != null) {
        final messagerie = context.read<MessagerieProvider>();
        messagerie.startGlobalPolling(currentUserId);
        messagerie.preWarmUsers(
          userId: currentUserId,
          idGouvernorat: auth.currentUser?.idGouvernorat,
        );
      }

      // Synchronisation automatique des gardes du pharmacien avec Google Calendar / Agenda du téléphone
      CalendarSyncService.autoSyncForPharmacien(
        user: auth.currentUser,
        gardeProvider: context.read<GardeProvider>(),
      );
    });
  }

  Future<void> _checkAndShowOfficineActualitePopup() async {
    if (_isOfficineDialogShowing || !mounted) return;
    try {
      final actualiteProvider = context.read<ActualiteProvider>();
      await actualiteProvider.fetchActualites(forceRefresh: true);
      if (!mounted) return;

      final latestOfficine = actualiteProvider.getLatestRecentOfficineActualite(maxDays: 7);
      if (latestOfficine == null || latestOfficine.id == null) return;

      final userId = context.read<AuthProvider>().currentUser?.id ?? 0;
      final actualiteId = latestOfficine.id!;
      final popupKey = '${userId}_$actualiteId';
      if (_shownOfficinePopupKey == popupKey ||
          StorageService.hasSeenOfficineActualitePopup(userId, actualiteId)) {
        return;
      }
      _shownOfficinePopupKey = popupKey;
      await StorageService.markOfficineActualitePopupSeen(userId, actualiteId);
      if (!mounted) return;

      final themeName = actualiteProvider.getThemeName(latestOfficine);
      final timeAgo = actualiteProvider.formatTimeAgo(latestOfficine.createdAt);
      _showOfficineActualiteDialog(latestOfficine, themeName, timeAgo);
    } catch (_) {}
  }

  void _showOfficineActualiteDialog(
    ActualiteModel act,
    String themeName,
    String timeAgo,
  ) {
    if (_isOfficineDialogShowing || !mounted) return;
    _isOfficineDialogShowing = true;

    final imageFile = act.image?.trim() ?? '';
    final hasImage = imageFile.isNotEmpty && !imageFile.toLowerCase().endsWith('.pdf');
    final imageUrl = hasImage
        ? (imageFile.startsWith('http')
            ? imageFile
            : '${AppConstants.backBaseUrl}uploads/$imageFile')
        : '';

    showDialog(
      context: context,
      barrierDismissible: true,
      useRootNavigator: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.20),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ─── HEADER BAR WITH BADGE & CLOSE (X) BUTTON ───
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF71A246), Color(0xFF5D8A38)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(
                        LucideIcons.newspaper,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Nouvelle actualité',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.forestGreen,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.primaryGreen.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  themeName.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.primaryGreenDark,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(LucideIcons.clock, size: 11.5, color: Color(0xFF9CA3AF)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  timeAgo,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Bouton X pour fermer la popup
                    InkWell(
                      onTap: () => Navigator.pop(ctx),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          LucideIcons.x,
                          size: 18,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ─── MEDIA PREVIEW (IF AVAILABLE) ───
              if (hasImage)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      height: 165,
                      width: double.infinity,
                      child: CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          color: const Color(0xFFE9EDF4),
                          child: const Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primaryGreen,
                              ),
                            ),
                          ),
                        ),
                        errorWidget: (_, __, ___) => Container(
                          color: const Color(0xFFE9EDF4),
                          child: const Center(
                            child: Icon(
                              LucideIcons.newspaper,
                              size: 32,
                              color: Color(0xFF9CA3AF),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // ─── TITLE & DESCRIPTION ───
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      act.titre ?? '',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1F2937),
                        height: 1.35,
                      ),
                    ),
                    if ((act.description ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        act.description!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF6B7280),
                          height: 1.45,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),

                    // ─── BOUTON NAVIGATION VERS L'ACTUALITÉ ───
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ActualiteDetailScreen(
                                actualite: act,
                                themeName: themeName,
                              ),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Voir l\'actualité',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(width: 8),
                            Icon(LucideIcons.arrowRight, size: 17, color: Colors.white),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ).animate().fadeIn(duration: 250.ms).scale(begin: const Offset(0.95, 0.95)),
      ),
    ).then((_) {
      _isOfficineDialogShowing = false;
    });
  }

  void _onBottomNavTapped(int index) {
    if (index == 0) {
      setState(() => _currentTabIndex = 0);
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    if (index == _currentTabIndex) return;
    if (index == 1) {
      // Espace pharmacien : 2e onglet = Recherche garde (Actualités via la cloche)
      Navigator.pushNamed(context, AppRoutes.rechercheGarde);
    } else if (index == 2) {
      final u = context.read<AuthProvider>().currentUser;
      Navigator.pushNamed(context, u?.profileRoute ?? AppRoutes.profile);
    } else if (index == 3) {
      _showLogoutDialog();
    }
  }

  void _showLogoutDialog() {
    showAppLogoutDialog(context);
  }

  void _showPhotoOptionsModal() {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    if (user == null) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const Text(
                'Photo de profil',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.forestGreen,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Prenez une photo ou choisissez-en une dans votre galerie',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildPhotoActionBtn(
                    icon: LucideIcons.camera,
                    label: 'Appareil photo',
                    color: AppColors.primaryGreen,
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAndUploadImage(ImageSource.camera);
                    },
                  ),
                  _buildPhotoActionBtn(
                    icon: LucideIcons.image,
                    label: 'Galerie',
                    color: const Color(0xFF2F8F4F),
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickAndUploadImage(ImageSource.gallery);
                    },
                  ),
                  if (user.photo != null && user.photo!.isNotEmpty)
                    _buildPhotoActionBtn(
                      icon: LucideIcons.trash2,
                      label: 'Supprimer',
                      color: AppColors.error,
                      onTap: () {
                        Navigator.pop(ctx);
                        _deleteProfilePhoto();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoActionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndUploadImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: source,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 85,
      );

      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      final base64String = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final user = auth.currentUser;
      if (user == null) return;

      final success = await auth.updateProfile(
        nom: user.nom ?? '',
        login: user.login ?? '',
        tel: user.tel,
        photoProfil: base64String,
      );

      if (!mounted) return;
      if (success) {
        AppToast.showSuccess('Photo de profil mise à jour avec succès !');
      } else {
        AppToast.showError(auth.errorMessage ?? 'Erreur lors de la mise à jour');
      }
    } catch (e) {
      if (mounted) {
        AppToast.showError('Erreur: $e', context);
      }
    }
  }

  Future<void> _deleteProfilePhoto() async {
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    if (user == null) return;

    final success = await auth.updateProfile(
      nom: user.nom ?? '',
      login: user.login ?? '',
      tel: user.tel,
      photoProfil: '',
    );

    if (!mounted) return;
    if (success) {
      AppToast.showSuccess('Photo de profil supprimée avec succès.', context);
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Bonjour';
    if (hour >= 12 && hour < 18) return 'Bon après-midi';
    return 'Bonsoir';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    if (user?.isJeunePharmacie == true || user?.idRole == 7 || user?.idRole == 8) {
      return const HomeJeuneScreen();
    }
    final displayName = user?.displayName ?? 'Espace Pharmacien';

    // Limite l'agrandissement de police système (sinon titres tronqués / cartes qui débordent)
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: MediaQuery.of(context).textScaler.clamp(maxScaleFactor: 1.1),
      ),
      child: _buildScaffold(context, auth, user, displayName),
    );
  }

  Widget _buildScaffold(BuildContext context, AuthProvider auth, dynamic user, String displayName) {
    final unreadMessagesBadge = context.select<MessagerieProvider, int>(
      (m) => m.hasLoadedUnreadCounts
          ? m.totalUnreadCount
          : (m.totalUnreadCount > 0 ? m.totalUnreadCount : auth.unreadMessages),
    );
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7F2),
      body: Stack(
        children: [
          // ─── AMBIENT BACKGROUND GLOWING ORBS ───
          Positioned(
            top: -80,
            right: -60,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.primaryGreen.withValues(alpha: 0.20),
                    AppColors.primaryGreen.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 240,
            left: -100,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF3B82F6).withValues(alpha: 0.08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.only(bottom: 12),
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ─── UNIFIED SLEEK HEADER BAR ───
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                    child: Row(
                      children: [
                        // User info with glowing avatar (Expanded to prevent overflow)
                        Expanded(
                          child: InkWell(
                            onTap: () => Navigator.pushNamed(context, AppRoutes.profile),
                            borderRadius: BorderRadius.circular(30),
                            child: Row(
                              children: [
                                RotatingGlowingAvatar(
                                  user: user,
                                  size: 48,
                                  showCameraBadge: true,
                                  onTap: () => Navigator.pushNamed(context, AppRoutes.profile),
                                  onCameraTap: _showPhotoOptionsModal,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${_getGreeting()} 👋',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.primaryGreenDark,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 18.5,
                                          fontWeight: FontWeight.w900,
                                          color: AppColors.forestGreen,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ).animate().fadeIn(duration: 350.ms).slideX(begin: -0.1),

                        const SizedBox(width: 8),

                        // Header Actions (Language, Quick Scan & Notifications)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const LanguageSwitcherButton(compact: true),
                            const SizedBox(width: 6),
                            _buildHeaderActionButton(
                              icon: LucideIcons.scanLine,
                              label: 'Scan',
                              onTap: () => Navigator.pushNamed(context, AppRoutes.qrScanner),
                            ),
                            const SizedBox(width: 6),
                            _buildHeaderActionButton(
                              icon: LucideIcons.bell,
                              badgeCount: auth.unreadNotifications,
                              onTap: () => Navigator.pushNamed(context, AppRoutes.actualites),
                            ),
                          ],
                        ).animate().fadeIn(duration: 350.ms).slideX(begin: 0.1),
                      ],
                    ),
                  ),

                  // ─── HERO FEATURE CARD: PHARMACIES & CALENDRIER ───
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                    child: _buildHeroPharmaciesCard(
                      onTap: () => Navigator.pushNamed(context, AppRoutes.gardesMap),
                    ).animate().fadeIn(delay: 150.ms, duration: 400.ms).scale(begin: const Offset(0.97, 0.97)),
                  ),
                  const SizedBox(height: 10),

                  // ─── 6 MODERN CARDS WITH GLOSSY SQUIRCLES ───
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: GridView.count( padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: 2,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 14,
                      childAspectRatio: 1.0,
                      children: [
                        _buildMenuCard(
                          icon: LucideIcons.calendarSearch,
                          label: 'Calendrier de gardes',
                          delayMs: 200,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.calendarGardes),
                        ),
                        _buildMenuCard(
                          icon: LucideIcons.messageCircle,
                          label: 'Notifications messagerie',
                          badgeCount: unreadMessagesBadge,
                          delayMs: 250,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.messagerie),
                        ),
                        _buildMenuCard(
                          icon: LucideIcons.search,
                          label: 'Recherche de médicaments',
                          delayMs: 300,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.medicaments),
                        ),
                        _buildMenuCard(
                          icon: LucideIcons.check,
                          label: 'Observance',
                          delayMs: 350,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.observance),
                        ),
                        _buildMenuCard(
                          icon: LucideIcons.clipboardList,
                          label: 'Procédure CNOPT',
                          delayMs: 400,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.procedures),
                        ),
                        _buildMenuCard(
                          icon: LucideIcons.calendar,
                          label: 'Demande congés',
                          delayMs: 450,
                          onTap: () => Navigator.pushNamed(context, AppRoutes.conges),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ─── QUICK BANNER: IBN JEZZAR AI ASSISTANT ───
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _buildAIBannerCard(
                      onTap: () => Navigator.pushNamed(context, AppRoutes.chatbot),
                    ).animate().fadeIn(delay: 500.ms, duration: 400.ms),
                  ),
                  const SizedBox(height: 0),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: _currentTabIndex,
        notifCount: auth.unreadNotifications,
        onTap: _onBottomNavTapped,
        secondIcon: LucideIcons.search,
        secondLabel: 'Gardes',
        showSecondBadge: false,
      ),
    );
  }

  Widget _buildHeaderActionButton({
    required IconData icon,
    String? label,
    int badgeCount = 0,
    required VoidCallback onTap,
  }) {
    return _InteractivePressCard(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: label != null ? 14 : 11, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E3820).withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: AppColors.forestGreen),
                if (label != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.forestGreen,
                    ),
                  ),
                ],
              ],
            ),
            if (badgeCount > 0)
              Positioned(
                top: -5,
                right: -6,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: AppColors.error,
                    shape: BoxShape.circle,
                  ),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  child: Text(
                    badgeCount > 9 ? '9+' : badgeCount.toString(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroPharmaciesCard({required VoidCallback onTap}) {
    return _InteractivePressCard(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF163820), Color(0xFF0F2916)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.primaryGreen.withValues(alpha: 0.35), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F2916).withValues(alpha: 0.40),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              end: -20,
              top: -20,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.primaryGreen.withValues(alpha: 0.18),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.22),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Image.asset(
                      'assets/images/icone-40.png',
                      fit: BoxFit.contain,
                      errorBuilder: (ctx, err, stack) => const Icon(
                        LucideIcons.mapPin,
                        color: AppColors.primaryGreen,
                        size: 28,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Flexible(
                              child: Text(
                                'Pharmacies & Gardes',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF4ADE80),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF4ADE80).withValues(alpha: 0.85),
                                    blurRadius: 8,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Trouver la pharmacie ouverte',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primaryGreen.withValues(alpha: 0.45),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(LucideIcons.chevronRight, color: Colors.white, size: 20),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuCard({
    required IconData icon,
    required String label,
    String? sublabel,
    bool useAssetImage = false,
    int? badgeCount,
    required int delayMs,
    required VoidCallback onTap,
  }) {
    return _InteractivePressCard(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFFE8EEF5), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E3820).withValues(alpha: 0.07),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: MediaQuery(
          // Évite les débordements quand la taille de police système est agrandie
          data: MediaQuery.of(context).copyWith(
            textScaler: MediaQuery.of(context).textScaler.clamp(maxScaleFactor: 1.1),
          ),
          child: Stack(
          children: [
            Align(
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Modern Green Glossy Squircle with specular reflection & layered bloom
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      // Soft background halo
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF71A246).withValues(alpha: 0.14),
                        ),
                      ),
                      // Main Squircle with gloss border & 3D gradient
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF7CB84E), Color(0xFF5A8736)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.40),
                            width: 1.4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF71A246).withValues(alpha: 0.42),
                              blurRadius: 16,
                              offset: const Offset(0, 7),
                            ),
                            BoxShadow(
                              color: const Color(0xFF163820).withValues(alpha: 0.16),
                              blurRadius: 5,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(21),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Gloss specular shine
                              Positioned(
                                top: -10,
                                left: -10,
                                right: -10,
                                height: 42,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white.withValues(alpha: 0.35),
                                        Colors.white.withValues(alpha: 0.0),
                                      ],
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                    ),
                                  ),
                                ),
                              ),
                              // Content: Asset or Icon with micro-shadow
                              useAssetImage
                                  ? Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Image.asset(
                                        'assets/images/icone-40.png',
                                        fit: BoxFit.contain,
                                        errorBuilder: (ctx, err, stack) => const Icon(LucideIcons.mapPin, color: Colors.white, size: 36),
                                      ),
                                    )
                                  : Icon(
                                      icon,
                                      color: Colors.white,
                                      size: 30,
                                      shadows: [
                                        Shadow(
                                          color: Colors.black.withValues(alpha: 0.22),
                                          offset: const Offset(0, 1.5),
                                          blurRadius: 3,
                                        ),
                                      ],
                                    ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                        height: 1.2,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  if (sublabel != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      sublabel,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Red unread notification count badge
            if (badgeCount != null && badgeCount > 0)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    badgeCount > 99 ? '99+' : badgeCount.toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
        ),
      ),
    ).animate().fadeIn(delay: Duration(milliseconds: delayMs), duration: 350.ms).slideY(begin: 0.08);
  }

  Widget _buildAIBannerCard({required VoidCallback onTap}) {
    return _InteractivePressCard(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.primaryGreen.withValues(alpha: 0.35), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: AppColors.primaryGreen.withValues(alpha: 0.09),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryGreen.withValues(alpha: 0.30),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(LucideIcons.bot, color: Colors.white, size: 25),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ibn Jezzar — Assistant IA',
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                      color: AppColors.forestGreen,
                      letterSpacing: -0.2,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Posez vos questions sur la législation & pratiques',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.primaryGreen.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(LucideIcons.chevronRight, color: AppColors.primaryGreen, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _InteractivePressCard extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final BorderRadius borderRadius;

  const _InteractivePressCard({
    required this.child,
    required this.onTap,
    required this.borderRadius,
  });

  @override
  State<_InteractivePressCard> createState() => _InteractivePressCardState();
}

class _InteractivePressCardState extends State<_InteractivePressCard> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) {
        setState(() => _isPressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _isPressed = false),
      child: AnimatedScale(
        scale: _isPressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeInOutCubic,
        child: widget.child,
      ),
    );
  }
}
