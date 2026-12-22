import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_loading_indicator.dart';

class AdminDeclarantScansScreen extends StatefulWidget {
  const AdminDeclarantScansScreen({super.key});

  @override
  State<AdminDeclarantScansScreen> createState() =>
      _AdminDeclarantScansScreenState();
}

class _AdminDeclarantScansScreenState extends State<AdminDeclarantScansScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AdminProvider>().fetchDeclarantScans(forceRefresh: true);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Uint8List? _decodeBase64Capture(dynamic raw) {
    if (raw == null) return null;
    var str = raw.toString().trim();
    if (str.isEmpty || str.toLowerCase() == 'null') return null;
    final commaIdx = str.indexOf(',');
    if (str.startsWith('data:image') && commaIdx != -1) {
      str = str.substring(commaIdx + 1).trim();
    }
    try {
      return base64Decode(str);
    } catch (_) {
      return null;
    }
  }

  String _formatDateTime(dynamic rawDate) {
    if (rawDate == null) return '—';
    final parsed = DateTime.tryParse(rawDate.toString());
    if (parsed == null) return rawDate.toString();
    return DateFormat('dd/MM/yyyy HH:mm').format(parsed.toLocal());
  }

  Color _getRoleColor(dynamic roleId) {
    final id = int.tryParse(roleId?.toString() ?? '') ?? 0;
    switch (id) {
      case 1:
      case 6:
        return const Color(0xFF6366F1);
      case 2:
        return AppColors.forestGreen;
      case 3:
        return const Color(0xFF0284C7);
      case 4:
        return const Color(0xFFD97706);
      case 7:
      case 8:
        return const Color(0xFF0D9488);
      default:
        return const Color(0xFF475569);
    }
  }

  void _showCaptureDialog(Map<String, dynamic> row, Uint8List? bytes) {
    final userName = (row['user_nom'] ?? 'Utilisateur').toString();
    final roleName = (row['role_nom'] ?? 'Utilisateur').toString();
    final dateStr = _formatDateTime(row['date_scan'] ?? row['createdAt']);
    final codeBarre = (row['code_barre'] ?? '').toString().trim();
    final typeScan = (row['type_scan'] ?? '').toString().trim();
    final message = (row['message'] ?? '').toString().trim();

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          userName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.forestGreen,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$roleName · $dateStr',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (bytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 340),
                    width: double.infinity,
                    color: const Color(0xFF0F172A),
                    child: InteractiveViewer(
                      child: Image.memory(bytes, fit: BoxFit.contain),
                    ),
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Column(
                    children: [
                      Icon(LucideIcons.imageOff, size: 32, color: AppColors.textMuted),
                      SizedBox(height: 8),
                      Text(
                        'Aucune capture disponible',
                        style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              if (codeBarre.isNotEmpty || typeScan.isNotEmpty || message.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (typeScan.isNotEmpty)
                        Text(
                          'Type : ${typeScan.toUpperCase()}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155),
                          ),
                        ),
                      if (codeBarre.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Code-barres : $codeBarre',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      if (message.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            message,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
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
      ),
    );
  }

  Future<void> _confirmDelete(int id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Supprimer la déclaration',
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.forestGreen),
        ),
        content: const Text('Voulez-vous supprimer cette déclaration de scan ?'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final ok = await context.read<AdminProvider>().deleteDeclarantScan(id);
    if (!mounted) return;
    if (ok) {
      AppToast.showSuccess('Déclaration supprimée', context);
    } else {
      AppToast.showError('Erreur lors de la suppression', context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final query = _searchQuery.trim().toLowerCase();
    final scans = admin.declarantScans.where((row) {
      if (query.isEmpty) return true;
      final userNom = (row['user_nom'] ?? '').toString().toLowerCase();
      final roleNom = (row['role_nom'] ?? '').toString().toLowerCase();
      final code = (row['code_barre'] ?? '').toString().toLowerCase();
      final type = (row['type_scan'] ?? '').toString().toLowerCase();
      return userNom.contains(query) ||
          roleNom.contains(query) ||
          code.contains(query) ||
          type.contains(query);
    }).toList();

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft, color: AppColors.forestGreen),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Scans déclarés',
          style: TextStyle(
            color: AppColors.forestGreen,
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              LucideIcons.refreshCw,
              color: AppColors.primaryGreen,
              size: 20,
            ),
            tooltip: 'Actualiser',
            onPressed: () async {
              await admin.fetchDeclarantScans(forceRefresh: true);
              if (context.mounted) {
                AppToast.showSuccess('Liste actualisée', context);
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: Colors.white,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Rechercher (utilisateur, rôle, code-barres...)',
                    hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                    prefixIcon: const Icon(
                      LucideIcons.search,
                      color: AppColors.primaryGreen,
                      size: 18,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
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
                const SizedBox(height: 8),
                Text(
                  '${scans.length} scan(s) déclaré(s)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: admin.isLoading && admin.declarantScans.isEmpty
                ? const Center(child: AppLoadingIndicator())
                : scans.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.scanSearch, size: 48, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            const Text(
                              'Aucun scan déclaré',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 14),
                            ElevatedButton.icon(
                              onPressed: () => admin.fetchDeclarantScans(forceRefresh: true),
                              icon: const Icon(LucideIcons.refreshCw, size: 16),
                              label: const Text('Actualiser'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primaryGreen,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        color: AppColors.primaryGreen,
                        onRefresh: () => admin.fetchDeclarantScans(forceRefresh: true),
                        child: SingleChildScrollView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(14),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.03),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowColor: WidgetStateProperty.all(
                                  const Color(0xFFF1F8EC),
                                ),
                                dataRowMinHeight: 62,
                                dataRowMaxHeight: 72,
                                columnSpacing: 18,
                                horizontalMargin: 14,
                                columns: const [
                                  DataColumn(
                                    label: Text(
                                      'Capture',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  DataColumn(
                                    label: Text(
                                      'Utilisateur',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  DataColumn(
                                    label: Text(
                                      'Rôle',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  DataColumn(
                                    label: Text(
                                      'Date & Heure',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  DataColumn(
                                    label: Text(
                                      'Type / Code',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  DataColumn(
                                    label: Text(
                                      'Actions',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.forestGreen,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ],
                                rows: scans.map((row) {
                                  final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
                                  final userName = (row['user_nom'] ?? 'Utilisateur').toString();
                                  final userEmail = (row['user_email'] ?? '').toString().trim();
                                  final roleName = (row['role_nom'] ?? 'Utilisateur').toString();
                                  final roleColor = _getRoleColor(row['id_role']);
                                  final dateStr = _formatDateTime(
                                    row['date_scan'] ?? row['createdAt'],
                                  );
                                  final typeScan = (row['type_scan'] ?? 'scan').toString();
                                  final codeBarre = (row['code_barre'] ?? '').toString().trim();
                                  final imgBytes = _decodeBase64Capture(row['capture_base64']);

                                  return DataRow(
                                    cells: [
                                      DataCell(
                                        InkWell(
                                          onTap: () => _showCaptureDialog(row, imgBytes),
                                          borderRadius: BorderRadius.circular(10),
                                          child: Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF1F5F9),
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(color: const Color(0xFFE2E8F0)),
                                            ),
                                            clipBehavior: Clip.antiAlias,
                                            child: imgBytes != null
                                                ? Image.memory(imgBytes, fit: BoxFit.cover)
                                                : const Icon(
                                                    LucideIcons.imageOff,
                                                    size: 18,
                                                    color: AppColors.textMuted,
                                                  ),
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              userName,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                            if (userEmail.isNotEmpty)
                                              Text(
                                                userEmail,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: AppColors.textMuted,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      DataCell(
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: roleColor.withValues(alpha: 0.12),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            roleName,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: roleColor,
                                            ),
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          dateStr,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF334155),
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              typeScan.toUpperCase(),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF244082),
                                              ),
                                            ),
                                            if (codeBarre.isNotEmpty)
                                              Text(
                                                codeBarre,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  color: Color(0xFF475569),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      DataCell(
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(
                                                LucideIcons.eye,
                                                size: 18,
                                                color: Color(0xFF0284C7),
                                              ),
                                              tooltip: 'Voir capture',
                                              onPressed: () => _showCaptureDialog(row, imgBytes),
                                            ),
                                            if (id > 0)
                                              IconButton(
                                                icon: const Icon(
                                                  LucideIcons.trash2,
                                                  size: 18,
                                                  color: AppColors.error,
                                                ),
                                                tooltip: 'Supprimer',
                                                onPressed: () => _confirmDelete(id),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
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
