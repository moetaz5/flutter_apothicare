import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/services/app_update_service.dart';
import '../../../core/services/google_oauth_service.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/garde_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/language_switcher_button.dart';
import '../../gardes/presentation/widgets/custom_map_marker.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _loginController = TextEditingController();
  final _passwordController = TextEditingController();
  final _resetEmailController = TextEditingController();

  bool _isForgotPassword = false;
  // 'idle' | 'selecting' | 'authenticating' (Identique React SignIn.jsx)
  String _googlePhase = 'idle';
  bool get _isGoogleSelecting => _googlePhase == 'selecting';
  bool get _isGoogleAuthenticating => _googlePhase == 'authenticating';

  String _applePhase = 'idle';
  bool get _isAppleSelecting => _applePhase == 'selecting';
  bool get _isAppleAuthenticating => _applePhase == 'authenticating';
  bool _showQuickConnect = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateService.checkForUpdate(context);
      // Pre-warm map markers and pharmacies in background for zero-lag instant map opening
      CustomMapMarkerHelper.initMarkers();
      try {
        context.read<GardeProvider>().fetchGardes();
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _loginController.dispose();
    _passwordController.dispose();
    _resetEmailController.dispose();
    super.dispose();
  }

  void _handleLogin() async {
    if (_loginController.text.trim().isEmpty || _passwordController.text.trim().isEmpty) {
      AppToast.showError('Veuillez renseigner votre login et mot de passe.', context);
      return;
    }

    FocusScope.of(context).unfocus();

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.login(
      login: _loginController.text.trim(),
      password: _passwordController.text.trim(),
    );

    if (success && mounted) {
      final user = authProvider.currentUser;
      String target = user?.homeRoute ?? AppRoutes.homePatient;
      if (user?.isAdmin == true || user?.idRole == 1) {
        target = AppRoutes.homeAdmin;
      } else if (user?.isRegional == true || user?.idRole == 4) {
        target = AppRoutes.homeRegional;
      } else if (user?.isPatient == true || user?.idRole == 3) {
        target = AppRoutes.homePatient;
      } else if (user?.isJeunePharmacie == true ||
          user?.idRole == 7 ||
          user?.idRole == 8) {
        target = AppRoutes.homeJeune;
      } else if (user?.isPharmacien == true || user?.idRole == 2) {
        target = AppRoutes.homePharmacien;
      } else {
        await authProvider.logout();
        if (mounted) {
          AppToast.showError("Vous n'avez pas l'accès pour utiliser cette application.", context);
        }
        return;
      }
      Navigator.pushNamedAndRemoveUntil(context, target, (route) => false);
    } else if (mounted && authProvider.errorMessage != null) {
      AppToast.showError(authProvider.errorMessage!, context);
    }
  }

  Future<void> _handleGoogleLogin() async {
    if (_googlePhase != 'idle') return;
    FocusScope.of(context).unfocus();

    setState(() => _googlePhase = 'selecting');
    final googleResult = await GoogleOAuthService.selectAccount(context);
    if (!mounted) return;

    if (googleResult == null) {
      setState(() => _googlePhase = 'idle');
      return;
    }

    setState(() => _googlePhase = 'authenticating');
    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.loginWithGoogle(
      email: googleResult.email,
      idToken: googleResult.idToken,
      accessToken: googleResult.accessToken,
    );

    if (!mounted) return;
    setState(() => _googlePhase = 'idle');

    if (success) {
      final user = authProvider.currentUser;
      String target = user?.homeRoute ?? AppRoutes.homePatient;
      if (user?.isAdmin == true || user?.idRole == 1) {
        target = AppRoutes.homeAdmin;
      } else if (user?.isRegional == true || user?.idRole == 4) {
        target = AppRoutes.homeRegional;
      } else if (user?.isPatient == true || user?.idRole == 3) {
        target = AppRoutes.homePatient;
      } else if (user?.isJeunePharmacie == true ||
          user?.idRole == 7 ||
          user?.idRole == 8) {
        target = AppRoutes.homeJeune;
      } else if (user?.isPharmacien == true || user?.idRole == 2) {
        target = AppRoutes.homePharmacien;
      } else {
        await authProvider.logout();
        if (mounted) {
          AppToast.showError(
            "Vous n'avez pas l'accès pour utiliser cette application.",
            context,
          );
        }
        return;
      }
      Navigator.pushNamedAndRemoveUntil(context, target, (route) => false);
    } else {
      AppToast.showError(
        authProvider.errorMessage ??
            "Aucun compte ApothiCare n'est associé à ce compte Google.",
        context,
      );
    }
  }

  Future<void> _handleAppleLogin() async {
    if (_applePhase != 'idle') return;
    FocusScope.of(context).unfocus();

    setState(() => _applePhase = 'selecting');
    final appleResult = await GoogleOAuthService.selectAppleAccount(context);
    if (!mounted) return;

    if (appleResult == null) {
      setState(() => _applePhase = 'idle');
      return;
    }

    if (appleResult.errorMessage != null &&
        appleResult.errorMessage!.isNotEmpty) {
      setState(() => _applePhase = 'idle');
      AppToast.showError(appleResult.errorMessage!, context);
      return;
    }

    if (appleResult.email.trim().isEmpty) {
      setState(() => _applePhase = 'idle');
      AppToast.showError(
        "Apple n'a pas partagé votre adresse e-mail. Dans Réglages iPhone → Compte Apple → Connexion avec Apple → Apothicare, appuyez sur « Arrêter d'utiliser l'identifiant Apple », puis réessayez.",
        context,
      );
      return;
    }

    setState(() => _applePhase = 'authenticating');
    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.loginWithApple(
      email: appleResult.email,
      idToken: appleResult.idToken,
    );

    if (!mounted) return;
    setState(() => _applePhase = 'idle');

    if (success) {
      final user = authProvider.currentUser;
      String target = user?.homeRoute ?? AppRoutes.homePatient;
      if (user?.isAdmin == true || user?.idRole == 1) {
        target = AppRoutes.homeAdmin;
      } else if (user?.isRegional == true || user?.idRole == 4) {
        target = AppRoutes.homeRegional;
      } else if (user?.isPatient == true || user?.idRole == 3) {
        target = AppRoutes.homePatient;
      } else if (user?.isJeunePharmacie == true ||
          user?.idRole == 7 ||
          user?.idRole == 8) {
        target = AppRoutes.homeJeune;
      } else if (user?.isPharmacien == true || user?.idRole == 2) {
        target = AppRoutes.homePharmacien;
      } else {
        await authProvider.logout();
        if (mounted) {
          AppToast.showError(
            "Vous n'avez pas l'accès pour utiliser cette application.",
            context,
          );
        }
        return;
      }
      Navigator.pushNamedAndRemoveUntil(context, target, (route) => false);
    } else {
      AppToast.showError(
        authProvider.errorMessage ??
            "Aucun compte ApothiCare n'est associé à ce compte iCloud.",
        context,
      );
    }
  }

  void _handleSendResetEmail() async {
    if (_resetEmailController.text.trim().isEmpty) {
      AppToast.showError('Veuillez entrer votre adresse e-mail.', context);
      return;
    }

    final authProvider = context.read<AuthProvider>();
    final success = await authProvider.sendResetPasswordEmail(
      _resetEmailController.text.trim(),
    );

    if (mounted) {
      if (success) {
        AppToast.showSuccess('Lien de réinitialisation envoyé avec succès !', context);
        setState(() => _isForgotPassword = false);
      } else {
        AppToast.showError(authProvider.errorMessage ?? 'Erreur lors de l\'envoi.', context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final topPadding = mediaQuery.padding.top;
    final bottomPadding = mediaQuery.padding.bottom;

    // Responsive sizing helpers
    final isSmallScreen = screenHeight < 760;
    final topLogoSize = isSmallScreen ? 54.0 : 68.0;

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF4),
      body: Stack(
        children: [
          // Background Gradient Overlay (full screen)
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFFFFFFFF),
                    Color(0xFFF0F8EB),
                    Color(0xFFE5F2DC),
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),

          // Ambient Decorative Blurred Glows
          Positioned(
            top: -30,
            right: -30,
            child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primaryGreen.withValues(alpha: 0.16),
              ),
            ),
          ),
          Positioned(
            bottom: -60,
            left: -50,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF244082).withValues(alpha: 0.08),
              ),
            ),
          ),

          // Main scrollable content stretching across full screen
          LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(
                      children: [
                        // ─── TOP HEADER SECTION (Aware of Notch / Dynamic Island) ───
                        Padding(
                          padding: EdgeInsets.only(
                            top: topPadding + (isSmallScreen ? 6 : 10),
                            left: 20,
                            right: 20,
                            bottom: isSmallScreen ? 10 : 14,
                          ),
                          child: Column(
                            children: [
                              const Align(
                                alignment: Alignment.centerRight,
                                child: LanguageSwitcherButton(compact: true),
                              ),
                              // Apothicare Logo with sleek rounded badge & shadow
                              Container(
                                width: topLogoSize,
                                height: topLogoSize,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(isSmallScreen ? 16 : 18),
                                  border: Border.all(color: Colors.white, width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.primaryGreen.withValues(alpha: 0.20),
                                      blurRadius: 18,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Image.asset(
                                    'assets/images/logo1.png',
                                    width: topLogoSize * 0.78,
                                    height: topLogoSize * 0.78,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              )
                                  .animate()
                                  .scale(duration: 400.ms, curve: Curves.easeOutBack)
                                  .fadeIn(duration: 350.ms),

                              SizedBox(height: isSmallScreen ? 8 : 12),
                              Text(
                                'Bienvenue sur Apothicare !',
                                style: TextStyle(
                                  fontSize: isSmallScreen ? 20 : 23,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.forestGreen,
                                  letterSpacing: -0.4,
                                ),
                                textAlign: TextAlign.center,
                              )
                                  .animate()
                                  .fadeIn(delay: 150.ms, duration: 350.ms),

                              const SizedBox(height: 3),
                              RichText(
                                textAlign: TextAlign.center,
                                text: const TextSpan(
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textSubtitle,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  children: [
                                    TextSpan(text: 'Développée par le '),
                                    TextSpan(
                                      text: 'CNOPT',
                                      style: TextStyle(
                                        color: AppColors.primaryGreen,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    TextSpan(text: ' au service des citoyens'),
                                  ],
                                ),
                              )
                                  .animate()
                                  .fadeIn(delay: 200.ms, duration: 350.ms),

                              SizedBox(height: isSmallScreen ? 10 : 14),

                              // Quick Action: Trouvez la pharmacie ouverte
                              InkWell(
                                onTap: () {
                                  Navigator.pushNamed(context, AppRoutes.gardesMap);
                                },
                                borderRadius: BorderRadius.circular(50),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8.5),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(50),
                                    border: Border.all(
                                      color: AppColors.primaryGreen.withValues(alpha: 0.6),
                                      width: 1.2,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: AppColors.primaryGreen.withValues(alpha: 0.18),
                                        blurRadius: 14,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(LucideIcons.mapPin, size: 14, color: AppColors.primaryGreen),
                                      SizedBox(width: 8),
                                      Text(
                                        'Trouvez la pharmacie ouverte',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.forestGreen,
                                        ),
                                      ),
                                      SizedBox(width: 5),
                                      Icon(LucideIcons.chevronRight, size: 14, color: AppColors.primaryGreen),
                                    ],
                                  ),
                                ),
                              )
                                  .animate()
                                  .fadeIn(delay: 250.ms, duration: 350.ms),
                            ],
                          ),
                        ),

                        // ─── BOTTOM FLOATING WHITE CARD (Stretches all the way to screen bottom) ───
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF244082).withValues(alpha: 0.08),
                                  blurRadius: 28,
                                  offset: const Offset(0, -8),
                                ),
                              ],
                            ),
                            padding: EdgeInsets.fromLTRB(
                              22,
                              isSmallScreen ? 14 : 20,
                              22,
                              bottomPadding > 0 ? bottomPadding + 14 : 24,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Handle indicator
                                Center(
                                  child: Container(
                                    width: 40,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE5E7EB),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                                SizedBox(height: isSmallScreen ? 10 : 16),

                                if (!_isForgotPassword) ...[
                                  const Text(
                                    'Connexion',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.forestGreen,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  const Text(
                                    'Connectez-vous à votre espace personnel',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textMuted,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  SizedBox(height: isSmallScreen ? 12 : 18),

                                  // Login Field
                                  CustomTextField(
                                    label: 'LOGIN',
                                    hintText: 'Votre login ou e-mail',
                                    controller: _loginController,
                                    prefixIcon: LucideIcons.user,
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    onTap: () {
                                      if (_showQuickConnect) {
                                        setState(() => _showQuickConnect = false);
                                      }
                                    },
                                    onChanged: (_) {
                                      if (_showQuickConnect) {
                                        setState(() => _showQuickConnect = false);
                                      }
                                    },
                                  ),
                                  SizedBox(height: isSmallScreen ? 10 : 14),

                                  // Password Field
                                  CustomTextField(
                                    label: 'MOT DE PASSE',
                                    hintText: 'Votre mot de passe',
                                    controller: _passwordController,
                                    prefixIcon: LucideIcons.lock,
                                    isPassword: true,
                                    textInputAction: TextInputAction.done,
                                    onTap: () {
                                      if (_showQuickConnect) {
                                        setState(() => _showQuickConnect = false);
                                      }
                                    },
                                    onChanged: (_) {
                                      if (_showQuickConnect) {
                                        setState(() => _showQuickConnect = false);
                                      }
                                    },
                                    onFieldSubmitted: (_) {
                                      if (!auth.isLoading) {
                                        _handleLogin();
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 6),

                                  // Forgot Password Link
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: () {
                                        setState(() => _isForgotPassword = true);
                                      },
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text(
                                        'Mot de passe oublié ?',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primaryGreen,
                                        ),
                                      ),
                                    ),
                                  ),
                                  SizedBox(height: isSmallScreen ? 10 : 16),

                                  // Submit Button
                                  CustomButton(
                                    text: 'Se connecter',
                                    onPressed: _isGoogleAuthenticating ? null : _handleLogin,
                                    isLoading: auth.isLoading,
                                  ),
                                  SizedBox(height: isSmallScreen ? 8 : 10),

                                  // Boutons de connexion sociale :
                                  // - Android : bouton Google uniquement (pas d'iCloud)
                                  // - iOS : bouton Connexion rapide révélant Google + iCloud
                                  if (kIsWeb || !Platform.isIOS) ...[
                                    GoogleAuthButton(
                                      label: 'Se connecter avec Google',
                                      loadingLabel: _isGoogleAuthenticating
                                          ? 'Connexion...'
                                          : 'Sélection du compte Google...',
                                      isLoading: _isGoogleSelecting || _isGoogleAuthenticating,
                                      isDisabled: auth.isLoading,
                                      onPressed: _handleGoogleLogin,
                                    ),
                                  ] else if (!_showQuickConnect &&
                                      !_isGoogleSelecting &&
                                      !_isGoogleAuthenticating &&
                                      !_isAppleSelecting &&
                                      !_isAppleAuthenticating) ...[
                                    QuickSocialConnectButton(
                                      label: 'Connexion rapide',
                                      isDisabled: auth.isLoading,
                                      onPressed: () {
                                        setState(() => _showQuickConnect = true);
                                      },
                                    ),
                                  ] else ...[
                                    // Google Login Button (Identique React SignIn.jsx)
                                    GoogleAuthButton(
                                      label: 'Se connecter avec Google',
                                      loadingLabel: _isGoogleAuthenticating
                                          ? 'Connexion...'
                                          : 'Sélection du compte Google...',
                                      isLoading: _isGoogleSelecting || _isGoogleAuthenticating,
                                      isDisabled: auth.isLoading || _isAppleAuthenticating,
                                      onPressed: _handleGoogleLogin,
                                    ),
                                    SizedBox(height: isSmallScreen ? 8 : 10),

                                    // Apple / iCloud Login Button (Identique React SignIn.jsx)
                                    AppleAuthButton(
                                      label: 'Se connecter avec iCloud',
                                      loadingLabel: _isAppleAuthenticating
                                          ? 'Connexion...'
                                          : 'Sélection du compte iCloud...',
                                      isLoading: _isAppleSelecting || _isAppleAuthenticating,
                                      isDisabled: auth.isLoading || _isGoogleAuthenticating,
                                      onPressed: _handleAppleLogin,
                                    ),
                                  ],
                                  SizedBox(height: isSmallScreen ? 10 : 12),

                                  // Divider
                                  const Row(
                                    children: [
                                      Expanded(child: Divider(color: Color(0xFFE5E7EB))),
                                      Padding(
                                        padding: EdgeInsets.symmetric(horizontal: 14),
                                        child: Text(
                                          'ou',
                                          style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Expanded(child: Divider(color: Color(0xFFE5E7EB))),
                                    ],
                                  ),
                                  SizedBox(height: isSmallScreen ? 10 : 14),

                                  // Create Account
                                  CustomButton(
                                    text: 'Créer un compte patient',
                                    type: CustomButtonType.outline,
                                    onPressed: () {
                                      Navigator.pushNamed(context, AppRoutes.signUp);
                                    },
                                  ),
                                ] else ...[
                                  // Forgot Password View
                                  const Text(
                                    'Mot de passe oublié ?',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.forestGreen,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  const Text(
                                    'Entrez votre e-mail pour recevoir un lien de réinitialisation',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textMuted,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 18),

                                  CustomTextField(
                                    label: 'ADRESSE E-MAIL',
                                    hintText: 'Votre adresse e-mail',
                                    controller: _resetEmailController,
                                    prefixIcon: LucideIcons.mail,
                                    keyboardType: TextInputType.emailAddress,
                                  ),
                                  const SizedBox(height: 18),

                                  CustomButton(
                                    text: 'Envoyer le lien',
                                    onPressed: _handleSendResetEmail,
                                    isLoading: auth.isLoading,
                                  ),
                                  const SizedBox(height: 12),

                                  CustomButton(
                                    text: 'Annuler',
                                    type: CustomButtonType.dangerOutline,
                                    onPressed: () {
                                      setState(() => _isForgotPassword = false);
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
