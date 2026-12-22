import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/providers/patient_provider.dart';
import '../../../../core/providers/traitement_provider.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/utils/app_toast.dart';

/// Affiche la photo du médicament et un bouton « Comment le prendre »
/// redirigeant directement vers sa vidéo dans Éducation thérapeutique.
Future<void> showMedicamentEducationSheet(
  BuildContext context,
  Map<String, dynamic> treatmentItem,
) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _MedicamentEducationSheetContent(
      treatmentItem: treatmentItem,
    ),
  );
}

class _MedicamentEducationSheetContent extends StatefulWidget {
  final Map<String, dynamic> treatmentItem;

  const _MedicamentEducationSheetContent({required this.treatmentItem});

  @override
  State<_MedicamentEducationSheetContent> createState() =>
      _MedicamentEducationSheetContentState();
}

class _MedicamentEducationSheetContentState
    extends State<_MedicamentEducationSheetContent> {
  bool _isLoading = true;
  Map<String, dynamic>? _medDetails;
  Map<String, dynamic>? _associatedTraitement;

  @override
  void initState() {
    super.initState();
    _loadEducationData();
  }

  dynamic _resolveMedicamentId() {
    final item = widget.treatmentItem;
    final nested = item['medicaments'] is Map
        ? Map<String, dynamic>.from(item['medicaments'] as Map)
        : <String, dynamic>{};
    return item['id_medicament'] ?? item['medicamentId'] ?? nested['id'];
  }

  Future<void> _loadEducationData() async {
    final medId = _resolveMedicamentId();
    final auth = context.read<AuthProvider>();
    final patientProvider = context.read<PatientProvider>();
    final traitementProvider = context.read<TraitementProvider>();

    Map<String, dynamic>? medData;
    Map<String, dynamic>? traitData;

    if (medId != null) {
      final res = await patientProvider.getMedicamentEducation(medId);
      if (res != null) {
        if (res['medicament'] is Map) {
          medData = Map<String, dynamic>.from(res['medicament'] as Map);
        }
        if (res['traitement'] is Map) {
          traitData = Map<String, dynamic>.from(res['traitement'] as Map);
        }
      }
    }

    // Fallback si le serveur hébergé n'a pas encore redémarré avec getMedicamentEducation :
    // charger/chercher dans les traitements associés au patient via TraitementProvider
    if (traitData == null) {
      if (traitementProvider.traitements.isEmpty) {
        try {
          await traitementProvider.fetchTraitements(
            patientId: auth.currentUser?.id,
            idRole: auth.currentUser?.idRole,
          );
        } catch (_) {}
      }

      if (traitementProvider.traitements.isNotEmpty) {
        final item = widget.treatmentItem;
        final nested = item['medicaments'] is Map
            ? Map<String, dynamic>.from(item['medicaments'] as Map)
            : <String, dynamic>{};
        final prodNorm = (nested['produit'] ?? item['produit'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final dciNorm = (nested['dci'] ?? item['dci'] ?? '')
            .toString()
            .trim()
            .toLowerCase();

        // Extraire mots-clés utiles (nom de marque, forme galénique: sirop, spray, comprimé, etc.)
        final words = prodNorm
            .split(RegExp(r'[\s,./()\-]+'))
            .where((w) => w.length >= 4)
            .toList();

        for (final t in traitementProvider.traitements) {
          if (t is! Map) continue;
          final tMap = Map<String, dynamic>.from(t);
          final tName = (tMap['nom'] ?? '').toString().toLowerCase();
          final tKeywords = (tMap['keywords'] ?? '').toString().toLowerCase();
          final catName = (tMap['categories'] is Map
                  ? (tMap['categories']['nom'] ?? '')
                  : '')
              .toString()
              .toLowerCase();
          final haystack = '$tName $tKeywords $catName';

          final bool exactMatch = (prodNorm.isNotEmpty && haystack.contains(prodNorm)) ||
              (dciNorm.isNotEmpty && haystack.contains(dciNorm));
          final bool wordMatch =
              words.any((w) => haystack.contains(w));

          if (exactMatch || wordMatch) {
            traitData = tMap;
            break;
          }
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _medDetails = medData;
      _associatedTraitement = traitData;
      _isLoading = false;
    });
  }

  Widget _buildProductImage(String? rawImage, dynamic medId) {
    final img = (rawImage ?? '').trim();
    if (img.isEmpty || img.toLowerCase() == 'null') {
      // Fallback sur l'endpoint existant GET /medicament/image/:id
      if (medId != null && medId.toString().trim().isNotEmpty && medId.toString() != '0') {
        final imgUrl = '${AppConstants.backBaseUrl}medicament/image/$medId';
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.network(
            imgUrl,
            height: 200,
            width: double.infinity,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _buildPlaceholderImage(),
          ),
        );
      }
      return _buildPlaceholderImage();
    }

    // 1. URL http/https ou chemin relatif serveur
    if (img.startsWith('http://') || img.startsWith('https://')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Image.network(
          img,
          height: 200,
          width: double.infinity,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _buildPlaceholderImage(),
        ),
      );
    }

    // 2. Base64 data URI ou base64 brut
    if (img.startsWith('data:image') || img.length > 200) {
      try {
        final base64Part = img.contains(',') ? img.split(',').last : img;
        final Uint8List bytes = base64Decode(
          base64Part.replaceAll(RegExp(r'\s+'), ''),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.memory(
            bytes,
            height: 200,
            width: double.infinity,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => _buildPlaceholderImage(),
          ),
        );
      } catch (_) {
        return _buildPlaceholderImage();
      }
    }

    // 3. Nom de fichier relatif sur le serveur
    final cleanPath = img.startsWith('/') ? img.substring(1) : img;
    final fullUrl = '${AppConstants.backBaseUrl}$cleanPath';
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Image.network(
        fullUrl,
        height: 200,
        width: double.infinity,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => _buildPlaceholderImage(),
      ),
    );
  }

  Widget _buildPlaceholderImage() {
    return Container(
      height: 165,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCFCE7)),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(LucideIcons.pill, size: 42, color: AppColors.primaryGreen),
          SizedBox(height: 8),
          Text(
            'Aucune image disponible pour ce médicament',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.treatmentItem;
    final nested = item['medicaments'] is Map
        ? Map<String, dynamic>.from(item['medicaments'] as Map)
        : <String, dynamic>{};

    final produit = (_medDetails?['produit'] ??
            nested['produit'] ??
            item['produit'] ??
            'Médicament')
        .toString()
        .trim();
    final dci = (_medDetails?['dci'] ?? nested['dci'] ?? item['dci'] ?? '')
        .toString()
        .trim();
    final posologie = (item['posologie'] ?? '').toString().trim();
    final duree = (item['duree'] ?? '').toString().trim();
    final rawImage =
        (_medDetails?['image'] ?? nested['image'] ?? item['image'])?.toString();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).padding.bottom + 18,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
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
              Expanded(
                child: Text(
                  produit,
                  style: const TextStyle(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.forestGreen,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(LucideIcons.x, size: 20, color: Color(0xFF94A3B8)),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          if (dci.isNotEmpty && dci != '-') ...[
            const SizedBox(height: 3),
            Text(
              'DCI : $dci',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryGreenDark,
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_isLoading)
            const SizedBox(
              height: 170,
              child: Center(
                child: CircularProgressIndicator(
                  color: AppColors.primaryGreen,
                  strokeWidth: 3,
                ),
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: _buildProductImage(rawImage, _resolveMedicamentId()),
            ),
          if (posologie.isNotEmpty || duree.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (posologie.isNotEmpty && posologie != '-')
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Text(
                      'Posologie: $posologie',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.forestGreen,
                      ),
                    ),
                  ),
                if (duree.isNotEmpty && duree != '-')
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$duree jours',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isLoading
                  ? null
                  : () {
                      final trait = _associatedTraitement;
                      if (trait != null) {
                        Navigator.pop(context);
                        Navigator.pushNamed(
                          context,
                          AppRoutes.detailsTraitement,
                          arguments: trait,
                        );
                      } else {
                        AppToast.showInfo(
                          'Aucune vidéo associée à ce médicament pour le moment',
                          context,
                        );
                      }
                    },
              icon: const Icon(LucideIcons.circlePlay, size: 20),
              label: const Text(
                'Comment le prendre',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGreen,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
