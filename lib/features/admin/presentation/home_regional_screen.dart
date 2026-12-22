import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/conge_provider.dart';
import '../../../core/providers/messagerie_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/call_service.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/app_logout_dialog.dart';
import '../../../shared/widgets/language_switcher_button.dart';
import '../../../shared/widgets/rotating_glowing_avatar.dart';

class HomeRegionalScreen extends StatefulWidget {
  const HomeRegionalScreen({super.key});

  @override
  State<HomeRegionalScreen> createState() => _HomeRegionalScreenState();
}

class _HomeRegionalScreenState extends State<HomeRegionalScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();
  int _currentTabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService.checkForUpdate(context);
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) {
          CallService.instance.ensureCallPermissionsReady(
            promptFullScreenIfMissing: true,
            context: context,
          );
        }
      });
      final auth = context.read<AuthProvider>();
      auth.fetchUnreadNotifications();
      final admin = context.read<AdminProvider>();
      admin.fetchUsers();
      admin.fetchAnnees();
      admin.fetchHoraires();
      context.read<CongeProvider>().fetchConges();
      final currentUserId = auth.currentUser?.id;
      if (currentUserId != null) {
        context.read<MessagerieProvider>().preWarmUsers(
          userId: currentUserId,
          idGouvernorat: auth.currentUser?.idGouvernorat,
        );
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Bonjour';
    if (hour >= 12 && hour < 18) return 'Bon après-midi';
    return 'Bonsoir';
  }

  void _showYearSelectorModal(BuildContext context) {
    final admin = context.read<AdminProvider>();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final currentSelected = admin.selectedYear;
        final list = admin.annees;

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(LucideIcons.calendar, color: AppColors.primaryGreen, size: 22),
                      SizedBox(width: 8),
                      Text(
                        'Sélectionner l\'année active',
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
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'Aucune année configurée',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: list.map((item) {
                    final yearStr = item['annee']?.toString() ?? '';
                    final id = int.tryParse(item['id']?.toString() ?? '0') ?? 0;
                    final isCurrent = yearStr == currentSelected;

                    return InkWell(
                      onTap: () async {
                        Navigator.pop(ctx);
                        if (id > 0) {
                          await admin.selectActiveYear(id, yearStr);
                          if (!mounted) return;
                          AppToast.showSuccess('Année active modifiée : $yearStr');
                        }
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: isCurrent ? AppColors.primaryGreen : AppColors.scaffoldBackground,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isCurrent ? AppColors.primaryGreen : AppColors.borderGray,
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isCurrent ? LucideIcons.checkCircle2 : LucideIcons.calendar,
                              size: 16,
                              color: isCurrent ? Colors.white : AppColors.forestGreen,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              yearStr,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: isCurrent ? Colors.white : AppColors.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        );
      },
    );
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
    if (index == 1) {
      Navigator.pushNamed(context, AppRoutes.rechercheGarde);
    } else if (index == 2) {
      Navigator.pushNamed(context, AppRoutes.adminProfile);
    } else if (index == 3) {
      showAppLogoutDialog(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final admin = context.watch<AdminProvider>();
    final congeProv = context.watch<CongeProvider>();
    final user = auth.currentUser;
    final displayName = user?.displayName ?? 'Conseil Régional';

    final pendingHoraires = admin.horaires.where((h) {
      final v = int.tryParse((h['horaire_validation'] ?? '0').toString()) ?? 0;
      return v != 1 && v != 2;
    }).length;
    final pendingConges = congeProv.conges.where((c) => c.status == 0).length;
    final activeYear = admin.selectedYear.isNotEmpty
        ? admin.selectedYear
        : DateTime.now().year.toString();

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: MediaQuery.of(context).textScaler.clamp(maxScaleFactor: 1.1),
      ),
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: const Color(0xFFF4F7F2),
        body: Stack(
          children: [
            // ─── AMBIENT BACKGROUND GLOWING ORBS (Identique HomePharmacien & HomePatient) ───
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
                padding: const EdgeInsets.only(bottom: 18),
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ─── UNIFIED SLEEK HEADER BAR (Identique HomePharmacienScreen) ───
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                      child: Row(
                        children: [
                          // User info with glowing avatar
                          Expanded(
                            child: InkWell(
                              onTap: () => Navigator.pushNamed(context, AppRoutes.adminProfile),
                              borderRadius: BorderRadius.circular(30),
                              child: Row(
                                children: [
                                  RotatingGlowingAvatar(
                                    user: user,
                                    size: 46,
                                    showCameraBadge: false,
                                    onTap: () => Navigator.pushNamed(context, AppRoutes.adminProfile),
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
                                            fontSize: 13,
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
                                            fontSize: 17.5,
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

                          const SizedBox(width: 6),

                          // Header Actions: Language & Active Year Selector
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const LanguageSwitcherButton(compact: true),
                              const SizedBox(width: 6),
                              _buildHeaderActionButton(
                                icon: LucideIcons.calendar,
                                label: activeYear,
                                onTap: () => _showYearSelectorModal(context),
                              ),
                            ],
                          ).animate().fadeIn(duration: 350.ms).slideX(begin: 0.1),
                        ],
                      ),
                    ),

                    // ─── 7 MODERN CARDS WITH GLOSSY GREEN SQUIRCLES (Identique HomePharmacienScreen) ───
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: GridView.count(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 2,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: 1.0,
                        children: [
                          _buildMenuCard(
                            icon: LucideIcons.users,
                            label: 'Utilisateurs',
                            sublabel: 'Pharmaciens de la région',
                            delayMs: 150,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.adminUsers),
                          ),
                          _buildMenuCard(
                            icon: LucideIcons.shieldAlert,
                            label: 'Pharmacies de Garde',
                            sublabel: 'Liste & Import Excel',
                            delayMs: 200,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.adminGardes),
                          ),
                          _buildMenuCard(
                            icon: LucideIcons.calendarCheck,
                            label: 'Jours Fériés',
                            sublabel: 'Gardes jours fériés',
                            delayMs: 250,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.adminGardesJours),
                          ),
                          _buildMenuCard(
                            icon: LucideIcons.mapPin,
                            label: 'Recherche Pharmacies',
                            sublabel: 'Carte par TB de garde',
                            delayMs: 300,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.adminFindPharmacies),
                          ),
                          _buildMenuCard(
                            icon: LucideIcons.moon,
                            label: 'Pharmacies de Nuit',
                            sublabel: 'Carte par gouvernorat',
                            delayMs: 350,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.adminFindPharmaciesNuit),
                          ),
                          _buildMenuCard(
                            icon: LucideIcons.clock,
                            label: 'Validation Horaire',
                            sublabel: 'Horaires Ramadan',
                            badgeCount: pendingHoraires,
                            delayMs: 400,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.validationHoraire),
                          ),
                          _buildMenuCard(
                            icon: LucideIcons.calendar,
                            label: 'Demande de Congé',
                            sublabel: 'Validation & suivi',
                            badgeCount: pendingConges,
                            delayMs: 450,
                            onTap: () => Navigator.pushNamed(context, AppRoutes.conges),
                          ),
                        ],
                      ),
                    ),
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
        padding: EdgeInsets.symmetric(horizontal: label != null ? 12 : 10, vertical: 10),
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
                Icon(icon, size: 19, color: AppColors.forestGreen),
                if (label != null) ...[
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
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

  Widget _buildMenuCard({
    required IconData icon,
    required String label,
    String? sublabel,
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
                    // Modern Green Glossy Squircle (Identique HomePharmacien & HomePatient)
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF71A246).withValues(alpha: 0.14),
                          ),
                        ),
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
                                Icon(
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
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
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
