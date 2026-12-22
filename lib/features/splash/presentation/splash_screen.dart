import 'dart:async';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/actualite_provider.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/garde_provider.dart';
import '../../../core/providers/traitement_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/services/notification_service.dart';
import '../../calls/models/call_model.dart';
import '../../calls/providers/call_provider.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/utils/app_toast.dart';
import 'package:geolocator/geolocator.dart';
import '../../admin/presentation/home_admin_screen.dart';
import '../../admin/presentation/home_regional_screen.dart';
import '../../auth/presentation/sign_in_screen.dart';
import '../../gardes/presentation/widgets/custom_map_marker.dart';
import '../../home_jeune/presentation/home_jeune_screen.dart';
import '../../home_patient/presentation/home_patient_screen.dart';
import '../../home_pharmacien/presentation/home_pharmacien_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  double _loadingProgress = 0.0;
  Timer? _progressTimer;
  Timer? _watchdogTimer;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);

    _startAppInitialization();
    _watchdogTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted || _hasNavigated) return;
      if (CallFeatureConfig.useLiveKit &&
          (CallProvider.instance.isInCall ||
              CallProvider.instance.isAcceptingCall)) {
        return;
      }
      _navigateNext();
    });
  }

  void _startAppInitialization() async {
    // 1. Initial visual progress
    await _animateProgress(0.0, 0.35, const Duration(milliseconds: 350));

    // Wait until the first frame is rendered on screen
    await Future.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;

    // Si l'app a été ouverte pour répondre à un appel entrant (app fermée / tel verrouillé),
    // hydrater la session puis rester sur l'écran d'appel sans naviguer vers le menu.
    if (CallFeatureConfig.useLiveKit) {
      final lkCall = CallProvider.instance;
      final launchedForCall = lkCall.isInCall ||
          lkCall.isAcceptingCall ||
          await lkCall.hasPendingAcceptedCallKitCall();
      if (launchedForCall) {
        if (!mounted) return;
        try {
          await context.read<AuthProvider>().ensureSessionHydrated();
        } catch (_) {}
        if (!lkCall.isInCall && !lkCall.isAcceptingCall) {
          unawaited(lkCall.checkPendingIncomingOrAcceptedCall());
        }
        await _waitUntilCallEnds();
        if (!mounted) return;
        _navigateNext();
        return;
      }
    }

    // 2. Notification Permission (shown first, bounded timeout for automated iOS review)
    try {
      await NotificationService.requestPermissions()
          .timeout(const Duration(seconds: 5), onTimeout: () => false);
    } catch (_) {}

    if (!mounted) return;
    await _animateProgress(_loadingProgress, 0.65, const Duration(milliseconds: 250));

    // Smooth delay between the two OS dialogs
    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;

    // 3. Map / Location Permission (shown right after notification permission on first launch)
    try {
      final hasAsked = StorageService.getBool('initial_location_permission_requested') ?? false;
      if (!hasAsked) {
        final perm = await Geolocator.checkPermission()
            .timeout(const Duration(seconds: 4), onTimeout: () => LocationPermission.denied);
        if (perm == LocationPermission.denied) {
          await Geolocator.requestPermission()
              .timeout(const Duration(seconds: 5), onTimeout: () => LocationPermission.denied);
        }
        await StorageService.setBool('initial_location_permission_requested', true);
      }
    } catch (_) {}

    if (!mounted) return;

    // 4. Background preload tasks
    try {
      CustomMapMarkerHelper.initMarkers();
      context.read<GardeProvider>().fetchGardes();

      final auth = context.read<AuthProvider>();
      if (auth.isAuthenticated) {
        auth.fetchUnreadNotifications();
        final user = auth.currentUser;
        if (user?.isAdmin == true || user?.idRole == 1 || user?.isRegional == true || user?.idRole == 4) {
          context.read<AdminProvider>().fetchUsers();
          context.read<AdminProvider>().fetchAnnees();
        }
        context.read<ActualiteProvider>().fetchActualites();
        if (user?.isPatient == true ||
            user?.idRole == 3 ||
            user?.isAdmin == true ||
            user?.idRole == 1) {
          context.read<TraitementProvider>().fetchTraitements(
                patientId: user?.id,
                idRole: user?.idRole,
              );
        }
      }
    } catch (_) {}

    // 5. Ensure persisted session/token finished hydrating before routing
    try {
      await context.read<AuthProvider>().ensureSessionHydrated();
    } catch (_) {}

    // 6. Complete progress to 100% and navigate
    if (!mounted) return;
    await _animateProgress(_loadingProgress, 1.0, const Duration(milliseconds: 300));
    if (!mounted) return;
    if (CallFeatureConfig.useLiveKit &&
        (CallProvider.instance.isInCall ||
            CallProvider.instance.isAcceptingCall ||
            await CallProvider.instance.hasPendingAcceptedCallKitCall())) {
      await _waitUntilCallEnds();
      if (!mounted) return;
    }
    _navigateNext();
  }

  Future<void> _waitUntilCallEnds() async {
    final lkCall = CallProvider.instance;
    if (!lkCall.isInCall &&
        !lkCall.isAcceptingCall &&
        !(await lkCall.hasPendingAcceptedCallKitCall())) {
      return;
    }
    final completer = Completer<void>();
    void listener() {
      if (!lkCall.isInCall && !lkCall.isAcceptingCall && !completer.isCompleted) {
        completer.complete();
      }
    }

    lkCall.addListener(listener);
    listener();
    try {
      await completer.future.timeout(const Duration(hours: 4), onTimeout: () {});
    } finally {
      lkCall.removeListener(listener);
    }
    await Future.delayed(const Duration(milliseconds: 250));
  }

  Future<void> _animateProgress(double from, double to, Duration duration) async {
    const steps = 10;
    final stepDuration = Duration(milliseconds: (duration.inMilliseconds / steps).round());
    final delta = (to - from) / steps;
    for (int i = 1; i <= steps; i++) {
      if (!mounted) return;
      await Future.delayed(stepDuration);
      if (!mounted) return;
      setState(() {
        _loadingProgress = (from + delta * i).clamp(0.0, 1.0);
      });
    }
  }

  void _navigateNext() {
    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;
    _watchdogTimer?.cancel();
    final auth = context.read<AuthProvider>();
    final user = auth.currentUser ?? StorageService.getUser();

    Widget nextScreen;
    String nextRouteName;
    final int roleId = user?.idRole ?? 0;
    if (!auth.isAuthenticated || user == null) {
      nextScreen = const SignInScreen();
      nextRouteName = AppRoutes.signIn;
    } else if (user.isAdmin == true || roleId == 1) {
      nextScreen = const HomeAdminScreen();
      nextRouteName = AppRoutes.homeAdmin;
    } else if (user.isRegional == true || roleId == 4) {
      nextScreen = const HomeRegionalScreen();
      nextRouteName = AppRoutes.homeRegional;
    } else if (user.isPatient == true || roleId == 3) {
      nextScreen = const HomePatientScreen();
      nextRouteName = AppRoutes.homePatient;
    } else if (user.isJeunePharmacie == true || roleId == 7 || roleId == 8) {
      nextScreen = const HomeJeuneScreen();
      nextRouteName = AppRoutes.homeJeune;
    } else if (user.isPharmacien == true || roleId == 2) {
      nextScreen = const HomePharmacienScreen();
      nextRouteName = AppRoutes.homePharmacien;
    } else {
      // Unauthorized role
      StorageService.clearAll();
      nextScreen = const SignInScreen();
      nextRouteName = AppRoutes.signIn;
      Future.microtask(() {
        AppToast.showError("Vous n'avez pas l'accès pour utiliser cette application.");
      });
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        settings: RouteSettings(name: nextRouteName),
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => nextScreen,
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: animation.drive(CurveTween(curve: Curves.easeInOutCubic)),
            child: child,
          );
        },
      ),
    );

    if (nextRouteName == AppRoutes.signIn) {
      NotificationService.clearPendingNavigation();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        NotificationService.consumePendingLaunchNavigation();
      });
    }
  }

  @override
  void dispose() {
    _watchdogTimer?.cancel();
    _progressTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // ─── 1. Organic Clean Gradient Background ───
            Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.0, -0.2),
                  radius: 1.2,
                  colors: [
                    Color(0xFFF3F9EE), // Very soft, fresh organic mint tint at core
                    Color(0xFFF9FBF7),
                    Colors.white,
                  ],
                  stops: [0.0, 0.45, 1.0],
                ),
              ),
            ),

          // ─── 2. Floating Ambient Glow Orbs ───
          AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) {
              final scale = 1.0 + (_pulseController.value * 0.15);
              final opacity = 0.12 + (_pulseController.value * 0.08);
              return Positioned(
                top: size.height * 0.28 - (160 * scale / 2),
                left: size.width * 0.5 - (160 * scale / 2),
                child: Container(
                  width: 160 * scale,
                  height: 160 * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primaryGreen.withValues(alpha: opacity),
                        blurRadius: 90,
                        spreadRadius: 30,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // ─── 3. Subtle background grid / pattern dots ───
          Positioned.fill(
            child: Opacity(
              opacity: 0.02,
              child: Image.asset(
                'assets/images/back-mobile.png',
                repeat: ImageRepeat.repeat,
              ),
            ),
          ),

          // ─── 4. Main Center Content (Logo, Branding, Typography) ───
          SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(height: 20),

                // Center Identity Block
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Animated Logo Badge with Rotating Radiant Aura
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          // Outer Pulsing Ripple Ring
                          AnimatedBuilder(
                            animation: _pulseController,
                            builder: (context, _) {
                              return Container(
                                width: 124 + (_pulseController.value * 16),
                                height: 124 + (_pulseController.value * 16),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.primaryGreen.withValues(
                                      alpha: 0.35 * (1.0 - _pulseController.value),
                                    ),
                                    width: 2,
                                  ),
                                ),
                              );
                            },
                          ),

                          // Inner Glow Ring
                          Container(
                            width: 114,
                            height: 114,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFF88BF56),
                                  Color(0xFF71A246),
                                  Color(0xFF5D8A38),
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primaryGreen.withValues(alpha: 0.30),
                                  blurRadius: 20,
                                  spreadRadius: 2,
                                  offset: const Offset(0, 5),
                                ),
                              ],
                            ),
                          ),

                          // Pristine White Circular Badge
                          Container(
                            width: 104,
                            height: 104,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.forestGreen.withValues(alpha: 0.12),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.all(18),
                            child: Image.asset(
                              'assets/images/logo1.png',
                              fit: BoxFit.contain,
                            ),
                          ),
                        ],
                      )
                          .animate()
                          .scale(
                            duration: 800.ms,
                            curve: Curves.easeOutBack,
                            begin: const Offset(0.4, 0.4),
                            end: const Offset(1.0, 1.0),
                          )
                          .fadeIn(duration: 600.ms),

                      const SizedBox(height: 28),

                      // Brand Title: "APOTHICARE"
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'APOTHICARE',
                            style: GoogleFonts.outfit(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: AppColors.forestGreen,
                              letterSpacing: 4.5,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.primaryGreen, // Vibrant green dot
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      )
                          .animate()
                          .fadeIn(delay: 350.ms, duration: 600.ms)
                          .slideY(begin: 0.3, end: 0, curve: Curves.easeOutCubic),

                        const SizedBox(height: 10),

                      // Official CNOPT Pill Badge
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.primaryGreen.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppColors.primaryGreen.withValues(alpha: 0.28),
                            width: 1.2,
                          ),
                        ),
                        child: Text(
                          'CONSEIL NATIONAL DE L\'ORDRE DES PHARMACIENS',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primaryGreenDark,
                            letterSpacing: 1.0,
                          ),
                        ),
                      )
                          .animate()
                          .fadeIn(delay: 500.ms, duration: 600.ms)
                          .scale(begin: const Offset(0.9, 0.9)),

                      const SizedBox(height: 14),

                      // Tagline / Features Pill
                      Text(
                        'ORDRE • HONNEUR • UNION',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSubtitle,
                          letterSpacing: 1.0,
                        ),
                      ).animate().fadeIn(delay: 650.ms, duration: 600.ms),
                    ],
                  ),
                ),

                // ─── 5. Bottom Loading Indicator & Version ───
                Padding(
                  padding: const EdgeInsets.only(bottom: 30, left: 40, right: 40),
                  child: Column(
                    children: [
                      // Smooth Gradient Progress Bar
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          height: 4,
                          width: 160,
                          color: AppColors.primaryGreen.withValues(alpha: 0.15),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 90),
                              height: 4,
                              width: 160 * _loadingProgress,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF71A246),
                                    Color(0xFF5D8A38),
                                    Color(0xFF88BF56),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primaryGreen.withValues(alpha: 0.35),
                                    blurRadius: 6,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Sub-status
                      Text(
                        'Chargement des services…',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSubtitle.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ).animate().fadeIn(delay: 700.ms, duration: 500.ms),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
}
