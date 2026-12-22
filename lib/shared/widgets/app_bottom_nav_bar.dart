import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/models/user_model.dart';
import '../../core/providers/auth_provider.dart';
import '../../core/routes/app_routes.dart';

class AppBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final Function(int) onTap;
  final int notifCount;

  /// Personnalisation du 2e onglet (par défaut : Actualités).
  /// Espace pharmacien : "Recherche garde" (les actualités passent par la cloche).
  final IconData secondIcon;
  final String secondLabel;
  final bool showSecondBadge;

  const AppBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.notifCount = 0,
    this.secondIcon = LucideIcons.newspaper,
    this.secondLabel = 'Actualités',
    this.showSecondBadge = true,
  });

  /// Pharmacien (2), Patient (3), Jeune Pharmacien / Employé (7, 8) et Conseil Régional (4) :
  /// affichent "Gardes" (Recherche garde) au 2e onglet de la barre de navigation.
  bool _isPharmacienUser(UserModel? user) {
    if (user == null) return false;
    if (user.isPatient == true) return true;
    if (user.isJeunePharmacie == true) return true;
    if (user.isRegional == true) return true;
    return user.idRole == 2 ||
        user.idRole == 3 ||
        user.idRole == 4 ||
        user.idRole == 7 ||
        user.idRole == 8;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.select<AuthProvider, UserModel?>((a) => a.currentUser);
    final isPharmacien = _isPharmacienUser(user);
    final currentRoute =
        ModalRoute.of(context)?.settings.name ??
        AppRoutes.stackObserver.currentRouteName;
    final onRechercheGarde = currentRoute == AppRoutes.rechercheGarde;
    final IconData tab2Icon = isPharmacien ? LucideIcons.search : secondIcon;
    final String tab2Label = isPharmacien ? 'Gardes' : secondLabel;
    final bool tab2Badge = isPharmacien ? false : showSecondBadge;
    // Pharmacien / Jeune / Régional : onglet 2 sélectionné uniquement sur l'écran Recherche garde
    // (ex. l'écran Actualités, ouvert via la cloche, ne doit pas le surligner).
    final int effectiveIndex = (isPharmacien && currentIndex == 1 && !onRechercheGarde) ? -1 : currentIndex;

    void handleTap(int index) {
      if (index == 0 && user != null) {
        final homeRoute = user.homeRoute;
        if (currentRoute == homeRoute) return;
        if (AppRoutes.stackObserver.containsRoute(homeRoute)) {
          Navigator.popUntil(context, (r) => r.settings.name == homeRoute);
          return;
        }
        onTap(0);
        return;
      }

      if (index == 1) {
        final targetRoute =
            isPharmacien ? AppRoutes.rechercheGarde : AppRoutes.actualites;
        if (currentRoute == targetRoute) return;
        if (AppRoutes.stackObserver.containsRoute(targetRoute)) {
          Navigator.popUntil(context, (r) => r.settings.name == targetRoute);
          return;
        }
        if (AppRoutes.isTopLevelTabRoute(currentRoute) &&
            currentRoute != user?.homeRoute) {
          Navigator.pushReplacementNamed(context, targetRoute);
          return;
        }
        if (isPharmacien) {
          Navigator.pushNamed(context, AppRoutes.rechercheGarde);
          return;
        }
        onTap(1);
        return;
      }

      if (index == 2 && user != null) {
        final profileRoute = user.profileRoute;
        if (currentRoute == profileRoute) return;
        if (AppRoutes.stackObserver.containsRoute(profileRoute)) {
          Navigator.popUntil(context, (r) => r.settings.name == profileRoute);
          return;
        }
        if (AppRoutes.isTopLevelTabRoute(currentRoute) &&
            currentRoute != user.homeRoute) {
          Navigator.pushReplacementNamed(context, profileRoute);
          return;
        }
        onTap(2);
        return;
      }

      onTap(index);
    }

    return _buildBar(context, tab2Icon, tab2Label, tab2Badge, handleTap, effectiveIndex, hideSecondTab: false);
  }

  Widget _buildBar(
    BuildContext context,
    IconData tab2Icon,
    String tab2Label,
    bool tab2Badge,
    void Function(int) handleTap,
    int selectedIndex, {
    bool hideSecondTab = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.98),
        border: const Border(
          top: BorderSide(color: Color(0xFFF1F5F9), width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: MediaQuery.of(context).textScaler.clamp(maxScaleFactor: 1.1),
          ),
          child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildNavItem(
                index: 0,
                icon: LucideIcons.home,
                label: 'Accueil',
                handleTap: handleTap,
                selectedIndex: selectedIndex,
              ),
              if (!hideSecondTab)
                _buildNavItem(
                  index: 1,
                  icon: tab2Icon,
                  label: tab2Label,
                  badgeCount: tab2Badge ? notifCount : 0,
                  handleTap: handleTap,
                  selectedIndex: selectedIndex,
                ),
              _buildNavItem(
                index: 2,
                icon: LucideIcons.user,
                label: 'Mon profil',
                handleTap: handleTap,
                selectedIndex: selectedIndex,
              ),
              _buildNavItem(
                index: 3,
                icon: LucideIcons.logOut,
                label: 'Déconnexion',
                isLogout: true,
                handleTap: handleTap,
                selectedIndex: selectedIndex,
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required String label,
    required void Function(int) handleTap,
    required int selectedIndex,
    int badgeCount = 0,
    bool isLogout = false,
  }) {
    final isSelected = selectedIndex == index && !isLogout;

    return Expanded(
      child: InkWell(
      onTap: () => handleTap(index),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 24,
                  color: isSelected ? AppColors.primaryGreen : const Color(0xFF64748B),
                ),
                if (badgeCount > 0)
                  Positioned(
                    top: -4,
                    right: -8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: AppColors.error,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                      child: Text(
                        badgeCount > 99 ? '99+' : badgeCount.toString(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppColors.primaryGreen : const Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
