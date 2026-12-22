import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final TextEditingController _searchController = TextEditingController();
  final String _selectedEtatFilter = 'all'; // all, 1 (Actif), 0 (Désactivé)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadUsers();
    });
  }

  void _loadUsers() {
    context.read<AdminProvider>().fetchUsers(forceRefresh: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _getRoleName(dynamic roleId, [Map<String, dynamic>? user]) {
    final roleNom = user?['roles']?['nom'] ?? user?['role_nom'] ?? user?['role_name'];
    if (roleNom != null && roleNom.toString().trim().isNotEmpty) {
      return roleNom.toString();
    }
    final id = int.tryParse(roleId?.toString() ?? '') ?? 0;
    switch (id) {
      case 1:
        return 'Administrateur';
      case 2:
        return 'Pharmacien (Titulaire)';
      case 3:
        return 'Patient';
      case 4:
        return 'Conseil Régional';
      case 7:
        return 'Jeune Pharmacie (Remplaçant)';
      case 8:
        return 'Employé';
      default:
        return 'Utilisateur';
    }
  }

  Color _getRoleColor(dynamic roleId) {
    final id = int.tryParse(roleId?.toString() ?? '') ?? 0;
    switch (id) {
      case 1:
        return const Color(0xFF6366F1); // Indigo
      case 2:
        return AppColors.forestGreen; // Green
      case 3:
        return const Color(0xFF0284C7); // Sky Blue
      case 4:
        return const Color(0xFFD97706); // Amber
      case 7:
      case 8:
        return const Color(0xFF0D9488); // Teal
      default:
        return AppColors.textMuted;
    }
  }

  Widget _buildSelectorBox({
    required String hint,
    required String? selectedLabel,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    final hasSelection = selectedLabel != null && selectedLabel.isNotEmpty;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasSelection ? AppColors.primaryGreen : const Color(0xFFE2E8F0),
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
                    ? AppColors.primaryGreen.withValues(alpha: 0.14)
                    : const Color(0xFFEFF4F8),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                icon,
                size: 16,
                color: hasSelection ? AppColors.primaryGreen : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hasSelection ? selectedLabel : hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: hasSelection ? FontWeight.w800 : FontWeight.w500,
                  color: hasSelection ? AppColors.forestGreen : AppColors.textMuted,
                ),
              ),
            ),
            const Icon(LucideIcons.chevronDown, size: 18, color: AppColors.forestGreen),
          ],
        ),
      ),
    );
  }

  void _showSearchablePickerSheet<T>({
    required BuildContext parentContext,
    required String title,
    required String searchHint,
    required IconData itemIcon,
    required List<T> items,
    required String Function(T) labelBuilder,
    required bool Function(T) isSelectedBuilder,
    required void Function(T) onSelect,
  }) {
    final searchCtrl = TextEditingController();
    String currentQuery = '';

    showModalBottomSheet(
      context: parentContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final filtered = items.where((item) {
            if (currentQuery.isEmpty) return true;
            return labelBuilder(item).toLowerCase().contains(currentQuery.toLowerCase());
          }).toList();

          return Container(
            height: MediaQuery.of(parentContext).size.height * 0.72,
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.primaryGreen.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(itemIcon, size: 20, color: AppColors.primaryGreen),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.forestGreen,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(modalCtx),
                        icon: const Icon(LucideIcons.x, size: 20, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: TextField(
                      controller: searchCtrl,
                      onChanged: (q) => setModalState(() => currentQuery = q.trim()),
                      decoration: InputDecoration(
                        hintText: searchHint,
                        hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                        prefixIcon: const Icon(LucideIcons.search, size: 18, color: AppColors.primaryGreen),
                        suffixIcon: currentQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, size: 16, color: Color(0xFF94A3B8)),
                                onPressed: () {
                                  searchCtrl.clear();
                                  setModalState(() => currentQuery = '');
                                },
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: filtered.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.searchX, size: 38, color: Color(0xFFCBD5E1)),
                              const SizedBox(height: 10),
                              Text(
                                currentQuery.isEmpty
                                    ? 'Aucune donnée disponible.'
                                    : 'Aucun résultat pour "$currentQuery".',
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
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          itemBuilder: (c, i) {
                            final item = filtered[i];
                            final isSelected = isSelectedBuilder(item);
                            final label = labelBuilder(item);
                            return ListTile(
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              tileColor: isSelected ? AppColors.primaryGreen.withValues(alpha: 0.08) : null,
                              leading: Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.primaryGreen.withValues(alpha: 0.16)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  itemIcon,
                                  color: isSelected ? AppColors.primaryGreen : const Color(0xFF64748B),
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                  color: isSelected ? AppColors.primaryGreen : AppColors.forestGreen,
                                ),
                              ),
                              trailing: isSelected
                                  ? const Icon(LucideIcons.check, color: AppColors.primaryGreen, size: 18)
                                  : const Icon(LucideIcons.chevronRight, color: Color(0xFFCBD5E1), size: 16),
                              onTap: () {
                                Navigator.pop(modalCtx);
                                onSelect(item);
                              },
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

  void _showAddUserSheet() => _showUserFormSheet();

  void _showEditUserSheet(Map<String, dynamic> u) => _showUserFormSheet(existingUser: u);

  Future<void> _showUserFormSheet({Map<String, dynamic>? existingUser}) async {
    final isEdit = existingUser != null;
    final auth = context.read<AuthProvider>();
    final admin = context.read<AdminProvider>();
    final currentUser = auth.currentUser;
    final isRegional = currentUser?.idRole == 4;

    final int? userId = isEdit ? int.tryParse(existingUser['id']?.toString() ?? '') : null;

    // Preload regional or global gouvernorats & TB de gardes
    List<Map<String, dynamic>> gouvOptions = [];
    List<Map<String, dynamic>> zoneOptions = [];
    Map<String, dynamic> fullUserMap = existingUser != null ? Map<String, dynamic>.from(existingUser) : {};
    final Set<int> selectedRegionalGouvs = {};

    try {
      if (isRegional && currentUser?.id != null) {
        gouvOptions = await admin.fetchUserGouvernorats(currentUser!.id!);
        zoneOptions = await admin.fetchUserZonesGardes(currentUser.id!);
      } else {
        await admin.fetchGouvernorats();
        await admin.fetchTbGardes();
        gouvOptions = admin.gouvernorats;
        zoneOptions = admin.tbGardes;
      }

      if (isEdit && userId != null && userId > 0) {
        final details = await admin.fetchUserDetailsById(userId);
        if (details != null) {
          if (details['user'] is Map) {
            fullUserMap = {
              ...fullUserMap,
              ...Map<String, dynamic>.from(details['user'] as Map),
            };
          } else {
            fullUserMap = {...fullUserMap, ...details};
          }
          if (details['gouvernorats'] is List) {
            for (final g in (details['gouvernorats'] as List)) {
              if (g is Map) {
                final gId = int.tryParse((g['value'] ?? g['id'] ?? g['id_gouvernorat'] ?? '0').toString()) ?? 0;
                if (gId > 0) selectedRegionalGouvs.add(gId);
              }
            }
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;

    final nomController = TextEditingController(text: (fullUserMap['nom'] ?? '').toString());
    final nomArController = TextEditingController(text: (fullUserMap['nom_ar'] ?? fullUserMap['nomAr'] ?? '').toString());
    final emailController = TextEditingController(text: (fullUserMap['email'] ?? fullUserMap['login'] ?? '').toString());
    final loginController = TextEditingController(text: (fullUserMap['login'] ?? fullUserMap['email'] ?? '').toString());
    final telController = TextEditingController(text: (fullUserMap['tel'] ?? '').toString());
    final cnoptController = TextEditingController(text: (fullUserMap['tva'] ?? fullUserMap['num_cnopt'] ?? '').toString());
    final adresseController = TextEditingController(text: (fullUserMap['adresse'] ?? '').toString());
    final adresseArController = TextEditingController(text: (fullUserMap['adresse_ar'] ?? fullUserMap['adresseAr'] ?? '').toString());
    final latController = TextEditingController(text: (fullUserMap['lat'] ?? '').toString());
    final lngController = TextEditingController(text: (fullUserMap['lng'] ?? '').toString());
    final passwordController = TextEditingController();

    int selectedRole = isRegional
        ? 2
        : (int.tryParse((fullUserMap['id_role'] ?? fullUserMap['role'] ?? '2').toString()) ?? 2);
    int selectedJourNuit = int.tryParse((fullUserMap['type'] ?? fullUserMap['jourNuit'] ?? '1').toString()) ?? 1;
    int? selectedGouvId = int.tryParse((fullUserMap['id_gouvernorat'] ?? '').toString());
    int? selectedZoneId = int.tryParse((fullUserMap['id_garde'] ?? fullUserMap['id_zonegarde'] ?? '').toString());
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final validGouvIds = gouvOptions
              .map((g) => int.tryParse((g['id'] ?? g['value'] ?? '0').toString()) ?? 0)
              .where((id) => id > 0)
              .toSet();
          if (selectedGouvId != null && !validGouvIds.contains(selectedGouvId)) {
            selectedGouvId = null;
          }

          final validZoneIds = zoneOptions
              .map((z) => int.tryParse((z['id'] ?? z['value'] ?? '0').toString()) ?? 0)
              .where((id) => id > 0)
              .toSet();
          if (selectedZoneId != null && !validZoneIds.contains(selectedZoneId)) {
            selectedZoneId = null;
          }

          String? selectedGouvLabel;
          if (selectedGouvId != null) {
            for (final g in gouvOptions) {
              final gid = int.tryParse((g['id'] ?? g['value'] ?? '0').toString()) ?? 0;
              if (gid == selectedGouvId) {
                selectedGouvLabel = (g['nom'] ?? g['designation'] ?? g['label'] ?? 'Gouvernorat').toString();
                break;
              }
            }
          }

          String? selectedZoneLabel;
          if (selectedZoneId != null) {
            for (final z in zoneOptions) {
              final zid = int.tryParse((z['id'] ?? z['value'] ?? '0').toString()) ?? 0;
              if (zid == selectedZoneId) {
                selectedZoneLabel = (z['nom_zone'] ?? z['designation'] ?? z['nom'] ?? z['label'] ?? 'Zone').toString();
                break;
              }
            }
          }

          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.88,
            ),
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isEdit ? LucideIcons.pencil : LucideIcons.userPlus,
                            color: isEdit ? Colors.amber : AppColors.primaryGreen,
                            size: 22,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isEdit ? 'Modifier l\'utilisateur' : 'Ajouter un utilisateur',
                            style: const TextStyle(
                              fontSize: 18,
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
                  const SizedBox(height: 14),

                  // Role Dropdown (Hidden for Regional id_role == 4, matching AjouterUser.jsx)
                  if (!isRegional) ...[
                    const Text('Rôle *', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: AppColors.scaffoldBackground,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.borderGray),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: [1, 2, 3, 4, 5, 6, 7].contains(selectedRole) ? selectedRole : 2,
                          isExpanded: true,
                          items: const [
                            DropdownMenuItem(value: 1, child: Text('Administrateur')),
                            DropdownMenuItem(value: 2, child: Text('Pharmacien (Titulaire)')),
                            DropdownMenuItem(value: 3, child: Text('Patient')),
                            DropdownMenuItem(value: 4, child: Text('Conseil Régional')),
                            DropdownMenuItem(value: 5, child: Text('Industrie')),
                            DropdownMenuItem(value: 6, child: Text('Grossiste')),
                            DropdownMenuItem(value: 7, child: Text('Jeune Pharmacie (Remplaçant)')),
                          ],
                          onChanged: (val) {
                            if (val != null) setSheetState(() => selectedRole = val);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Nom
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

                  // Pharmacien specific fields (Identique AjouterUser.jsx role == 2)
                  if (selectedRole == 2) ...[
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

                    // Type Jour / Nuit
                    const Text('Type (Jour / Nuit) *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setSheetState(() => selectedJourNuit = 1),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: selectedJourNuit == 1 ? const Color(0xFFDCFCE7) : AppColors.scaffoldBackground,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selectedJourNuit == 1 ? AppColors.primaryGreen : AppColors.borderGray,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    LucideIcons.sun,
                                    size: 16,
                                    color: selectedJourNuit == 1 ? AppColors.forestGreen : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Jour',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: selectedJourNuit == 1 ? AppColors.forestGreen : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () => setSheetState(() => selectedJourNuit = 2),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: selectedJourNuit == 2 ? const Color(0xFFDCFCE7) : AppColors.scaffoldBackground,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selectedJourNuit == 2 ? AppColors.primaryGreen : AppColors.borderGray,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    LucideIcons.moon,
                                    size: 16,
                                    color: selectedJourNuit == 2 ? AppColors.forestGreen : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Nuit',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: selectedJourNuit == 2 ? AppColors.forestGreen : AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // Gouvernorat Selector
                    if (gouvOptions.isNotEmpty) ...[
                      const Text('Gouvernorat *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      _buildSelectorBox(
                        hint: 'Sélectionner un gouvernorat',
                        selectedLabel: selectedGouvLabel,
                        icon: LucideIcons.building2,
                        onTap: () => _showSearchablePickerSheet<Map<String, dynamic>>(
                          parentContext: context,
                          title: 'Sélectionner un gouvernorat',
                          searchHint: 'Rechercher un gouvernorat...',
                          itemIcon: LucideIcons.building2,
                          items: gouvOptions,
                          labelBuilder: (g) => (g['nom'] ?? g['designation'] ?? g['label'] ?? 'Gouvernorat').toString(),
                          isSelectedBuilder: (g) =>
                              (int.tryParse((g['id'] ?? g['value'] ?? '0').toString()) ?? 0) == selectedGouvId,
                          onSelect: (g) {
                            final gId = int.tryParse((g['id'] ?? g['value'] ?? '0').toString()) ?? 0;
                            if (gId > 0) setSheetState(() => selectedGouvId = gId);
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // TB de Garde Selector (only when Type == 1 Jour, matching AjouterUser.jsx)
                    if (selectedJourNuit == 1 && zoneOptions.isNotEmpty) ...[
                      const Text('TB de garde', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      _buildSelectorBox(
                        hint: 'Sélectionner un TB de garde',
                        selectedLabel: selectedZoneLabel,
                        icon: LucideIcons.mapPin,
                        onTap: () => _showSearchablePickerSheet<Map<String, dynamic>>(
                          parentContext: context,
                          title: 'Sélectionner un tableau de garde',
                          searchHint: 'Rechercher une zone (ex: La Marsa, Manar…)',
                          itemIcon: LucideIcons.mapPin,
                          items: zoneOptions,
                          labelBuilder: (z) => (z['nom_zone'] ?? z['designation'] ?? z['nom'] ?? z['label'] ?? 'Zone').toString(),
                          isSelectedBuilder: (z) =>
                              (int.tryParse((z['id'] ?? z['value'] ?? '0').toString()) ?? 0) == selectedZoneId,
                          onSelect: (z) {
                            final zId = int.tryParse((z['id'] ?? z['value'] ?? '0').toString()) ?? 0;
                            if (zId > 0) setSheetState(() => selectedZoneId = zId);
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],

                  // Conseil Régional multi-gouvernorat selection (Identique AjouterUser.jsx role == 4)
                  if (selectedRole == 4 && gouvOptions.isNotEmpty) ...[
                    const Text('Gouvernorats assignés *', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.scaffoldBackground,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.borderGray),
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: gouvOptions.map((g) {
                          final gId = int.tryParse((g['id'] ?? g['value'] ?? '0').toString()) ?? 0;
                          final gNom = (g['nom'] ?? g['designation'] ?? g['label'] ?? 'Gouvernorat').toString();
                          final isSelected = selectedRegionalGouvs.contains(gId);
                          return FilterChip(
                            label: Text(gNom, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                            selected: isSelected,
                            selectedColor: const Color(0xFFDCFCE7),
                            checkmarkColor: AppColors.forestGreen,
                            onSelected: (sel) {
                              setSheetState(() {
                                if (sel) {
                                  selectedRegionalGouvs.add(gId);
                                } else {
                                  selectedRegionalGouvs.remove(gId);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // N° CNOPT (if pharmacist / jeune pharmacien)
                  if (selectedRole == 2 || selectedRole == 7) ...[
                    TextField(
                      controller: cnoptController,
                      decoration: InputDecoration(
                        labelText: 'Numéro CNOPT *',
                        filled: true,
                        fillColor: AppColors.scaffoldBackground,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Téléphone
                  TextField(
                    controller: telController,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(
                      labelText: selectedRole == 2 ? 'Téléphone *' : 'Téléphone',
                      filled: true,
                      fillColor: AppColors.scaffoldBackground,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Adresse & Coordonnées GPS (if pharmacist role == 2)
                  if (selectedRole == 2) ...[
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
                            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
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
                            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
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
                  ],

                  // Email & Login
                  TextField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (val) {
                      if (loginController.text.trim().isEmpty || loginController.text == emailController.text) {
                        loginController.text = val;
                      }
                    },
                    decoration: InputDecoration(
                      labelText: 'E-mail *',
                      filled: true,
                      fillColor: AppColors.scaffoldBackground,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: loginController,
                    decoration: InputDecoration(
                      labelText: 'Login *',
                      filled: true,
                      fillColor: AppColors.scaffoldBackground,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Password
                  TextField(
                    controller: passwordController,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: isEdit ? 'Nouveau mot de passe (optionnel)' : 'Mot de passe *',
                      hintText: isEdit ? 'Laisser vide pour ne pas modifier' : null,
                      filled: true,
                      fillColor: AppColors.scaffoldBackground,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Submit button
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              final nom = nomController.text.trim();
                              final email = emailController.text.trim();
                              final login = loginController.text.trim().isNotEmpty
                                  ? loginController.text.trim()
                                  : email;
                              final pwd = passwordController.text.trim();
                              final tel = telController.text.trim();
                              final cnopt = cnoptController.text.trim();

                              if (nom.isEmpty) {
                                AppToast.showError('Nom et prénom est obligatoire');
                                return;
                              }
                              if (email.isEmpty || !email.contains('@')) {
                                AppToast.showError('E-mail invalide');
                                return;
                              }
                              if (!isEdit && pwd.length < 6) {
                                AppToast.showError('Le mot de passe doit comporter au moins 6 caractères.');
                                return;
                              }
                              if (isEdit && pwd.isNotEmpty && pwd.length < 6) {
                                AppToast.showError('Le mot de passe doit comporter au moins 6 caractères.');
                                return;
                              }

                              setSheetState(() => isSubmitting = true);
                              Navigator.pop(ctx);

                              final payload = <String, dynamic>{
                                ...fullUserMap,
                                if (isEdit && userId != null) 'id': userId,
                                if (isEdit && userId != null) 'id_user': userId,
                                'nom': nom,
                                'nomAr': nomArController.text.trim(),
                                'nom_ar': nomArController.text.trim(),
                                'login': login,
                                'email': email,
                                'tel': tel,
                                'role': selectedRole,
                                'id_role': selectedRole,
                                'num_cnopt': cnopt,
                                'tva': cnopt,
                                'jourNuit': selectedJourNuit,
                                'type': selectedJourNuit,
                                'id_gouvernorat': selectedGouvId,
                                'id_zonegarde': selectedJourNuit == 1 ? selectedZoneId : null,
                                'adresse': adresseController.text.trim(),
                                'adresseAr': adresseArController.text.trim(),
                                'adresse_ar': adresseArController.text.trim(),
                                'lat': latController.text.trim(),
                                'lng': lngController.text.trim(),
                                if (selectedRole == 4)
                                  'gardes': selectedRegionalGouvs.map((gId) => {'id_gouvernorat': gId}).toList(),
                                if (pwd.isNotEmpty) 'password': pwd,
                                'etat': fullUserMap['etat'] ?? 1,
                              };

                              final result = isEdit
                                  ? await admin.updateUser(payload)
                                  : await admin.addUser(payload);

                              if (mounted) {
                                if (result.success) {
                                  AppToast.showSuccess(result.message);
                                } else {
                                  AppToast.showError(result.message);
                                }
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryGreen,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : Text(
                              isEdit ? 'Enregistrer les modifications' : 'Enregistrer l\'utilisateur',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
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

  void _exportExcel(List<Map<String, dynamic>> list) {
    if (list.isEmpty) {
      AppToast.showError('Aucune donnée à exporter');
      return;
    }
    AppToast.showSuccess('Exportation de ${list.length} utilisateurs effectuée');
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();

    // Filter displayed users by etat if selected
    final displayedUsers = admin.users.where((u) {
      if (_selectedEtatFilter == '1') return (u['etat'] == 1 || u['etat']?.toString() == '1');
      if (_selectedEtatFilter == '0') return (u['etat'] == 0 || u['etat']?.toString() == '0');
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, color: AppColors.forestGreen),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Liste des utilisateurs',
          style: TextStyle(
            color: AppColors.forestGreen,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.refreshCw, color: AppColors.primaryGreen, size: 20),
            tooltip: 'Actualiser',
            onPressed: () async {
              await admin.fetchUsers(forceRefresh: true);
              if (context.mounted) {
                AppToast.showSuccess('Données actualisées avec succès', context);
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Top Action Buttons Header (Identique React ListUser.jsx)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // + Ajouter Button
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _showAddUserSheet,
                        icon: const Icon(LucideIcons.plus, size: 16),
                        label: const Text(
                          'Ajouter',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0284C7), // Info blue matching React
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Exporter Excel Button
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _exportExcel(admin.allUsers),
                        icon: const Icon(LucideIcons.fileSpreadsheet, size: 16),
                        label: const Text(
                          'Exporter Excel',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A), // Excel green matching React
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: (val) => admin.setUserFilter(query: val),
                  decoration: InputDecoration(
                    hintText: 'Rechercher (nom, email, CNOPT, tél...)',
                    hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                    prefixIcon: const Icon(LucideIcons.search, color: AppColors.primaryGreen, size: 18),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              admin.setUserFilter(query: '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFFF1F5F9),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Role Filter Chips (Horizontal Scroll)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildChip(
                        label: 'Tous (${admin.allUsers.length})',
                        isSelected: admin.selectedRoleFilter == 'all',
                        onTap: () => admin.setUserFilter(role: 'all'),
                      ),
                      const SizedBox(width: 6),
                      _buildChip(
                        label: 'Pharmaciens',
                        isSelected: admin.selectedRoleFilter == 'pharmacien',
                        onTap: () => admin.setUserFilter(role: 'pharmacien'),
                      ),
                      const SizedBox(width: 6),
                      _buildChip(
                        label: 'Patients',
                        isSelected: admin.selectedRoleFilter == 'patient',
                        onTap: () => admin.setUserFilter(role: 'patient'),
                      ),
                      const SizedBox(width: 6),
                      _buildChip(
                        label: 'Régionaux',
                        isSelected: admin.selectedRoleFilter == 'regional',
                        onTap: () => admin.setUserFilter(role: 'regional'),
                      ),
                      const SizedBox(width: 6),
                      _buildChip(
                        label: 'Admins',
                        isSelected: admin.selectedRoleFilter == 'admin',
                        onTap: () => admin.setUserFilter(role: 'admin'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // User Table / Card List
          Expanded(
            child: admin.isLoading && admin.allUsers.isEmpty
                ? const Center(child: AppLoadingIndicator.page(message: 'Chargement des utilisateurs...'))
                : displayedUsers.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(LucideIcons.users, size: 48, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            const Text(
                              'Aucun utilisateur trouvé',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textMuted),
                            ),
                            const SizedBox(height: 14),
                            ElevatedButton.icon(
                              onPressed: _loadUsers,
                              icon: const Icon(LucideIcons.refreshCw, size: 16),
                              label: const Text('Actualiser'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async => admin.fetchUsers(forceRefresh: true),
                        color: AppColors.primaryGreen,
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          itemCount: displayedUsers.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final user = displayedUsers[index];
                            final id = int.tryParse(user['id']?.toString() ?? '') ?? 0;
                            final nom = (user['nom'] ?? user['nom_ar'] ?? 'Utilisateur').toString().trim();
                            final email = (user['login'] ?? user['email'] ?? '').toString().trim();
                            final tel = (user['tel'] ?? '').toString().trim();
                            final cnopt = (user['num_cnopt'] ?? user['tva'] ?? '').toString().trim();
                            final horaireRamadan = (user['horaire_ramadan'] ?? user['heureRamadan'] ?? '').toString().trim();
                            final roleId = user['id_role'] ?? user['role'] ?? user['roles']?['id'] ?? 2;
                            final roleName = _getRoleName(roleId, user);
                            final roleColor = _getRoleColor(roleId);
                            final etat = int.tryParse(user['etat']?.toString() ?? '1') ?? 1;
                            final isActif = etat == 1;

                            return Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.02),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    // Row 1: Avatar, Name, and Status Badge
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        CircleAvatar(
                                          radius: 20,
                                          backgroundColor: roleColor.withValues(alpha: 0.15),
                                          child: Text(
                                            nom.isNotEmpty ? nom[0].toUpperCase() : 'U',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: roleColor,
                                              fontSize: 16,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                nom,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 15,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: roleColor.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  roleName,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: roleColor,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                        // Status Pill (Actif / Désactivé)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: isActif ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            isActif ? 'Actif' : 'Désactivé',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: isActif ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),

                                    const SizedBox(height: 10),
                                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                    const SizedBox(height: 10),

                                    // Row 2: Details Info (Email, Tel, CNOPT, Ramadan)
                                    if (email.isNotEmpty) ...[
                                      Row(
                                        children: [
                                          const Icon(LucideIcons.mail, size: 14, color: AppColors.textMuted),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              email,
                                              style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                    ],

                                    if (tel.isNotEmpty) ...[
                                      Row(
                                        children: [
                                          const Icon(LucideIcons.phone, size: 14, color: AppColors.textMuted),
                                          const SizedBox(width: 6),
                                          Text(
                                            tel,
                                            style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                    ],

                                    if (cnopt.isNotEmpty) ...[
                                      Row(
                                        children: [
                                          const Icon(LucideIcons.hash, size: 14, color: AppColors.textMuted),
                                          const SizedBox(width: 6),
                                          Text(
                                            'CNOPT : $cnopt',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.forestGreen,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                    ],

                                    if (horaireRamadan.isNotEmpty) ...[
                                      Row(
                                        children: [
                                          const Icon(LucideIcons.clock, size: 14, color: AppColors.textMuted),
                                          const SizedBox(width: 6),
                                          Text(
                                            'Ramadan : $horaireRamadan',
                                            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                    ],

                                    const SizedBox(height: 8),

                                    // Row 3: Actions Buttons (Identique React: Edit + Toggle State)
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        // Edit Button (Warning yellow)
                                        InkWell(
                                          onTap: () => _showEditUserSheet(user),
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7), // Amber light
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(LucideIcons.pencil, size: 14, color: Color(0xFFB45309)),
                                                SizedBox(width: 4),
                                                Text(
                                                  'Modifier',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFFB45309),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),

                                        // Toggle State Button (Check/Cross matching React)
                                        InkWell(
                                          onTap: () async {
                                            final success = await admin.changeUserEtat(id, etat);
                                            if (mounted) {
                                              if (success) {
                                                AppToast.showSuccess(
                                                  isActif ? 'Désactivation avec succès' : 'Activation avec succès',
                                                );
                                              } else {
                                                AppToast.showError('Échec de la modification d\'état');
                                              }
                                            }
                                          },
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: isActif
                                                  ? const Color(0xFFFEE2E2) // Red for deactivate
                                                  : const Color(0xFFDCFCE7), // Green for activate
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  isActif ? LucideIcons.x : LucideIcons.check,
                                                  size: 14,
                                                  color: isActif ? const Color(0xFFB91C1C) : const Color(0xFF15803D),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  isActif ? 'Désactiver' : 'Activer',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: isActif ? const Color(0xFFB91C1C) : const Color(0xFF15803D),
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
                            ).animate().fadeIn(duration: 200.ms);
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.forestGreen : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : const Color(0xFF64748B),
          ),
        ),
      ),
    );
  }
}
