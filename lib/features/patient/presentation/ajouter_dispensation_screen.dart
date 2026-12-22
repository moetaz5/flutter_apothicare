import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/patient_provider.dart';
import '../../../core/providers/traitement_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';

class AjouterDispensationScreen extends StatefulWidget {
  const AjouterDispensationScreen({super.key});

  @override
  State<AjouterDispensationScreen> createState() => _AjouterDispensationScreenState();
}

class _AjouterDispensationScreenState extends State<AjouterDispensationScreen> {
  static const Color _navy = Color(0xFF163820);
  static const Color _green = Color(0xFF71A246);
  static const Color _greenDark = Color(0xFF5D8A38);
  static const Color _bgGrey = Color(0xFFF0F4F8);

  dynamic _selectedMedicament;
  final TextEditingController _posologieController = TextEditingController();
  final TextEditingController _dureeController = TextEditingController();
  final FocusNode _posologieFocusNode = FocusNode();

  DateTime _dateDebut = DateTime.now();
  DateTime? _dateFin;

  final List<Map<String, dynamic>> _finalList = [];
  bool _isSaving = false;
  Map<String, dynamic>? _targetPatient;
  dynamic _targetPatientId;
  bool _argsInitialized = false;
  bool _isMedicamentLocked = false;
  bool _isLoadingScannedData = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_argsInitialized) {
      _argsInitialized = true;
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Map) {
        final hasScannedPayload = args['lockMedicament'] == true ||
            args['product'] != null ||
            args['medicament_name'] != null ||
            args['code_barre'] != null;
        if (args['lockMedicament'] == true || args['product'] != null) {
          _isMedicamentLocked = true;
        }
        if (hasScannedPayload) {
          _isLoadingScannedData = true;
        }
        if (args['patient'] is Map) {
          _targetPatient = Map<String, dynamic>.from(args['patient'] as Map);
        }
        _targetPatientId = args['patientId'] ??
            args['id_patient'] ??
            _targetPatient?['id'] ??
            _targetPatient?['id_patient'] ??
            _targetPatient?['patientId'];
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final patientProvider = context.read<PatientProvider>();
      final auth = context.read<AuthProvider>();
      final pid = _targetPatientId ??
          _targetPatient?['id'] ??
          _targetPatient?['id_patient'] ??
          auth.currentUser?.id;

      try {
        final patientMedsFuture = pid != null
            ? patientProvider.fetchMedicamentsByPatient(pid).catchError((_) {})
            : Future<void>.value();
        final allMedsFuture =
            patientProvider.fetchAllMedicaments().catchError((_) => <dynamic>[]);

        await patientMedsFuture;
        var meds = await allMedsFuture;
        if (meds.isEmpty) {
          meds = patientProvider.allMedicamentsList;
        }

        if (!mounted) return;
        final args = ModalRoute.of(context)?.settings.arguments;
        if (args is Map) {
          final matchedMed = _resolveScannedMedicament(
            args,
            meds,
            patientProvider,
          );
          if (matchedMed != null && mounted) {
            final autoPosologie = _extractPosologieFromScan(args, matchedMed);
            final isPatient =
                auth.currentUser?.isPatient == true || auth.currentUser?.idRole == 3;
            setState(() {
              _selectedMedicament = matchedMed;
              if (autoPosologie.isNotEmpty) {
                _posologieController.text = autoPosologie;
                if (isPatient && _dureeController.text.trim().isEmpty) {
                  _dureeController.text = '2';
                }
              } else if (isPatient) {
                if (_posologieController.text.trim().isEmpty &&
                    _dureeController.text.trim().isEmpty) {
                  _posologieController.text = '2';
                  _dureeController.text = '2';
                } else if (_dureeController.text.trim().isEmpty) {
                  _dureeController.text = '2';
                }
              }
              _recalculateDateFin();
            });
          }
        }
      } finally {
        if (mounted && _isLoadingScannedData) {
          setState(() {
            _isLoadingScannedData = false;
          });
        }
      }
    });
    _posologieFocusNode.addListener(() {
      if (!_posologieFocusNode.hasFocus) {
        final firstPart = _extractPosologieParJour(_posologieController.text);
        if (firstPart.isNotEmpty && _posologieController.text != firstPart) {
          setState(() {
            _posologieController.text = firstPart;
          });
        }
      }
    });
    _recalculateDateFin();
  }

  @override
  void dispose() {
    _posologieFocusNode.dispose();
    _posologieController.dispose();
    _dureeController.dispose();
    super.dispose();
  }

  String _extractPosologieFromScan(Map? payload, dynamic resolvedMed) {
    final rawSources = <dynamic>[
      if (resolvedMed is Map) resolvedMed['prescription'],
      if (payload != null) payload['prescription'],
      if (payload != null && payload['product'] is Map)
        (payload['product'] as Map)['prescription'],
    ];

    String raw = '';
    for (final s in rawSources) {
      final str = (s ?? '').toString().trim();
      if (str.isNotEmpty && str.toLowerCase() != 'null') {
        raw = str;
        break;
      }
    }
    if (raw.isEmpty) return '';

    final lower = raw.toLowerCase();
    // Priorité au motif explicite "<nombre> fois" / "<nombre>x" / "<nombre> prise(s)"
    final explicitMatch = RegExp(
      r'(\d+)\s*(?:fois|x|×|prises?|cp|comprimés?|gélules?|sachets?|gouttes?)',
    ).firstMatch(lower);
    if (explicitMatch != null) {
      final n = int.tryParse(explicitMatch.group(1)!);
      if (n != null && n >= 1 && n <= 24) return n.toString();
    }

    // Sinon premier entier raisonnable (1..24) dans la chaîne
    final anyNum = RegExp(r'\b(\d+)\b').firstMatch(lower);
    if (anyNum != null) {
      final n = int.tryParse(anyNum.group(1)!);
      if (n != null && n >= 1 && n <= 24) return n.toString();
    }

    // Fallback mots français
    if (RegExp(r'\bune\s+fois\b|\bun\s+fois\b').hasMatch(lower)) return '1';
    if (RegExp(r'\bdeux\s+fois\b').hasMatch(lower)) return '2';
    if (RegExp(r'\btrois\s+fois\b').hasMatch(lower)) return '3';
    if (RegExp(r'\bquatre\s+fois\b').hasMatch(lower)) return '4';

    return '';
  }

  String _extractPosologieParJour(String posologie) {
    final trimmed = posologie.trim();
    if (trimmed.isEmpty) return '';
    final parts = trimmed.split(RegExp(r'[\*xX×]'));
    return parts.first.trim();
  }

  void _onPosologieChanged(String value) {
    final trimmed = value.trim();
    final parts = trimmed.split(RegExp(r'[\*xX×]'));
    if (parts.length >= 2) {
      final lastPart = parts.last.trim();
      final match = RegExp(r'\d+').firstMatch(lastPart);
      if (match != null) {
        final extractedDuree = match.group(0)!;
        _dureeController.text = extractedDuree;
      }
    }
    setState(() {
      _recalculateDateFin();
    });
  }

  void _recalculateDateFin() {
    final dureeInt = int.tryParse(_dureeController.text.trim()) ?? 0;
    if (dureeInt > 0) {
      _dateFin = _dateDebut.add(Duration(days: dureeInt));
    } else {
      _dateFin = null;
    }
  }

  void _resetCurrentForm() {
    setState(() {
      _selectedMedicament = null;
      _isMedicamentLocked = false;
      _posologieController.clear();
      _dureeController.clear();
      _dateDebut = DateTime.now();
      _dateFin = null;
    });
  }

  bool _areAllCurrentFieldsDeclared() {
    if (_selectedMedicament == null) return false;
    final medName = _extractMedName(_selectedMedicament);
    final medBarcode = _extractMedBarcode(_selectedMedicament);
    final posologie = _extractPosologieParJour(_posologieController.text);
    final duree = int.tryParse(_dureeController.text.trim()) ?? 0;
    return medName.isNotEmpty &&
        medBarcode.isNotEmpty &&
        posologie.isNotEmpty &&
        duree > 0 &&
        _dateFin != null;
  }

  static DateTime? _parseDateOnly(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) {
      return DateTime(raw.year, raw.month, raw.day);
    }
    final str = raw.toString().trim();
    if (str.isEmpty || str.toLowerCase() == 'null') return null;
    final parsed = DateTime.tryParse(str);
    if (parsed != null) {
      return DateTime(parsed.year, parsed.month, parsed.day);
    }
    // Fallback for dd/MM/yyyy format
    final dmMatch = RegExp(r'^(\d{2})/(\d{2})/(\d{4})').firstMatch(str);
    if (dmMatch != null) {
      final d = int.tryParse(dmMatch.group(1)!);
      final m = int.tryParse(dmMatch.group(2)!);
      final y = int.tryParse(dmMatch.group(3)!);
      if (d != null && m != null && y != null) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  static bool _periodsOverlap(
    DateTime startA,
    DateTime endA,
    DateTime startB,
    DateTime endB,
  ) {
    final aStart = startA.isAfter(endA) ? endA : startA;
    final aEnd = startA.isAfter(endA) ? startA : endA;
    final bStart = startB.isAfter(endB) ? endB : startB;
    final bEnd = startB.isAfter(endB) ? startB : endB;
    return !aEnd.isBefore(bStart) && !aStart.isAfter(bEnd);
  }

  bool _hasDuplicateTreatmentInPeriod({
    required dynamic medId,
    required String medName,
    required DateTime start,
    required DateTime end,
    required Iterable<dynamic> existingTreatments,
  }) {
    final targetId = (medId ?? '').toString().trim();
    final hasValidTargetId =
        targetId.isNotEmpty && targetId != '0' && targetId.toLowerCase() != 'null';
    final targetNameNorm = _normalizeMedText(medName);

    final newStart = DateTime(start.year, start.month, start.day);
    final newEnd = DateTime(end.year, end.month, end.day);

    for (final rawItem in existingTreatments) {
      if (rawItem is! Map) continue;
      final item = Map<String, dynamic>.from(rawItem);
      final nestedMed = item['medicaments'] is Map
          ? Map<String, dynamic>.from(item['medicaments'] as Map)
          : (item['medicament'] is Map
              ? Map<String, dynamic>.from(item['medicament'] as Map)
              : <String, dynamic>{});

      final existingId = (item['id_medicament'] ??
              item['medicamentId'] ??
              nestedMed['id'] ??
              '')
          .toString()
          .trim();
      final existingNameRaw = (item['medicamentName'] ??
              item['produit'] ??
              item['nom_medicament'] ??
              item['designation'] ??
              nestedMed['produit'] ??
              nestedMed['nom'] ??
              item['nom'] ??
              '')
          .toString()
          .trim();
      final existingNameNorm = _normalizeMedText(existingNameRaw);

      final bool sameMedById = hasValidTargetId &&
          existingId.isNotEmpty &&
          existingId != '0' &&
          existingId == targetId;
      final bool sameMedByName = targetNameNorm.isNotEmpty &&
          existingNameNorm.isNotEmpty &&
          existingNameNorm == targetNameNorm;

      if (!sameMedById && !sameMedByName) continue;

      final existingStart =
          _parseDateOnly(item['date_debut'] ?? item['dateDebut']);
      if (existingStart == null) continue;

      DateTime? existingEnd =
          _parseDateOnly(item['date_fin'] ?? item['dateFin']);
      if (existingEnd == null) {
        final rawDuree = item['duree'];
        int dureeInt = 0;
        if (rawDuree is int) {
          dureeInt = rawDuree;
        } else if (rawDuree != null) {
          final s = rawDuree.toString().trim();
          dureeInt = int.tryParse(s) ??
              int.tryParse(RegExp(r'\d+').firstMatch(s)?.group(0) ?? '') ??
              0;
        }
        existingEnd = dureeInt > 0
            ? existingStart.add(Duration(days: dureeInt))
            : existingStart;
      }

      if (_periodsOverlap(newStart, newEnd, existingStart, existingEnd)) {
        return true;
      }
    }
    return false;
  }

  Future<bool> _confirmSameDciDialog({
    required String dciLabel,
    required List<String> specialties,
    String? currentMedName,
  }) async {
    if (!mounted) return false;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(LucideIcons.triangleAlert, color: Color(0xFFD97706), size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Plusieurs spécialités avec la même DCI',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFB45309),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Attention : vous prenez déjà une autre spécialité contenant la même DCI ($dciLabel) durant cette période.',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1F2937),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Text(
                'Spécialité(s) déjà en cours : ${specialties.join(' • ')}'
                '${currentMedName != null && currentMedName.isNotEmpty ? '\nMédicament ajouté : $currentMedName' : ''}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB45309),
                  height: 1.35,
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Demandez conseil à votre pharmacien avant de cumuler plusieurs spécialités ayant le même principe actif.',
              style: TextStyle(fontSize: 12, color: Color(0xFF6B7280), height: 1.35),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Annuler',
              style: TextStyle(color: Color(0xFF6B7280), fontWeight: FontWeight.w700),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD97706),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text(
              'Continuer quand même',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _addCurrentToList() async {
    _recalculateDateFin();
    if (!_areAllCurrentFieldsDeclared()) {
      AppToast.showError(
        'Veuillez remplir tous les champs (code à barre, médicament, posologie, durée) !',
        context,
      );
      return;
    }

    final posologie = _extractPosologieParJour(_posologieController.text);
    final duree = int.tryParse(_dureeController.text.trim()) ?? 0;
    final medId = _selectedMedicament['id'];
    final medName = _extractMedName(_selectedMedicament);
    final medBarcode = _extractMedBarcode(_selectedMedicament);
    final dateDebutStr = DateFormat('yyyy-MM-dd').format(_dateDebut);
    final effectiveDateFin = _dateFin ?? _dateDebut.add(Duration(days: duree));
    final dateFinStr = DateFormat('yyyy-MM-dd').format(effectiveDateFin);

    final patientProvider = context.read<PatientProvider>();
    final isDuplicate = _hasDuplicateTreatmentInPeriod(
      medId: medId,
      medName: medName,
      start: _dateDebut,
      end: effectiveDateFin,
      existingTreatments: [
        ...patientProvider.medicaments,
        ..._finalList,
      ],
    );
    if (isDuplicate) {
      AppToast.showError(
        'Vous êtes déjà sous ce traitement dans cette période !',
        context,
      );
      return;
    }

    final sameDci = _selectedMedicament is Map
        ? patientProvider.findSameDciConflict(
            Map<String, dynamic>.from(_selectedMedicament as Map),
            startDate: _dateDebut,
            endDate: effectiveDateFin,
            extraTreatments: _finalList,
          )
        : null;
    if (sameDci != null) {
      final proceed = await _confirmSameDciDialog(
        dciLabel: (sameDci['dci'] ?? '').toString(),
        specialties: List<String>.from(sameDci['specialties'] as List),
        currentMedName: medName,
      );
      if (!proceed || !mounted) return;
    }

    setState(() {
      _finalList.add({
        'medicamentId': medId,
        'medicamentName': medName,
        'code_barre': medBarcode,
        'dci': _selectedMedicament['dci'],
        'id_dci': _selectedMedicament['id_dci'],
        'association_precaution': _selectedMedicament['association_precaution'] ?? _selectedMedicament['precaution_emploi'],
        'association_dangereuse': _selectedMedicament['association_dangereuse'] ?? _selectedMedicament['interaction_dangereuse'],
        'posologie': posologie,
        'duree': duree,
        'dateDebut': dateDebutStr,
        'dateFin': dateFinStr,
      });
      _resetCurrentForm();
    });

    AppToast.showSuccess('Médicament ajouté à la liste !', context);
  }

  Future<void> _handleSaveDispensation() async {
    _recalculateDateFin();
    final List<Map<String, dynamic>> itemsToSave = List.from(_finalList);

    final hasCurrentData = _selectedMedicament != null ||
        _posologieController.text.trim().isNotEmpty ||
        _dureeController.text.trim().isNotEmpty;

    if (hasCurrentData) {
      if (!_areAllCurrentFieldsDeclared()) {
        AppToast.showError(
          'Veuillez remplir tous les champs (code à barre, médicament, posologie, durée) !',
          context,
        );
        return;
      }

      final posologie = _extractPosologieParJour(_posologieController.text);
      final duree = int.tryParse(_dureeController.text.trim()) ?? 0;
      final medId = _selectedMedicament['id'];
      final medName = _extractMedName(_selectedMedicament);
      final medBarcode = _extractMedBarcode(_selectedMedicament);
      final dateDebutStr = DateFormat('yyyy-MM-dd').format(_dateDebut);
      final dateFinStr = _dateFin != null ? DateFormat('yyyy-MM-dd').format(_dateFin!) : dateDebutStr;

      itemsToSave.add({
        'medicamentId': medId,
        'medicamentName': medName,
        'code_barre': medBarcode,
        'dci': _selectedMedicament['dci'],
        'id_dci': _selectedMedicament['id_dci'],
        'posologie': posologie,
        'duree': duree,
        'dateDebut': dateDebutStr,
        'dateFin': dateFinStr,
      });
    }

    if (itemsToSave.isEmpty) {
      AppToast.showError('Veuillez remplir tous les champs et ajouter au moins un médicament !', context);
      return;
    }

    for (final item in itemsToSave) {
      final name = (item['medicamentName'] ?? '').toString().trim();
      final barcode = (item['code_barre'] ?? '').toString().trim();
      final poso = (item['posologie'] ?? '').toString().trim();
      final duree = int.tryParse((item['duree'] ?? '').toString()) ?? 0;
      if (name.isEmpty || barcode.isEmpty || poso.isEmpty || duree <= 0) {
        AppToast.showError(
          'Veuillez remplir tous les champs (code à barre, médicament, posologie, durée) !',
          context,
        );
        return;
      }
    }

    final auth = context.read<AuthProvider>();
    final patientProvider = context.read<PatientProvider>();
    final args = ModalRoute.of(context)?.settings.arguments;
    dynamic routePatientId;
    if (args is Map) {
      final argPatient = args['patient'];
      routePatientId = args['patientId'] ??
          args['id_patient'] ??
          (argPatient is Map
              ? (argPatient['id'] ?? argPatient['id_patient'] ?? argPatient['patientId'])
              : null);
    }
    final patientId = _targetPatientId ??
        _targetPatient?['id'] ??
        _targetPatient?['id_patient'] ??
        routePatientId ??
        auth.currentUser?.id;

    if (patientId != null &&
        patientProvider.lastFetchedPatientId != patientId.toString()) {
      await patientProvider.fetchMedicamentsByPatient(patientId).catchError((_) {});
      if (!mounted) return;
    }

    final List<Map<String, dynamic>> checkedItems = [];
    for (final item in itemsToSave) {
      final start = _parseDateOnly(item['dateDebut']) ?? DateTime.now();
      final duree = int.tryParse((item['duree'] ?? '').toString()) ?? 0;
      final end = _parseDateOnly(item['dateFin']) ?? start.add(Duration(days: duree));
      final isDuplicate = _hasDuplicateTreatmentInPeriod(
        medId: item['medicamentId'],
        medName: (item['medicamentName'] ?? '').toString(),
        start: start,
        end: end,
        existingTreatments: [
          ...patientProvider.medicaments,
          ...checkedItems,
        ],
      );
      if (isDuplicate) {
        AppToast.showError(
          'Vous êtes déjà sous ce traitement dans cette période !',
          context,
        );
        return;
      }
      checkedItems.add(item);
    }

    // Alerte si plusieurs spécialités avec la même DCI se chevauchent dans la période
    final List<Map<String, dynamic>> checkedForDci = [];
    for (final item in itemsToSave) {
      final start = _parseDateOnly(item['dateDebut']) ?? DateTime.now();
      final duree = int.tryParse((item['duree'] ?? '').toString()) ?? 0;
      final end = _parseDateOnly(item['dateFin']) ?? start.add(Duration(days: duree));
      final sameDci = patientProvider.findSameDciConflict(
        item,
        startDate: start,
        endDate: end,
        extraTreatments: checkedForDci,
      );
      if (sameDci != null) {
        final proceed = await _confirmSameDciDialog(
          dciLabel: (sameDci['dci'] ?? '').toString(),
          specialties: List<String>.from(sameDci['specialties'] as List),
          currentMedName: (item['medicamentName'] ?? '').toString(),
        );
        if (!proceed || !mounted) return;
      }
      checkedForDci.add(item);
    }

    setState(() => _isSaving = true);

    final payload = itemsToSave.map((item) => {
      'medicamentId': item['medicamentId'],
      'posologie': item['posologie'],
      'duree': item['duree'],
      'dateDebut': item['dateDebut'],
      'dateFin': item['dateFin'],
    }).toList();

    final success = await patientProvider.addDispensation(
      patientId: patientId,
      medicaments: payload,
    );

    setState(() => _isSaving = false);

    if (mounted) {
      if (success) {
        // Rafraîchir immédiatement les traitements et vidéos d'éducation thérapeutique
        final traitementProvider = context.read<TraitementProvider>();
        traitementProvider.fetchTraitements(
          patientId: patientId,
          idRole: auth.currentUser?.idRole,
          forceRefresh: true,
        );
        patientProvider.fetchMedicamentsByPatient(patientId, forceRefresh: true);
        AppToast.showSuccess('Dispensation enregistrée avec succès !', context);
        Navigator.pop(context, true);
      } else {
        AppToast.showError('Erreur lors de l\'enregistrement de la dispensation.', context);
      }
    }
  }

  void _openBarcodeScanner(List<dynamic> allMeds) async {
    final auth = context.read<AuthProvider>();
    final pid = _targetPatientId ??
        _targetPatient?['id'] ??
        _targetPatient?['id_patient'] ??
        auth.currentUser?.id;

    final result = await Navigator.pushNamed(
      context,
      AppRoutes.qrScanner,
      arguments: {
        'isSelectionMode': true,
        if (pid != null) 'patientId': pid,
        'extraTreatments': _finalList,
      },
    );

    if (result is Map && mounted) {
      setState(() => _isLoadingScannedData = true);
      try {
        await _applyScannedProduct(result, allMeds);
      } finally {
        if (mounted) {
          setState(() => _isLoadingScannedData = false);
        }
      }
    }
  }

  static String _normalizeMedText(String raw) {
    return raw.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _extractMedName(dynamic item) {
    if (item is! Map) return '';
    for (final key in const [
      'produit',
      'nom',
      'matched_product_name',
      'medicament_name',
      'detected_name_from_image',
    ]) {
      final v = item[key]?.toString().trim() ?? '';
      if (v.isNotEmpty && v.toLowerCase() != 'null') return v;
    }
    return '';
  }

  static String _extractMedBarcode(dynamic item) {
    if (item is! Map) return '';
    for (final key in const ['code_barre', 'code']) {
      final v = item[key]?.toString().trim() ?? '';
      if (v.isNotEmpty && v.toLowerCase() != 'null') return v;
    }
    return '';
  }

  Map<String, dynamic>? _resolveScannedMedicament(
    Map payload,
    List<dynamic> meds,
    PatientProvider patientProvider,
  ) {
    final rawProd = payload['product'] is Map
        ? Map<String, dynamic>.from(payload['product'] as Map)
        : null;
    final medId = (rawProd?['id'] ?? '').toString().trim();
    final displayName = _extractMedName(payload).isNotEmpty
        ? _extractMedName(payload)
        : _extractMedName(rawProd);
    final medNameNorm = _normalizeMedText(displayName);
    final codeBarre = (_extractMedBarcode(payload).isNotEmpty
            ? _extractMedBarcode(payload)
            : _extractMedBarcode(rawProd))
        .trim();
    final codeNoZeros = codeBarre.replaceFirst(RegExp(r'^0+'), '');

    Map<String, dynamic>? idMatch;
    Map<String, dynamic>? exactNameMatch;
    Map<String, dynamic>? barcodeMatch;
    Map<String, dynamic>? partialNameMatch;
    int bestPartialScore = -1;

    for (final m in meds) {
      if (m is! Map) continue;
      final mMap = Map<String, dynamic>.from(m);
      final mId = (mMap['id'] ?? '').toString().trim();
      final mNameRaw = _extractMedName(mMap);
      final mNameNorm = _normalizeMedText(mNameRaw);
      final cBarre = _extractMedBarcode(mMap);
      final cNoZeros = cBarre.replaceFirst(RegExp(r'^0+'), '');

      final bool barcodeEquals = codeBarre.isNotEmpty &&
          cBarre.isNotEmpty &&
          (cBarre == codeBarre ||
              (codeNoZeros.isNotEmpty && cNoZeros == codeNoZeros));

      if (medId.isNotEmpty && medId != '0' && mId == medId && mNameRaw.isNotEmpty) {
        idMatch ??= mMap;
      }

      if (medNameNorm.isNotEmpty && mNameNorm == medNameNorm) {
        if (exactNameMatch == null || barcodeEquals) {
          exactNameMatch = mMap;
        }
      }

      if (barcodeEquals && mNameRaw.isNotEmpty) {
        // Si le nom est aussi connu, privilégier la ligne dont le nom correspond aussi
        if (medNameNorm.isEmpty) {
          barcodeMatch ??= mMap;
        } else if (mNameNorm == medNameNorm ||
            mNameNorm.contains(medNameNorm) ||
            medNameNorm.contains(mNameNorm)) {
          barcodeMatch = mMap;
        } else {
          barcodeMatch ??= mMap;
        }
      }

      if (medNameNorm.isNotEmpty && mNameNorm.isNotEmpty) {
        if (mNameNorm.contains(medNameNorm) || medNameNorm.contains(mNameNorm)) {
          final lenDiff = (mNameNorm.length - medNameNorm.length).abs();
          final score = 1000 - lenDiff + (barcodeEquals ? 500 : 0);
          if (score > bestPartialScore) {
            bestPartialScore = score;
            partialNameMatch = mMap;
          }
        }
      }
    }

    // Priorité : exactName (+ barcode) > idMatch > barcodeMatch cohérent > partialName > fallback
    Map<String, dynamic>? chosen;
    if (exactNameMatch != null) {
      chosen = exactNameMatch;
    } else if (idMatch != null) {
      chosen = idMatch;
    } else if (barcodeMatch != null) {
      final bNameNorm = _normalizeMedText(_extractMedName(barcodeMatch));
      final namesCompatible = medNameNorm.isEmpty ||
          bNameNorm == medNameNorm ||
          bNameNorm.contains(medNameNorm) ||
          medNameNorm.contains(bNameNorm);
      chosen = namesCompatible ? barcodeMatch : (partialNameMatch ?? barcodeMatch);
    } else if (partialNameMatch != null) {
      chosen = partialNameMatch;
    }

    Map<String, dynamic>? merged;
    if (chosen != null) {
      final resolvedName = _extractMedName(chosen).isNotEmpty
          ? _extractMedName(chosen)
          : displayName;
      final resolvedCode = _extractMedBarcode(chosen).isNotEmpty
          ? _extractMedBarcode(chosen)
          : codeBarre;
      merged = {
        ...chosen,
        if (resolvedName.isNotEmpty) 'produit': resolvedName,
        if (resolvedCode.isNotEmpty) 'code_barre': resolvedCode,
        if (rawProd != null && (rawProd['dci'] ?? '').toString().trim().isNotEmpty)
          'dci': rawProd['dci'],
        if (rawProd != null && rawProd['id_dci'] != null)
          'id_dci': rawProd['id_dci'],
        if (rawProd != null && (rawProd['classes'] ?? '').toString().trim().isNotEmpty)
          'classes': rawProd['classes'],
        if (rawProd != null && (rawProd['indication'] ?? '').toString().trim().isNotEmpty)
          'indication': rawProd['indication'],
        if (rawProd != null && (rawProd['prescription'] ?? '').toString().trim().isNotEmpty)
          'prescription': rawProd['prescription'],
        if (rawProd != null && (rawProd['association_precaution'] ?? '').toString().trim().isNotEmpty)
          'association_precaution': rawProd['association_precaution'],
        if (rawProd != null && (rawProd['association_dangereuse'] ?? '').toString().trim().isNotEmpty)
          'association_dangereuse': rawProd['association_dangereuse'],
      };
    } else if (rawProd != null && (displayName.isNotEmpty || codeBarre.isNotEmpty)) {
      merged = {
        ...rawProd,
        'id': rawProd['id'] ?? 0,
        'produit': displayName.isNotEmpty ? displayName : 'Médicament',
        if (codeBarre.isNotEmpty) 'code_barre': codeBarre,
      };
    }

    if (merged == null) return null;
    return patientProvider.enrichMedicamentWithStoredInteractions(merged);
  }

  Future<void> _applyScannedProduct(Map result, List<dynamic> allMeds) async {
    final patientProvider = context.read<PatientProvider>();
    var effectiveMeds =
        allMeds.isNotEmpty ? allMeds : patientProvider.allMedicamentsList;
    if (effectiveMeds.isEmpty) {
      try {
        effectiveMeds = await patientProvider.fetchAllMedicaments();
      } catch (_) {}
    }

    final resolved = _resolveScannedMedicament(result, effectiveMeds, patientProvider);
    if (resolved != null && mounted) {
      final auth = context.read<AuthProvider>();
      final isPatient =
          auth.currentUser?.isPatient == true || auth.currentUser?.idRole == 3;
      final autoPosologie = _extractPosologieFromScan(result, resolved);
      setState(() {
        _selectedMedicament = resolved;
        if (autoPosologie.isNotEmpty) {
          _posologieController.text = autoPosologie;
          if (isPatient && _dureeController.text.trim().isEmpty) {
            _dureeController.text = '2';
          }
        } else if (isPatient) {
          if (_posologieController.text.trim().isEmpty &&
              _dureeController.text.trim().isEmpty) {
            _posologieController.text = '2';
            _dureeController.text = '2';
          } else if (_dureeController.text.trim().isEmpty) {
            _dureeController.text = '2';
          }
        }
        _recalculateDateFin();
      });
      final label = _extractMedName(resolved);
      AppToast.showSuccess(
        'Produit sélectionné : ${label.isNotEmpty ? label : 'Médicament'}',
        context,
      );
    }
  }

  Widget _buildSameDciAlertBanner(PatientProvider patientProvider) {
    if (_selectedMedicament is! Map) return const SizedBox.shrink();
    final medMap = Map<String, dynamic>.from(_selectedMedicament as Map);
    final duree = int.tryParse(_dureeController.text.trim()) ?? 0;
    final effectiveEnd = _dateFin ??
        (duree > 0 ? _dateDebut.add(Duration(days: duree)) : _dateDebut);
    final sameDci = patientProvider.findSameDciConflict(
      medMap,
      startDate: _dateDebut,
      endDate: effectiveEnd,
      extraTreatments: _finalList,
    );
    if (sameDci == null) return const SizedBox.shrink();

    final dciLabel = (sameDci['dci'] ?? '').toString();
    final specialties = List<String>.from(sameDci['specialties'] as List);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD97706), width: 1.4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(LucideIcons.triangleAlert, color: Color(0xFFB45309), size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Alerte : plusieurs spécialités avec la même DCI',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'DCI : $dciLabel — déjà présente dans : ${specialties.join(' • ')}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFB45309).withValues(alpha: 0.90),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedMedicamentInteractionBanner(PatientProvider patientProvider) {
    if (_selectedMedicament is! Map) return const SizedBox.shrink();
    final medMap = Map<String, dynamic>.from(_selectedMedicament as Map);
    final interaction = patientProvider.evaluateDrugInteraction(
      medMap,
      extraTreatments: _finalList,
    );
    final level = (interaction['level'] ?? 'none').toString();
    final title = (interaction['title'] ?? 'Aucune interaction détectée').toString();
    final details = (interaction['details'] ?? '').toString().trim();

    final Color bgColor;
    final Color borderColor;
    final Color textColor;
    final IconData iconData;

    if (level == 'danger') {
      bgColor = const Color(0xFFFEF2F2);
      borderColor = const Color(0xFFEF4444);
      textColor = const Color(0xFFB91C1C);
      iconData = LucideIcons.octagonAlert;
    } else if (level == 'precaution') {
      bgColor = const Color(0xFFFFFBEB);
      borderColor = const Color(0xFFF59E0B);
      textColor = const Color(0xFFB45309);
      iconData = LucideIcons.triangleAlert;
    } else {
      bgColor = const Color(0xFFECFDF5);
      borderColor = const Color(0xFF10B981);
      textColor = const Color(0xFF047857);
      iconData = LucideIcons.shieldCheck;
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1.4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(iconData, color: textColor, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    details,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: textColor.withValues(alpha: 0.88),
                    ),
                  ),
                ],
                if (level == 'none') ...[
                  const SizedBox(height: 3),
                  const Text(
                    'Il faut toujours vérifier avec votre médecin et votre pharmacien.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showMedicamentPicker(List<dynamic> allMeds, {bool byBarcode = false}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        String query = '';
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final filtered = allMeds.where((m) {
              final prod = (m['produit'] ?? '').toString().toLowerCase();
              final code = (m['code_barre'] ?? '').toString().toLowerCase();
              final q = query.toLowerCase();
              return prod.contains(q) || code.contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.75,
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(26),
                  topRight: Radius.circular(26),
                ),
              ),
              child: SafeArea(
                top: false,
                bottom: true,
                child: Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 12, bottom: 8),
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      child: Text(
                        byBarcode ? 'Sélectionner un code à barre' : 'Sélectionner un médicament',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _navy),
                      ),
                    ),

                    // Search input
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: TextField(
                        autofocus: true,
                        onChanged: (val) => setModalState(() => query = val),
                        decoration: InputDecoration(
                          hintText: 'Rechercher…',
                          prefixIcon: const Icon(LucideIcons.search, size: 18, color: Color(0xFF9CA3AF)),
                          filled: true,
                          fillColor: const Color(0xFFF3F4F6),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),

                    // List
                    Expanded(
                      child: filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'Aucun médicament trouvé.',
                                style: TextStyle(color: Color(0xFF9CA3AF), fontWeight: FontWeight.w600),
                              ),
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF3F4F6)),
                              itemBuilder: (context, i) {
                                final m = filtered[i];
                                final isSelected = _selectedMedicament != null && _selectedMedicament['id'] == m['id'];
                                return ListTile(
                                  onTap: () {
                                    setState(() {
                                      _selectedMedicament = m;
                                    });
                                    Navigator.pop(ctx);
                                  },
                                  leading: Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: isSelected ? _green : const Color(0xFFEAF5E5),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      byBarcode ? LucideIcons.barcode : LucideIcons.pill,
                                      color: isSelected ? Colors.white : _green,
                                      size: 18,
                                    ),
                                  ),
                                  title: Text(
                                    _extractMedName(m).isNotEmpty ? _extractMedName(m) : 'Médicament',
                                    style: TextStyle(
                                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                      color: isSelected ? _navy : const Color(0xFF374151),
                                      fontSize: 14,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'DCI: ${m['dci'] ?? m['dosage'] ?? '—'} · Code: ${m['code_barre'] ?? '—'}',
                                    style: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isSelected)
                                        const Icon(LucideIcons.check, color: _green, size: 20),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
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
      Navigator.pushReplacementNamed(context, AppRoutes.actualites);
    } else if (index == 2) {
      Navigator.pushReplacementNamed(context, user?.profileRoute ?? AppRoutes.profile);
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
    final patientProvider = context.watch<PatientProvider>();
    final allMeds = patientProvider.allMedicamentsList;
    final topPadding = MediaQuery.of(context).padding.top;
    final user = auth.currentUser;
    final targetNom = _targetPatient?['nom']?.toString().trim() ?? '';
    final targetEmail = _targetPatient?['email']?.toString().trim() ?? '';
    final subtitleText = _targetPatient != null
        ? (targetNom.isNotEmpty
            ? targetNom
            : (targetEmail.isNotEmpty ? targetEmail : 'Patient'))
        : (user?.email?.isNotEmpty == true
            ? user!.email!
            : (user?.nom?.isNotEmpty == true ? user!.nom! : 'Patient'));
    final bool isMedLocked = _isMedicamentLocked && _selectedMedicament != null;

    return Scaffold(
      backgroundColor: _bgGrey,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // ─── HERO HEADER SECTION (Exact React design) ───
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(20, topPadding + 14, 20, 36),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFF4F9F1),
                    Color(0xFFEAF5E5),
                    Color(0xFFE2EFE0),
                  ],
                ),
              ),
              child: Column(
                children: [
                  // Retour button
                  Align(
                    alignment: AlignmentDirectional.topStart,
                    child: InkWell(
                      onTap: () => Navigator.pop(context),
                      borderRadius: BorderRadius.circular(30),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(color: _green, width: 1.5),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.undo2, size: 14, color: _green),
                            SizedBox(width: 6),
                            Text(
                              'Retour',
                              style: TextStyle(
                                color: _green,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Pill Icon Badge
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [_green, _greenDark],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: _green.withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(LucideIcons.pill, color: Colors.white, size: 28),
                  ),
                  const SizedBox(height: 12),

                  // Title
                  const Text(
                    'Nouvelle dispensation',
                    style: TextStyle(
                      color: _navy,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // Subtitle
                  Text(
                    subtitleText,
                    style: const TextStyle(
                      color: Color(0xFF4B6A3A),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            // ─── FORM SECTION ───
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              child: Column(
                children: [
  // Section
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF244082).withValues(alpha: 0.08),
                          blurRadius: 18,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Card Header
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(colors: [_green, _greenDark]),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: const Icon(LucideIcons.pill, color: Colors.white, size: 18),
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'Informations du médicament',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: _navy,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: Colors.grey.shade100),

                        if (_isLoadingScannedData)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 56),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 38,
                                    height: 38,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 3.2,
                                      color: _green,
                                    ),
                                  ),
                                  SizedBox(height: 14),
                                  Text(
                                    'Chargement des données...',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                        Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isMedLocked) ...[
                                // Section
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _openBarcodeScanner(allMeds),
                                    icon: const Icon(LucideIcons.camera, size: 18),
                                    label: const Text(
                                      'Scanner un médicament',
                                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _green,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 14),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                      elevation: 2,
                                      shadowColor: _green.withValues(alpha: 0.35),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],

                              // CODE À BARRE
                              _buildFieldLabel('CODE À BARRE'),
                              InkWell(
                                onTap: isMedLocked
                                    ? null
                                    : () => _showMedicamentPicker(allMeds, byBarcode: true),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                  decoration: BoxDecoration(
                                    color: isMedLocked ? const Color(0xFFF8FAFC) : Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: const Color(0xFFE4EAF3), width: 1.5),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Builder(
                                          builder: (_) {
                                            final displayedCode = _extractMedBarcode(_selectedMedicament);
                                            return Text(
                                              displayedCode.isNotEmpty ? displayedCode : 'Sélectionner...',
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: displayedCode.isNotEmpty
                                                    ? const Color(0xFF374151)
                                                    : const Color(0xFF9CA3AF),
                                                fontWeight: FontWeight.w500,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      Icon(
                                        isMedLocked ? LucideIcons.lock : LucideIcons.chevronDown,
                                        size: isMedLocked ? 16 : 18,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),

  // Section
                              _buildFieldLabel('MÉDICAMENT'),
                              InkWell(
                                onTap: isMedLocked
                                    ? null
                                    : () => _showMedicamentPicker(allMeds, byBarcode: false),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                  decoration: BoxDecoration(
                                    color: isMedLocked ? const Color(0xFFF8FAFC) : Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: const Color(0xFFE4EAF3), width: 1.5),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Builder(
                                          builder: (_) {
                                            final displayedName = _extractMedName(_selectedMedicament);
                                            return Text(
                                              displayedName.isNotEmpty ? displayedName : 'Sélectionner...',
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: displayedName.isNotEmpty
                                                    ? const Color(0xFF374151)
                                                    : const Color(0xFF9CA3AF),
                                                fontWeight: FontWeight.w500,
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      Icon(
                                        isMedLocked ? LucideIcons.lock : LucideIcons.chevronDown,
                                        size: isMedLocked ? 16 : 18,
                                        color: const Color(0xFF9CA3AF),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (_selectedMedicament != null) ...[
                                _buildSelectedMedicamentInteractionBanner(patientProvider),
                                _buildSameDciAlertBanner(patientProvider),
                              ],
                              const SizedBox(height: 14),

                              // POSOLOGIE
                              _buildFieldLabel('POSOLOGIE (NOMBRE FOIS / JOUR)'),
                              TextField(
                                controller: _posologieController,
                                focusNode: _posologieFocusNode,
                                keyboardType: TextInputType.text,
                                onChanged: _onPosologieChanged,
                                style: const TextStyle(fontSize: 14, color: Color(0xFF374151), fontWeight: FontWeight.w500),
                                decoration: InputDecoration(
                                  hintText: 'Ex: 3',
                                  hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF9CA3AF)),
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: Color(0xFFE4EAF3), width: 1.5),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: _green, width: 1.5),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),

                              // DURÉE (JOURS)
                              _buildFieldLabel('DURÉE (JOURS)'),
                              TextField(
                                controller: _dureeController,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() => _recalculateDateFin()),
                                style: const TextStyle(fontSize: 14, color: Color(0xFF374151), fontWeight: FontWeight.w500),
                                decoration: InputDecoration(
                                  hintText: 'Ex: 5',
                                  hintStyle: const TextStyle(fontSize: 14, color: Color(0xFF9CA3AF)),
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: Color(0xFFE4EAF3), width: 1.5),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: _green, width: 1.5),
                                  ),
                                ),
                              ),
                              if (auth.currentUser?.isPatient == true ||
                                  auth.currentUser?.idRole == 3) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF0FDF4),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _green.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: const Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        LucideIcons.info,
                                        size: 16,
                                        color: _greenDark,
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Vous pouvez modifier le nombre de fois par jour et le nombre de jours selon votre prescription.',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: _navy,
                                            height: 1.35,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),

                              // DATE DÉBUT
                              _buildFieldLabel('DATE DÉBUT'),
                              InkWell(
                                onTap: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _dateDebut,
                                    firstDate: DateTime(2020),
                                    lastDate: DateTime(2035),
                                  );
                                  if (picked != null) {
                                    setState(() {
                                      _dateDebut = picked;
                                      _recalculateDateFin();
                                    });
                                  }
                                },
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: const Color(0xFFE4EAF3), width: 1.5),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(LucideIcons.calendar, size: 18, color: _green),
                                      const SizedBox(width: 10),
                                      Text(
                                        DateFormat('yyyy-MM-dd').format(_dateDebut),
                                        style: const TextStyle(fontSize: 14, color: Color(0xFF374151), fontWeight: FontWeight.w500),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),

                              // DATE FIN
                              _buildFieldLabel('DATE FIN'),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: const Color(0xFFE4EAF3), width: 1.5),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(LucideIcons.calendar, size: 18, color: Color(0xFF9CA3AF)),
                                    const SizedBox(width: 10),
                                    Text(
                                      _dateFin != null ? DateFormat('yyyy-MM-dd').format(_dateFin!) : '—',
                                      style: const TextStyle(fontSize: 14, color: Color(0xFF9CA3AF), fontWeight: FontWeight.w500),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),

                              // ➕ Ajouter à la liste Button
                              InkWell(
                                onTap: _addCurrentToList,
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  decoration: BoxDecoration(
                                    color: _green.withValues(alpha: 0.05),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: _green, width: 1.8, strokeAlign: BorderSide.strokeAlignInside),
                                  ),
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(LucideIcons.plus, color: _green, size: 18),
                                      SizedBox(width: 6),
                                      Text(
                                        'Ajouter à la liste',
                                        style: TextStyle(
                                          color: _green,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

  // Section
                  if (_finalList.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF244082).withValues(alpha: 0.08),
                            blurRadius: 18,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(colors: [_green, _greenDark]),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: const Icon(LucideIcons.checkCircle, color: Colors.white, size: 18),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  'Médicaments ajoutés (${_finalList.length})',
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: _navy,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: Colors.grey.shade100),

                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _finalList.length,
                            separatorBuilder: (_, __) => Divider(height: 1, color: Colors.grey.shade100),
                            itemBuilder: (context, idx) {
                              final item = _finalList[idx];
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(colors: [_green, _greenDark]),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(LucideIcons.pill, color: Colors.white, size: 18),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item['medicamentName'] ?? '—',
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF1F2937),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${item['posologie']} · ${item['duree']}j · ${item['dateDebut']} → ${item['dateFin']}',
                                            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280), fontWeight: FontWeight.w500),
                                          ),
                                        ],
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () => setState(() => _finalList.removeAt(idx)),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF2F2),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Icon(LucideIcons.x, color: Color(0xFFEF4444), size: 16),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (!_isLoadingScannedData) ...[
                    const SizedBox(height: 20),

  // Section
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _isSaving ? null : _handleSaveDispensation,
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(LucideIcons.checkCircle, size: 18),
                        label: Text(
                          _isSaving ? 'Enregistrement…' : 'Enregistrer la dispensation',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _green,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          elevation: 4,
                          shadowColor: const Color(0xFF244082).withValues(alpha: 0.28),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: AppBottomNavBar(
        currentIndex: 0,
        notifCount: auth.unreadNotifications,
        onTap: _onBottomNavTapped,
      ),
    );
  }

  Widget _buildFieldLabel(String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: Color(0xFF9CA3AF),
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}
