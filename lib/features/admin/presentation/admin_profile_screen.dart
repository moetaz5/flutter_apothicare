import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/language_switcher_button.dart';
import '../../../shared/widgets/wave_clipper.dart';
import 'widgets/admin_drawer.dart';

class AdminProfileScreen extends StatefulWidget {
  const AdminProfileScreen({super.key});

  @override
  State<AdminProfileScreen> createState() => _AdminProfileScreenState();
}

class _AdminProfileScreenState extends State<AdminProfileScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _nomController = TextEditingController();
  final TextEditingController _telController = TextEditingController();
  final TextEditingController _loginController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _showPassword = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().currentUser;
    if (user != null) {
      _nomController.text = user.nom ?? '';
      _telController.text = user.tel ?? '';
      _loginController.text = user.login ?? user.email ?? '';
    }
  }

  @override
  void dispose() {
    _nomController.dispose();
    _telController.dispose();
    _loginController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onBottomNavTapped(int index) {
    if (index == 2) return;
    final user = context.read<AuthProvider>().currentUser;
    final isRegional = user?.isRegional == true || user?.idRole == 4;
    if (index == 0) {
      Navigator.pushReplacementNamed(context, user?.homeRoute ?? AppRoutes.homeAdmin);
    } else if (index == 1) {
      Navigator.pushReplacementNamed(
        context,
        isRegional ? AppRoutes.rechercheGarde : AppRoutes.actualites,
      );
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

  bool _isStrongPassword(String pwd) {
    if (pwd.isEmpty) return true; // Optional if not changed
    return pwd.length >= 12 &&
        RegExp(r'[A-Z]').hasMatch(pwd) &&
        RegExp(r'[a-z]').hasMatch(pwd) &&
        RegExp(r'[0-9]').hasMatch(pwd) &&
        RegExp(r'[^A-Za-z0-9]').hasMatch(pwd);
  }

  void _submitForm() async {
    final nom = _nomController.text.trim();
    final login = _loginController.text.trim();
    final tel = _telController.text.trim();
    final password = _passwordController.text.trim();

    if (nom.isEmpty || login.isEmpty) {
      AppToast.showError('Toutes les données obligatoires doivent être renseignées.', context);
      return;
    }

    if (password.isNotEmpty && !_isStrongPassword(password)) {
      AppToast.showError(
        'Le mot de passe doit respecter les règles :\n• Au moins 12 caractères\n• Une majuscule\n• Une minuscule\n• Un chiffre\n• Un caractère spécial',
        context,
      );
      return;
    }

    setState(() => _isSaving = true);
    final auth = context.read<AuthProvider>();

    final success = await auth.updateProfile(
      nom: nom,
      login: login,
      tel: tel,
      password: password.isNotEmpty ? password : null,
    );

    setState(() => _isSaving = false);

    if (mounted) {
      if (success) {
        AppToast.showSuccess('Modification réussie', context);
      } else {
        AppToast.showError(auth.errorMessage ?? 'Erreur lors de la mise à jour du profil', context);
      }
    }
  }

  void _handleDeleteAccount() {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(LucideIcons.triangleAlert, color: Colors.red, size: 22),
            SizedBox(width: 8),
            Text('Supprimer le compte', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          ],
        ),
        content: const Text('Êtes-vous sûr de vouloir supprimer votre compte ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Annuler', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(dialogCtx);
              final auth = context.read<AuthProvider>();
              final success = await auth.deleteAccount();
              if (mounted) {
                if (success) {
                  AppToast.showSuccess('Votre compte a été supprimé avec succès.', context);
                  Navigator.pushNamedAndRemoveUntil(context, AppRoutes.signIn, (route) => false);
                } else {
                  AppToast.showError('Impossible de supprimer votre compte.', context);
                }
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Oui, supprimer', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshProfile() async {
    final auth = context.read<AuthProvider>();
    final user = await auth.fetchCurrentUserProfile();
    if (!mounted) return;
    if (user != null) {
      _nomController.text = user.nom ?? '';
      _telController.text = user.tel ?? '';
      _loginController.text = user.login ?? user.email ?? '';
      AppToast.showSuccess('Profil actualisé avec succès', context);
    }
  }

  Widget _buildHeroHeader(bool isRegional) {
    return Container(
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
              Color(0x2871A246),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (isRegional) {
                          if (Navigator.canPop(context)) {
                            Navigator.pop(context);
                          } else {
                            Navigator.pushReplacementNamed(context, AppRoutes.homeRegional);
                          }
                        } else {
                          _scaffoldKey.currentState?.openDrawer();
                        }
                      },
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
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isRegional ? LucideIcons.undo2 : LucideIcons.menu,
                              size: 15,
                              color: AppColors.primaryGreen,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isRegional ? 'Retour' : 'Menu',
                              style: const TextStyle(
                                color: AppColors.primaryGreen,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const LanguageSwitcherButton(compact: true),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: _refreshProfile,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(30),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primaryGreen.withValues(alpha: 0.25),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.refreshCw, size: 14, color: Colors.white),
                                SizedBox(width: 6),
                                Text(
                                  'Actualiser',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primaryGreen.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(LucideIcons.userCheck, color: Colors.white, size: 28),
              ),
              const SizedBox(height: 12),
              const Text(
                'Mon Profil',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.forestGreen,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isRegional
                    ? 'Informations personnelles - Conseil Régional'
                    : 'Informations personnelles - Administrateur',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 14),
              CustomPaint(
                size: const Size(double.infinity, 22),
                painter: WavePainter(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final isRegional = user?.isRegional == true || user?.idRole == 4;

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: AppColors.scaffoldBackground,
      drawer: isRegional ? null : const AdminDrawer(),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: 2,
        notifCount: auth.unreadNotifications,
        secondIcon: isRegional ? LucideIcons.search : LucideIcons.newspaper,
        secondLabel: isRegional ? 'Gardes' : 'Actualités',
        onTap: _onBottomNavTapped,
      ),
      body: Column(
        children: [
          _buildHeroHeader(isRegional),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primaryGreen,
              onRefresh: _refreshProfile,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 15,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Card Header
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF6F9FB),
                          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: AppColors.primaryGreen.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(LucideIcons.user, size: 19, color: AppColors.primaryGreen),
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'Informations du compte',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: AppColors.forestGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, color: Color(0xFFEDF2F7)),

                      // Form Fields
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // NOM*
                            const Text(
                              'NOM *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.forestGreen),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _nomController,
                              decoration: InputDecoration(
                                hintText: 'Nom',
                                hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                                prefixIcon: const Icon(LucideIcons.user, size: 18, color: AppColors.primaryGreen),
                                filled: true,
                                fillColor: const Color(0xFFF8FAFC),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // TÉLÉPHONE
                            const Text(
                              'TÉLÉPHONE',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.forestGreen),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _telController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                hintText: 'Téléphone',
                                hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                                prefixIcon: const Icon(LucideIcons.phone, size: 18, color: AppColors.primaryGreen),
                                filled: true,
                                fillColor: const Color(0xFFF8FAFC),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // LOGIN*
                            const Text(
                              'LOGIN *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.forestGreen),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _loginController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: InputDecoration(
                                hintText: 'Login',
                                hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                                prefixIcon: const Icon(LucideIcons.mail, size: 18, color: AppColors.primaryGreen),
                                filled: true,
                                fillColor: const Color(0xFFF8FAFC),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // MOT DE PASSE* (12 CARACTÈRES MINIMUM)
                            const Text(
                              'MOT DE PASSE* (12 CARACTÈRES MINIMUM)',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.forestGreen),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _passwordController,
                              obscureText: !_showPassword,
                              decoration: InputDecoration(
                                hintText: 'Mot de passe',
                                hintStyle: const TextStyle(fontSize: 14, color: AppColors.textMuted),
                                prefixIcon: const Icon(LucideIcons.lock, size: 18, color: AppColors.primaryGreen),
                                filled: true,
                                fillColor: const Color(0xFFF8FAFC),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _showPassword ? LucideIcons.eyeOff : LucideIcons.eye,
                                    size: 18,
                                    color: Colors.grey,
                                  ),
                                  onPressed: () => setState(() => _showPassword = !_showPassword),
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: AppColors.primaryGreen, width: 1.5),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),

                            // Password rules list
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _PasswordRuleItem(text: 'Au moins 12 caractères'),
                                  _PasswordRuleItem(text: 'Au moins une lettre majuscule'),
                                  _PasswordRuleItem(text: 'Au moins une lettre minuscule'),
                                  _PasswordRuleItem(text: 'Au moins un chiffre'),
                                  _PasswordRuleItem(text: 'Au moins un caractère spécial'),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),

                            // Action Buttons: Supprimer mon compte (left) & Enregistrer (right)
                            Row(
                              children: [
                                // Supprimer mon compte
                                Expanded(
                                  flex: 3,
                                  child: ElevatedButton.icon(
                                    onPressed: _handleDeleteAccount,
                                    icon: const Icon(LucideIcons.userX, size: 14),
                                    label: const FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('Supprimer mon compte', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFFC62828),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),

                                // Enregistrer
                                Expanded(
                                  flex: 2,
                                  child: ElevatedButton(
                                    onPressed: _isSaving ? null : _submitForm,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryGreen,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    child: _isSaving
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                          )
                                        : const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text('Enregistrer', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                                          ),
                                  ),
                                ),
                              ],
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
        ],
      ),
    );
  }
}

class _PasswordRuleItem extends StatelessWidget {
  final String text;
  const _PasswordRuleItem({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 4,
            decoration: const BoxDecoration(
              color: Color(0xFF777777),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF666666)),
          ),
        ],
      ),
    );
  }
}
