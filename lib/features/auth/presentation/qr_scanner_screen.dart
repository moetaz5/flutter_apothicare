import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter/services.dart';
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/patient_provider.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/app_toast.dart';
import '../../../shared/widgets/app_bottom_nav_bar.dart';
import '../../../shared/widgets/wave_clipper.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> with WidgetsBindingObserver {
  static const Color _navy = Color(0xFF163820);
  static const Color _green = Color(0xFF71A246);
  static const Color _greenDark = Color(0xFF5D8A38);
  static const Color _bgGrey = Color(0xFFF0F4F8);

  final MobileScannerController _scannerController = MobileScannerController(
    autoStart: true,
    // HD 720p (au lieu du 640x480 par défaut sur Android) : 4x plus net pour les petits QR/codes-barres pharma
    cameraResolution: const Size(1280, 720),
    // Zoom automatique sur les petits codes QR / codes-barres éloignés
    autoZoom: true,
    // `unrestricted` est indispensable pour que les 2 lectures consécutives de
    // confirmation d'un code-barres 1D arrivent bien (`normal` déduplique le même code).
    detectionSpeed: DetectionSpeed.unrestricted,
    facing: CameraFacing.back,
    returnImage: true,
    // Restreindre aux formats pharmaceutiques réels (élimine les faux positifs ITF / Codabar / Code39 sur le texte ou les rayures)
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
      BarcodeFormat.dataMatrix,
      BarcodeFormat.qrCode,
    ],
  );

  final ImagePicker _imagePicker = ImagePicker();
  final GlobalKey _viewfinderKey = GlobalKey();

  bool _isProcessing = false;
  bool _isResultSheetOpen = false;
  Uint8List? _lastFrameBytes;
  String? _pendingBarcodeCandidate;
  DateTime? _pendingBarcodeAt;
  int _pendingBarcodeHits = 0;
  bool _hasPermission = false;
  bool _isPermissionPermanentlyDenied = false;
  bool _isCheckingPermission = true;
  Offset? _focusPointOffset;
  int _focusAnimKey = 0;
  Timer? _focusTimer;

  ({dynamic patientId, List<dynamic>? extraTreatments, bool isSelectionMode}) _resolveRouteArgs() {
    final args = ModalRoute.of(context)?.settings.arguments;
    final currentUser = context.read<AuthProvider>().currentUser;
    if (args is Map) {
      final pid = args['patientId'] ??
          args['id_patient'] ??
          ((currentUser?.isPatient == true || currentUser?.idRole == 3) ? currentUser?.id : null);
      final extra = args['extraTreatments'] is List ? args['extraTreatments'] as List<dynamic> : null;
      final isSel = args['isSelectionMode'] == true;
      return (patientId: pid, extraTreatments: extra, isSelectionMode: isSel);
    }
    final fallbackPid = (currentUser?.isPatient == true || currentUser?.idRole == 3) ? currentUser?.id : null;
    return (patientId: fallbackPid, extraTreatments: null, isSelectionMode: false);
  }

  Future<void> _ensurePatientDataLoaded() async {
    if (!mounted) return;
    final patientProv = context.read<PatientProvider>();
    final resolved = _resolveRouteArgs();
    final futures = <Future<dynamic>>[];

    if (patientProv.allMedicamentsList.isEmpty) {
      futures.add(patientProv.fetchAllMedicaments());
    }
    final targetPid = resolved.patientId;
    if (targetPid != null && patientProv.lastFetchedPatientId != targetPid.toString()) {
      futures.add(patientProv.fetchMedicamentsByPatient(targetPid));
    }

    if (futures.isNotEmpty) {
      try {
        await Future.wait(futures).timeout(const Duration(seconds: 6), onTimeout: () => <dynamic>[]);
      } catch (_) {}
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAndRequestCameraPermission();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final patientProv = context.read<PatientProvider>();
      final resolved = _resolveRouteArgs();
      patientProv.fetchAllMedicaments();
      if (resolved.patientId != null) {
        patientProv.fetchMedicamentsByPatient(resolved.patientId);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAndRequestCameraPermission();
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      try {
        _scannerController.stop();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scannerController.dispose();
    super.dispose();
  }

  void _handleTapToFocus(TapDownDetails details, BoxConstraints constraints) {
    if (!_hasPermission || _isCheckingPermission || _isProcessing) return;
    final widgetSize = constraints.biggest;
    if (widgetSize.width <= 0 || widgetSize.height <= 0) return;

    final local = details.localPosition;
    final state = _scannerController.value;
    final bool isLandscape =
        state.deviceOrientation == DeviceOrientation.landscapeLeft ||
        state.deviceOrientation == DeviceOrientation.landscapeRight;
    final Size previewSize = isLandscape ? state.size.flipped : state.size;

    double nx;
    double ny;
    if (previewSize.width > 0 && previewSize.height > 0) {
      final double sx = widgetSize.width / previewSize.width;
      final double sy = widgetSize.height / previewSize.height;
      final double scale = math.max(sx, sy);
      final double fittedW = previewSize.width * scale;
      final double fittedH = previewSize.height * scale;
      final double offsetX = (widgetSize.width - fittedW) / 2.0;
      final double offsetY = (widgetSize.height - fittedH) / 2.0;
      nx = ((local.dx - offsetX) / fittedW).clamp(0.0, 1.0);
      ny = ((local.dy - offsetY) / fittedH).clamp(0.0, 1.0);
    } else {
      nx = (local.dx / widgetSize.width).clamp(0.0, 1.0);
      ny = (local.dy / widgetSize.height).clamp(0.0, 1.0);
    }

    _scannerController.setFocusPoint(Offset(nx, ny));

    _focusTimer?.cancel();
    setState(() {
      _focusPointOffset = local;
      _focusAnimKey++;
    });
    _focusTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _focusPointOffset = null;
        });
      }
    });
  }

  void _onPermissionButtonPressed() async {
    if (Platform.isIOS) {
      var status = await Permission.camera.status;
      if (status.isPermanentlyDenied) {
        await openAppSettings();
      } else {
        await _checkAndRequestCameraPermission();
        if (!_hasPermission && mounted) {
          final newStatus = await Permission.camera.status;
          if (newStatus.isPermanentlyDenied || newStatus.isDenied) {
            await openAppSettings();
          }
        }
      }
    } else {
      if (_isPermissionPermanentlyDenied) {
        await openAppSettings();
      } else {
        await _checkAndRequestCameraPermission();
      }
    }
  }

  Future<void> _checkAndRequestCameraPermission() async {
    if (!mounted) return;
    setState(() {
      _isCheckingPermission = true;
    });

    try {
      if (Platform.isIOS) {
        // --- LOGIQUE SPÉCIFIQUE iOS ---
        var status = await Permission.camera.status;
        if (!status.isGranted) {
          status = await Permission.camera.request();
        }

        if (!mounted) return;
        if (status.isGranted) {
          final wasAlreadyGranted = _hasPermission;
          setState(() {
            _hasPermission = true;
            _isPermissionPermanentlyDenied = false;
            _isCheckingPermission = false;
          });
          if (wasAlreadyGranted && !_scannerController.value.isRunning) {
            await _restartCamera();
          }
          return;
        }

        // Fallback natif iOS: tester si MobileScanner AVFoundation démarre
        try {
          await _scannerController.start();
          if (!mounted) return;
          setState(() {
            _hasPermission = true;
            _isPermissionPermanentlyDenied = false;
            _isCheckingPermission = false;
          });
          return;
        } catch (_) {
          // Refusé par l'utilisateur sous iOS
        }

        if (!mounted) return;
        setState(() {
          _hasPermission = false;
          _isPermissionPermanentlyDenied = status.isPermanentlyDenied;
          _isCheckingPermission = false;
        });
        return;
      }

      // --- LOGIQUE ANDROID (STRICTEMENT INCHANGÉE) ---
      var status = await Permission.camera.status;
      if (!status.isGranted && !status.isPermanentlyDenied) {
        status = await Permission.camera.request();
      }

      if (!mounted) return;
      if (status.isGranted) {
        final wasAlreadyGranted = _hasPermission;
        setState(() {
          _hasPermission = true;
          _isPermissionPermanentlyDenied = false;
          _isCheckingPermission = false;
        });
        // MobileScanner has autoStart: true, so it will start itself on mount.
        // Only restart explicitly if it was already mounted and isn't running.
        if (wasAlreadyGranted && !_scannerController.value.isRunning) {
          await _restartCamera();
        }
      } else if (status.isPermanentlyDenied) {
        setState(() {
          _hasPermission = false;
          _isPermissionPermanentlyDenied = true;
          _isCheckingPermission = false;
        });
      } else {
        setState(() {
          _hasPermission = false;
          _isPermissionPermanentlyDenied = false;
          _isCheckingPermission = false;
        });
      }
    } catch (e) {
      debugPrint('Permission error: $e');
      if (mounted) {
        setState(() {
          _isCheckingPermission = false;
        });
      }
    }
  }

  Future<void> _restartCamera() async {
    if (!_hasPermission || !mounted) return;
    try {
      if (_scannerController.value.isRunning) {
        await _scannerController.stop();
      }
      await Future.delayed(const Duration(milliseconds: 150));
      if (mounted && _hasPermission) {
        await _scannerController.start();
      }
    } catch (e) {
      debugPrint('Error restarting camera: $e');
    }
    if (mounted) setState(() {});
  }

  Future<String?> _captureViewfinderBase64() async {
    Uint8List? imageBytes = _lastFrameBytes;
    bool isPng = false;
    if (imageBytes == null || imageBytes.isEmpty) {
      try {
        final boundary = _viewfinderKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary != null) {
          final image = await boundary.toImage(pixelRatio: 1.5);
          final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
          if (byteData != null) {
            imageBytes = byteData.buffer.asUint8List();
            isPng = true;
          }
        }
      } catch (err) {
        debugPrint('Viewfinder capture error: $err');
      }
    }
    if (imageBytes == null || imageBytes.isEmpty) return null;
    final prefix = isPng ? 'data:image/png;base64,' : 'data:image/jpeg;base64,';
    return '$prefix${base64Encode(imageBytes)}';
  }

  /// Instant direct scan of whatever is currently in the camera viewfinder frame (NO external camera app)
  Future<void> _handleDirectScan() async {
    if (_isProcessing || _isResultSheetOpen) return;

    final String? imageSrc = await _captureViewfinderBase64();
    if (!mounted) return;
    final scanTimestamp = DateTime.now();

    _focusTimer?.cancel();
    setState(() {
      _isProcessing = true;
      _focusPointOffset = null;
    });

    try {
      final patientProvider = context.read<PatientProvider>();
      final product = await patientProvider.getProduit(imageSrc: imageSrc);
      await _ensurePatientDataLoaded();

      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        await _showProductResultSheet(
          product,
          captureBase64: imageSrc,
          scanType: 'photo',
          scanTimestamp: scanTimestamp,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        await _showProductResultSheet(
          null,
          captureBase64: imageSrc,
          scanType: 'photo',
          scanTimestamp: scanTimestamp,
        );
      }
    }
  }

  /// Scan from Gallery
  Future<void> _handleGalleryScan() async {
    if (_isProcessing || _isResultSheetOpen) return;

    try {
      final XFile? pickedFile = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 75,
      );

      if (pickedFile == null) return;

      setState(() {
        _isProcessing = true;
      });

      final scanTimestamp = DateTime.now();
      final bytes = await pickedFile.readAsBytes();
      final base64Image = base64Encode(bytes);
      final imageSrc = 'data:image/jpeg;base64,$base64Image';

      if (!mounted) return;
      try {
        final patientProvider = context.read<PatientProvider>();
        final product = await patientProvider.getProduit(imageSrc: imageSrc);
        await _ensurePatientDataLoaded();

        if (mounted) {
          setState(() {
            _isProcessing = false;
          });
          await _showProductResultSheet(
            product,
            captureBase64: imageSrc,
            scanType: 'galerie',
            scanTimestamp: scanTimestamp,
          );
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _isProcessing = false;
          });
          await _showProductResultSheet(
            null,
            captureBase64: imageSrc,
            scanType: 'galerie',
            scanTimestamp: scanTimestamp,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        await _showProductResultSheet(
          null,
          scanType: 'galerie',
          scanTimestamp: DateTime.now(),
        );
      }
    }
  }

  dynamic _findMedicamentByBarcode(List<dynamic> allMeds, String rawCode) {
    final cleanCode = rawCode.trim();
    if (cleanCode.isEmpty) return null;
    final noLeadingZeros = cleanCode.replaceFirst(RegExp(r'^0+'), '');

    for (final m in allMeds) {
      if (m is! Map) continue;
      final codeStr = (m['code_barre'] ?? m['code'] ?? '').toString().trim();
      if (codeStr.isEmpty) continue;
      if (codeStr == cleanCode ||
          (noLeadingZeros.isNotEmpty &&
              codeStr.replaceFirst(RegExp(r'^0+'), '') == noLeadingZeros)) {
        return m;
      }
    }
    return null;
  }

  bool _hasValidEanChecksum(String digits) {
    final len = digits.length;
    if (len != 8 && len != 12 && len != 13) return false;
    int sum = 0;
    for (int i = 0; i < len - 1; i++) {
      final d = digits.codeUnitAt(i) - 48;
      if (d < 0 || d > 9) return false;
      final weight = ((len - 2 - i) % 2 == 0) ? 3 : 1;
      sum += d * weight;
    }
    final check = (10 - (sum % 10)) % 10;
    return check == (digits.codeUnitAt(len - 1) - 48);
  }

  bool _isPlausibleBarcode(Barcode barcode, String code) {
    if (code.isEmpty) return false;
    final fmt = barcode.format;
    if (fmt == BarcodeFormat.qrCode || fmt == BarcodeFormat.dataMatrix) {
      return code.length >= 3;
    }
    if (fmt == BarcodeFormat.ean13) {
      return RegExp(r'^\d{13}$').hasMatch(code) && _hasValidEanChecksum(code);
    }
    if (fmt == BarcodeFormat.ean8) {
      return RegExp(r'^\d{8}$').hasMatch(code) && _hasValidEanChecksum(code);
    }
    if (fmt == BarcodeFormat.upcA) {
      return RegExp(r'^\d{12}$').hasMatch(code) && _hasValidEanChecksum(code);
    }
    if (fmt == BarcodeFormat.upcE) {
      return RegExp(r'^\d{6,8}$').hasMatch(code);
    }
    if (fmt == BarcodeFormat.code128) {
      return code.length >= 6 && RegExp(r'^[A-Za-z0-9\-_.]+$').hasMatch(code);
    }
    return code.length >= 6;
  }

  void _resetBarcodeCandidate() {
    _pendingBarcodeCandidate = null;
    _pendingBarcodeAt = null;
    _pendingBarcodeHits = 0;
  }

  /// Extrait l'EAN-13 d'un DataMatrix/QR GS1 pharmaceutique (`]d201...` ou `(01)0...`) si présent,
  /// sinon retourne le code tel quel sans changer le comportement normal.
  String _normalizeScannedCode(String rawCode) {
    final trimmed = rawCode.trim();
    if (trimmed.isEmpty) return trimmed;
    final cleaned = trimmed.replaceFirst(RegExp(r'^\][dCQe][0-9]'), '');
    final gs1Match = RegExp(r'^(?:\(01\)|01)(\d{14})').firstMatch(cleaned);
    if (gs1Match != null) {
      final gtin14 = gs1Match.group(1)!;
      final candidate13 = gtin14.startsWith('0') ? gtin14.substring(1) : gtin14;
      if (candidate13.length == 13 && _hasValidEanChecksum(candidate13)) {
        return candidate13;
      }
    }
    return trimmed;
  }

  /// Handle automatic barcode detection (100% unlimited, never consumes the 3/day photo scan quota)
  Future<void> _handleBarcodeDetected(String rawCode) async {
    if (_isProcessing || _isResultSheetOpen) return;
    final cleanCode = _normalizeScannedCode(rawCode);
    if (cleanCode.isEmpty) return;

    final scanTimestamp = DateTime.now();
    // Retour haptique instantané + arrêt immédiat du flux caméra pendant la requête
    unawaited(HapticFeedback.mediumImpact());
    unawaited(_scannerController.stop().catchError((_) {}));

    // Utiliser immédiatement la dernière frame en mémoire (0 ms) sans bloquer sur toImage()
    String? captureBase64;
    if (_lastFrameBytes != null && _lastFrameBytes!.isNotEmpty) {
      captureBase64 = 'data:image/jpeg;base64,${base64Encode(_lastFrameBytes!)}';
    }

    _focusTimer?.cancel();
    setState(() {
      _isProcessing = true;
      _focusPointOffset = null;
    });

    final patientProvider = context.read<PatientProvider>();
    final resolvedArgs = _resolveRouteArgs();

    // Lancer EN PARALLÈLE l'appel API /patient/getProduitByCodeBarre et le préchargement patient
    // (au lieu d'attendre jusqu'à 6s avant même d'appeler l'API).
    Map<String, dynamic>? serverBarcodeResult;
    await Future.wait([
      patientProvider
          .getProduitByCodeBarre(
            cleanCode,
            patientId: resolvedArgs.patientId,
          )
          .then((res) => serverBarcodeResult = res)
          .catchError((_) => null),
      _ensurePatientDataLoaded(),
    ]);
    if (!mounted) return;

    Map<String, dynamic> productResult;
    final resolvedServerResult = serverBarcodeResult;
    if (resolvedServerResult != null) {
      productResult = resolvedServerResult;
    } else {
      // Fallback local si le serveur est injoignable
      dynamic matchedLocal = _findMedicamentByBarcode(
        patientProvider.allMedicamentsList,
        cleanCode,
      );

      if (matchedLocal == null) {
        try {
          await patientProvider.fetchAllMedicaments().timeout(const Duration(seconds: 6));
        } catch (_) {}
        if (!mounted) return;
        matchedLocal = _findMedicamentByBarcode(
          patientProvider.allMedicamentsList,
          cleanCode,
        );
      }

      if (matchedLocal != null) {
        final enriched = patientProvider.enrichMedicamentWithStoredInteractions(
          Map<String, dynamic>.from(matchedLocal as Map),
        );
        productResult = {
          ...enriched,
          'is_match_found': true,
          'matched_product_name': enriched['produit'] ?? enriched['nom'] ?? 'Médicament',
          'code_barre': cleanCode,
          'dci': enriched['dci'] ?? enriched['dosage'] ?? enriched['composition'],
          'indication': enriched['indication'] ?? enriched['contre_indication'],
          'classes': enriched['classes'] ?? enriched['forme'],
          'mode_voie_administration': enriched['mode_voie_administration'] ?? enriched['voie'],
          'prise_repas': enriched['prise_repas'],
          'grossesse': enriched['grossesse'],
          'allaitement': enriched['allaitement'],
          'association_precaution': enriched['association_precaution'] ?? enriched['precaution_emploi'],
          'association_dangereuse': enriched['association_dangereuse'] ?? enriched['interaction_dangereuse'],
        };
      } else {
        productResult = {
          'is_match_found': false,
          'code_barre': cleanCode,
          'message': 'Le produit scanné ne correspond pas à un médicament',
        };
      }
    }

    if (mounted) {
      setState(() {
        _isProcessing = false;
      });
      await _showProductResultSheet(
        productResult,
        isBarcodeScan: true,
        captureBase64: captureBase64,
        scanType: 'qrcode',
        scanTimestamp: scanTimestamp,
      );
    }
  }

  Widget _buildInteractionAlertBanner(Map<String, dynamic> interaction) {
    final level = (interaction['level'] ?? 'none').toString();
    final title = (interaction['title'] ?? 'Aucune interaction détectée').toString();
    final details = (interaction['details'] ?? '').toString().trim();
    final scannedDci = (interaction['scannedDci'] ?? '').toString().trim();

    final Color bgColor;
    final Color borderColor;
    final Color iconBgColor;
    final Color textColor;
    final IconData iconData;

    if (level == 'danger') {
      bgColor = const Color(0xFFFEF2F2);
      borderColor = const Color(0xFFEF4444);
      iconBgColor = const Color(0xFFFEE2E2);
      textColor = const Color(0xFFB91C1C);
      iconData = LucideIcons.octagonAlert;
    } else if (level == 'precaution') {
      bgColor = const Color(0xFFFFFBEB);
      borderColor = const Color(0xFFF59E0B);
      iconBgColor = const Color(0xFFFEF3C7);
      textColor = const Color(0xFFB45309);
      iconData = LucideIcons.triangleAlert;
    } else {
      bgColor = const Color(0xFFECFDF5);
      borderColor = const Color(0xFF10B981);
      iconBgColor = const Color(0xFFD1FAE5);
      textColor = const Color(0xFF047857);
      iconData = LucideIcons.shieldCheck;
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: borderColor.withValues(alpha: 0.14),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconBgColor,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(iconData, color: textColor, size: 21),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: textColor,
                    height: 1.25,
                  ),
                ),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    details,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textColor.withValues(alpha: 0.88),
                      height: 1.3,
                    ),
                  ),
                ],
                if (level == 'none') ...[
                  const SizedBox(height: 4),
                  const Text(
                    'Il faut toujours vérifier avec votre médecin et votre pharmacien.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFDC2626),
                      height: 1.3,
                    ),
                  ),
                ],
                if (scannedDci.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: iconBgColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'DCI : $scannedDci',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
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

  Future<void> _openRcpPdf(
    Map<String, dynamic> prod,
    BuildContext sheetCtx,
  ) async {
    final rawBase64 = (prod['rcp_base64'] ?? '').toString().trim();
    final rawLink = (prod['lien_rcp'] ??
            prod['rcp_pdf'] ??
            prod['rcp'] ??
            prod['lien_notice'] ??
            '')
        .toString()
        .trim();

    if (rawBase64.isNotEmpty && rawBase64.toLowerCase() != 'null') {
      try {
        final b64Clean = (rawBase64.contains(',')
                ? rawBase64.split(',').last
                : rawBase64)
            .replaceAll(RegExp(r'\s+'), '');
        final bytes = base64Decode(b64Clean);
        final tempDir = await getTemporaryDirectory();
        final rawName = (prod['matched_product_name'] ??
                prod['produit'] ??
                prod['nom'] ??
                'medicament')
            .toString()
            .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
        final file = File(
          '${tempDir.path}${Platform.pathSeparator}rcp_${rawName}_${DateTime.now().millisecondsSinceEpoch}.pdf',
        );
        await file.writeAsBytes(bytes, flush: true);
        final openResult = await OpenFilex.open(file.path, type: 'application/pdf');
        if (openResult.type != ResultType.done && sheetCtx.mounted) {
          AppToast.showError(
            'Impossible d\'ouvrir le fichier RCP PDF',
            sheetCtx,
          );
        }
        return;
      } catch (e) {
        debugPrint('Error decoding/opening rcp_base64: $e');
        if (sheetCtx.mounted) {
          AppToast.showError(
            'Impossible d\'ouvrir le fichier RCP PDF',
            sheetCtx,
          );
        }
        return;
      }
    }

    if (rawLink.isNotEmpty && rawLink.toLowerCase() != 'null') {
      final urlStr = (rawLink.startsWith('http://') || rawLink.startsWith('https://'))
          ? rawLink
          : '${AppConstants.backBaseUrl}${rawLink.startsWith('/') ? rawLink.substring(1) : rawLink}';
      final uri = Uri.tryParse(urlStr);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }

    if (sheetCtx.mounted) {
      AppToast.showInfo(
        'Aucun fichier RCP disponible pour ce médicament pour le moment',
        sheetCtx,
      );
    }
  }

  /// Show product bottom sheet popup (100% identical to React CamPhotoPopup.jsx)
  Future<void> _showProductResultSheet(
    Map<String, dynamic>? product, {
    bool isBarcodeScan = false,
    String? captureBase64,
    String? scanType,
    DateTime? scanTimestamp,
  }) async {
    if (_isResultSheetOpen) return;
    _isResultSheetOpen = true;
    try {
      await _scannerController.stop();
    } catch (_) {}

    if (!mounted) {
      _isResultSheetOpen = false;
      return;
    }
    final resolvedArgs = _resolveRouteArgs();
    final patientProvider = context.read<PatientProvider>();
    final bool isServerCheckedProduct = product != null &&
        (product['interaction_checked_by_server'] == true ||
            (product.containsKey('association_dangereuse') &&
                product.containsKey('association_precaution')));
    final Map<String, dynamic>? workingProduct = product != null
        ? (isServerCheckedProduct
            ? Map<String, dynamic>.from(product)
            : patientProvider.enrichMedicamentWithStoredInteractions(Map<String, dynamic>.from(product)))
        : null;

    bool isDeclaring = false;
    bool isDeclared = false;

    try {
      await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer<PatientProvider>(
        builder: (consumerCtx, livePatientProv, _) {
          return StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              final currentProd = workingProduct != null
                  ? (isServerCheckedProduct
                      ? Map<String, dynamic>.from(workingProduct)
                      : livePatientProv.enrichMedicamentWithStoredInteractions(
                          Map<String, dynamic>.from(workingProduct),
                        ))
                  : null;
              final isLimitReached = !isBarcodeScan &&
                  currentProd != null &&
                  (currentProd['limit_reached'] == true ||
                      currentProd['limit_reached']?.toString().toLowerCase() == 'true' ||
                      currentProd['limit_reached'] == 1);

              final explicitNoMatch = currentProd != null &&
                  (currentProd['is_match_found'] == false ||
                      currentProd['is_match_found']?.toString().toLowerCase() == 'false');

              final isMatchFound = !isLimitReached &&
                  !explicitNoMatch &&
                  currentProd != null &&
                  (currentProd['is_match_found'] == true ||
                      currentProd['matched_product_name'] != null ||
                      currentProd['produit'] != null ||
                      currentProd['nom'] != null);

              final productName = currentProd?['matched_product_name'] ??
                  currentProd?['produit'] ??
                  currentProd?['nom'] ??
                  currentProd?['detected_name_from_image'] ??
                  'Médicament détecté';

              final interaction = isMatchFound
                  ? livePatientProv.evaluateDrugInteraction(
                      currentProd,
                      extraTreatments: resolvedArgs.extraTreatments,
                    )
                  : <String, dynamic>{'level': 'none', 'title': 'Aucune interaction détectée'};

              final sameDciConflict = isMatchFound
                  ? livePatientProv.findSameDciConflict(
                      currentProd,
                      extraTreatments: resolvedArgs.extraTreatments,
                    )
                  : null;

          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.86,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(26),
                topRight: Radius.circular(26),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 30,
                  offset: Offset(0, -6),
                ),
              ],
            ),
            padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(context).padding.bottom + 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Sheet Handle (toujours fixe en haut)
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE4EAF3),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [

                  if (isLimitReached) ...[
                    // Limit Reached View
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(
                              LucideIcons.alertTriangle,
                              color: Color(0xFFD97706),
                              size: 30,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            (currentProd['matched_product_name'] ??
                                    '⚠️ Limite de scans atteinte (3 max / jour)')
                                .toString(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB45309),
                            ),
                          ),
                          if (currentProd['classes'] != null &&
                              currentProd['classes'].toString().trim().isNotEmpty &&
                              currentProd['classes'].toString().trim() != '-') ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF2F2),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: const Color(0xFFFECACA)),
                              ),
                              child: Text(
                                currentProd['classes'].toString(),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            (currentProd['message'] ??
                                    currentProd['dci'] ??
                                    'Vous avez atteint votre limite de 3 scans par jour. Réessayez demain.')
                                .toString(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1F2937),
                              height: 1.4,
                            ),
                          ),
                          if (currentProd['indication'] != null &&
                              currentProd['indication'].toString().trim().isNotEmpty &&
                              currentProd['indication'].toString().trim() != '-') ...[
                            const SizedBox(height: 8),
                            Text(
                              currentProd['indication'].toString(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF6B7280),
                                height: 1.4,
                              ),
                            ),
                          ],
                          if (currentProd['mode_voie_administration'] != null &&
                              currentProd['mode_voie_administration'].toString().trim().isNotEmpty &&
                              currentProd['mode_voie_administration'].toString().trim() != '-') ...[
                            const SizedBox(height: 6),
                            Text(
                              currentProd['mode_voie_administration'].toString(),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4B5563),
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFEF4444),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                elevation: 3,
                                shadowColor: const Color(0xFFEF4444).withValues(alpha: 0.28),
                              ),
                              child: const Text(
                                'Fermer',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (isMatchFound) ...[
                    // ─── TOP DRUG INTERACTION BANNER (VERT / ORANGÉ / ROUGE) ───
                    _buildInteractionAlertBanner(interaction),

                    if (sameDciConflict != null)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFD97706), width: 1.5),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(
                                LucideIcons.triangleAlert,
                                color: Color(0xFFB45309),
                                size: 21,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Alerte : plusieurs spécialités avec la même DCI',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFB45309),
                                      height: 1.25,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'DCI : ${sameDciConflict['dci']} — déjà présente dans votre traitement : ${(sameDciConflict['specialties'] as List).join(' • ')}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFFB45309).withValues(alpha: 0.90),
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                    // Match Found Header with Edit Associations button
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            productName.toString(),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: _navy,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Key-value specifications
                    ...[
                      ['Composant (DCI)', currentProd['dci']],
                      if ((interaction['associationPrecaution'] ?? '').toString().trim().isNotEmpty)
                        ['Association précaution (DCI)', interaction['associationPrecaution']],
                      if ((interaction['associationDangereuse'] ?? '').toString().trim().isNotEmpty)
                        ['Association dangereuse (DCI)', interaction['associationDangereuse']],
                      [
                        'Contre-indication',
                        (currentProd['indication'] != null &&
                                currentProd['indication'].toString().trim().isNotEmpty)
                            ? currentProd['indication']
                            : ((currentProd['rcp_base64'] ?? '').toString().trim().isNotEmpty
                                ? '—'
                                : null),
                      ],
                      ['Classe', currentProd['classes']],
                      ["Mode & voie d'administration", currentProd['mode_voie_administration']],
                      ['Prise par rapport au repas', currentProd['prise_repas']],
                      ['Grossesse', currentProd['grossesse']],
                      ['Allaitement', currentProd['allaitement']],
                    ].where((row) => row[1] != null && row[1].toString().trim().isNotEmpty).map((row) {
                      final isContreIndication = row[0] == 'Contre-indication';
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  row[0]!.toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF9CA3AF),
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                if (isContreIndication)
                                  InkWell(
                                    onTap: () => _openRcpPdf(currentProd, sheetCtx),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF0FDF4),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: _green,
                                          width: 1.2,
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            LucideIcons.fileText,
                                            size: 13,
                                            color: _greenDark,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'RCP',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: _greenDark,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              row[1]!.toString(),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1F2937),
                              ),
                            ),
                            const Divider(color: Color(0xFFF3F4F6), height: 12),
                          ],
                        ),
                      );
                    }),
                  ] else ...[
                    // No Match Found View
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(LucideIcons.alertTriangle, color: Color(0xFFEF4444), size: 30),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Aucun produit trouvé',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFFDC2626)),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Le produit scanné ne correspond pas à un médicament',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13.5, color: Color(0xFF9CA3AF), height: 1.4),
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFEF4444),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                elevation: 3,
                                shadowColor: const Color(0xFFEF4444).withValues(alpha: 0.28),
                              ),
                              child: const Text(
                                'Réessayer',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: (isDeclaring || isDeclared)
                                  ? null
                                  : () async {
                                      setSheetState(() => isDeclaring = true);
                                      final ok = await livePatientProv.declarerScan(
                                        captureBase64: captureBase64,
                                        codeBarre: currentProd?['code_barre']?.toString(),
                                        typeScan: scanType ?? (isBarcodeScan ? 'qrcode' : 'photo'),
                                        message: (currentProd?['message'] ??
                                                currentProd?['error_message'] ??
                                                'Aucun produit trouvé')
                                            .toString(),
                                        dateScan: scanTimestamp ?? DateTime.now(),
                                      );
                                      if (!sheetCtx.mounted) return;
                                      setSheetState(() {
                                        isDeclaring = false;
                                        if (ok) isDeclared = true;
                                      });
                                      if (ok) {
                                        AppToast.showSuccess(
                                          'Déclaration envoyée à l\'administrateur',
                                          sheetCtx,
                                        );
                                      } else {
                                        AppToast.showError(
                                          'Erreur lors de l\'envoi de la déclaration',
                                          sheetCtx,
                                        );
                                      }
                                    },
                              icon: isDeclaring
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      isDeclared ? LucideIcons.checkCircle : LucideIcons.send,
                                      size: 17,
                                    ),
                              label: Text(
                                isDeclaring
                                    ? 'Envoi en cours...'
                                    : (isDeclared ? 'Déclaré' : 'Déclarer'),
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isDeclared
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFF244082),
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: isDeclared
                                    ? const Color(0xFF10B981).withValues(alpha: 0.85)
                                    : const Color(0xFF244082).withValues(alpha: 0.65),
                                disabledForegroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                elevation: 2,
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

          // Boutons fixes toujours visibles en bas même sur petit écran (Ajouter une dispensation puis Fermer)
          if (!isLimitReached && isMatchFound) ...[
            const SizedBox(height: 12),
            const Divider(color: Color(0xFFF1F5F9), height: 1),
            const SizedBox(height: 12),
            if (!(() {
              final u = context.read<AuthProvider>().currentUser;
              final em = (u?.email ?? '').trim().toLowerCase();
              final lg = (u?.login ?? '').trim().toLowerCase();
              return em == 'test@gmail.com' || lg == 'test@gmail.com';
            }())) ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    final args = ModalRoute.of(context)?.settings.arguments;
                    final isSelection = args is Map && args['isSelectionMode'] == true;
                    final normalizedProd = <String, dynamic>{
                      ...currentProd,
                      if ((currentProd['produit'] ?? '').toString().trim().isEmpty)
                        'produit': productName,
                    };
                    final productPayload = {
                      'medicament_name': productName,
                      'code_barre': normalizedProd['code_barre'] ?? normalizedProd['code'],
                      'product': normalizedProd,
                      if (!isSelection) 'lockMedicament': true,
                      if (args is Map && args['patient'] != null)
                        'patient': args['patient'],
                      if (resolvedArgs.patientId != null)
                        'patientId': resolvedArgs.patientId,
                    };

                    Navigator.pop(ctx);
                    if (isSelection) {
                      Navigator.pop(context, productPayload);
                    } else {
                      Navigator.pushNamed(
                        context,
                        AppRoutes.ajouterDispensation,
                        arguments: productPayload,
                      );
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 3,
                    shadowColor: const Color(0xFF244082).withValues(alpha: 0.28),
                  ),
                  child: Text(
                    (ModalRoute.of(context)?.settings.arguments is Map &&
                            (ModalRoute.of(context)?.settings.arguments as Map)['isSelectionMode'] == true)
                        ? 'Sélectionner ce médicament'
                        : 'Ajouter une dispensation',
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  Navigator.pop(ctx);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 3,
                  shadowColor: const Color(0xFFEF4444).withValues(alpha: 0.28),
                ),
                child: const Text(
                  'Fermer',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ],
      ),
    );
            },
          );
        },
      ),
    );
    } finally {
      _isResultSheetOpen = false;
    }

    if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) {
      await _restartCamera();
    }
  }

  void _onBottomNavTapped(int index) {
    final user = context.read<AuthProvider>().currentUser;
    if (index == 0) {
      Navigator.pushReplacementNamed(context, user?.homeRoute ?? AppRoutes.homePatient);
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
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: _bgGrey,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // ─── HERO HEADER SECTION (Exact React CamPhotoPopup.jsx) ───
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(20, topPadding + 14, 20, 30),
              decoration: const BoxDecoration(
                image: DecorationImage(
                  image: AssetImage('assets/images/back-mobile.png'),
                  repeat: ImageRepeat.repeat,
                  opacity: 0.18,
                  scale: 1.5,
                ),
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

                  // Hero Icon Badge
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
                    child: const Icon(LucideIcons.camera, color: Colors.white, size: 28),
                  ),
                  const SizedBox(height: 12),

                  // Title
                  const Text(
                    'Scanner un produit',
                    style: TextStyle(
                      color: _navy,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // Subtitle
                  const Text(
                    'Identifiez vos produits instantanément',
                    style: TextStyle(
                      color: Color(0xFF4B6A3A),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),

            // Wave Divider
            CustomPaint(
              size: const Size(double.infinity, 24),
              painter: WavePainter(),
            ),

            // ─── BODY SECTION (Camera Card) ───
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
              child: Column(
                children: [
                  // Camera Card
                  Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF244082).withValues(alpha: 0.12),
                            blurRadius: 24,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          // Viewfinder Container wrapped in RepaintBoundary for instant on-screen capture
                          RepaintBoundary(
                            key: _viewfinderKey,
                            child: Container(
                              height: MediaQuery.of(context).size.height * 0.44,
                              color: const Color(0xFF0D1F3C),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (_isCheckingPermission)
                                    const Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          CircularProgressIndicator(
                                            color: _green,
                                            strokeWidth: 2.5,
                                          ),
                                          SizedBox(height: 14),
                                          Text(
                                            'Initialisation de la caméra...',
                                            style: TextStyle(color: Colors.white70, fontSize: 13),
                                          ),
                                        ],
                                      ),
                                    )
                                  else if (!_hasPermission)
                                    Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(14),
                                              decoration: BoxDecoration(
                                                color: Colors.white.withValues(alpha: 0.1),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                LucideIcons.cameraOff,
                                                color: Colors.white,
                                                size: 34,
                                              ),
                                            ),
                                            const SizedBox(height: 12),
                                            const Text(
                                              'Autorisation caméra requise',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 15,
                                              ),
                                              textAlign: TextAlign.center,
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              _isPermissionPermanentlyDenied
                                                  ? 'L\'accès caméra est bloqué dans les paramètres. Veuillez l\'autoriser pour scanner vos produits.'
                                                  : 'Veuillez accorder l\'accès à l\'appareil photo pour identifier vos produits instantanément.',
                                              style: const TextStyle(
                                                color: Colors.white70,
                                                fontSize: 12,
                                                height: 1.35,
                                              ),
                                              textAlign: TextAlign.center,
                                            ),
                                            const SizedBox(height: 16),
                                            ElevatedButton.icon(
                                              onPressed: _onPermissionButtonPressed,
                                              icon: Icon(
                                                _isPermissionPermanentlyDenied
                                                    ? LucideIcons.settings
                                                    : LucideIcons.camera,
                                                size: 16,
                                              ),
                                              label: Text(
                                                _isPermissionPermanentlyDenied
                                                    ? 'Ouvrir les paramètres'
                                                    : 'Autoriser la caméra',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: _green,
                                                foregroundColor: Colors.white,
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 18,
                                                  vertical: 10,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else
                                    // Scanner view with tap-to-focus
                                    LayoutBuilder(
                                      builder: (context, constraints) {
                                        return GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTapDown: (details) =>
                                              _handleTapToFocus(details, constraints),
                                          child: MobileScanner(
                                            controller: _scannerController,
                                            fit: BoxFit.cover,
                                            placeholderBuilder: (context) {
                                              return const ColoredBox(
                                                color: Color(0xFF0D1F3C),
                                                child: Center(
                                                  child: CircularProgressIndicator(
                                                    color: _green,
                                                    strokeWidth: 2.5,
                                                  ),
                                                ),
                                              );
                                            },
                                            errorBuilder: (context, error) {
                                              return Center(
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 20),
                                                  child: Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Container(
                                                        padding: const EdgeInsets.all(12),
                                                        decoration: BoxDecoration(
                                                          color: Colors.amber.withValues(alpha: 0.15),
                                                          shape: BoxShape.circle,
                                                        ),
                                                        child: const Icon(
                                                          LucideIcons.alertTriangle,
                                                          color: Colors.amber,
                                                          size: 32,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 12),
                                                      const Text(
                                                        'Impossible d\'activer la caméra',
                                                        style: TextStyle(
                                                          color: Colors.white,
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 15,
                                                        ),
                                                        textAlign: TextAlign.center,
                                                      ),
                                                      const SizedBox(height: 6),
                                                      const Text(
                                                        'Une erreur est survenue lors de l\'initialisation de la caméra.',
                                                        style: TextStyle(
                                                          color: Colors.white70,
                                                          fontSize: 12,
                                                          height: 1.3,
                                                        ),
                                                        textAlign: TextAlign.center,
                                                      ),
                                                      const SizedBox(height: 14),
                                                      ElevatedButton.icon(
                                                        onPressed: _restartCamera,
                                                        icon: const Icon(LucideIcons.refreshCw, size: 16),
                                                        label: const Text(
                                                          'Réessayer',
                                                          style: TextStyle(fontWeight: FontWeight.w600),
                                                        ),
                                                        style: ElevatedButton.styleFrom(
                                                          backgroundColor: _green,
                                                          foregroundColor: Colors.white,
                                                          padding: const EdgeInsets.symmetric(
                                                            horizontal: 16,
                                                            vertical: 9,
                                                          ),
                                                          shape: RoundedRectangleBorder(
                                                            borderRadius: BorderRadius.circular(10),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                            onDetect: (capture) {
                                              if (_isResultSheetOpen || _isProcessing) return;
                                              _lastFrameBytes = capture.image;
                                              final barcodes = capture.barcodes;
                                              if (barcodes.isEmpty) return;

                                              Barcode? matchedBarcode;
                                              String matchedCode = '';
                                              for (final b in barcodes) {
                                                final raw = (b.rawValue ?? '').trim();
                                                if (_isPlausibleBarcode(b, raw)) {
                                                  matchedBarcode = b;
                                                  matchedCode = raw;
                                                  break;
                                                }
                                              }
                                              if (matchedBarcode == null || matchedCode.isEmpty) {
                                                return;
                                              }

                                              // QR Code & DataMatrix ont une correction d'erreur intégrée -> déclenchement immédiat
                                              final is2dCode =
                                                  matchedBarcode.format == BarcodeFormat.qrCode ||
                                                  matchedBarcode.format == BarcodeFormat.dataMatrix;
                                              if (is2dCode) {
                                                _resetBarcodeCandidate();
                                                _handleBarcodeDetected(matchedCode);
                                                return;
                                              }

                                              // Codes-barres 1D : exiger 2 détections identiques rapprochées (< 2s) pour éliminer les faux positifs
                                              final now = DateTime.now();
                                              if (_pendingBarcodeCandidate == matchedCode &&
                                                  _pendingBarcodeAt != null &&
                                                  now.difference(_pendingBarcodeAt!).inMilliseconds <= 2000) {
                                                _pendingBarcodeHits++;
                                              } else {
                                                _pendingBarcodeCandidate = matchedCode;
                                                _pendingBarcodeAt = now;
                                                _pendingBarcodeHits = 1;
                                              }

                                              if (_pendingBarcodeHits >= 2) {
                                                _resetBarcodeCandidate();
                                                _handleBarcodeDetected(matchedCode);
                                              }
                                            },
                                          ),
                                        );
                                      },
                                    ),

                                  if (_hasPermission) ...[
                                    // 4 Green Corner Brackets
                                    // Top-Left
                                    Positioned(
                                      top: 14,
                                      left: 14,
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            top: BorderSide(color: _green, width: 3.5),
                                            left: BorderSide(color: _green, width: 3.5),
                                          ),
                                          borderRadius: BorderRadius.only(topLeft: Radius.circular(5)),
                                        ),
                                      ),
                                    ),
                                    // Top-Right
                                    Positioned(
                                      top: 14,
                                      right: 14,
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            top: BorderSide(color: _green, width: 3.5),
                                            right: BorderSide(color: _green, width: 3.5),
                                          ),
                                          borderRadius: BorderRadius.only(topRight: Radius.circular(5)),
                                        ),
                                      ),
                                    ),
                                    // Bottom-Left
                                    Positioned(
                                      bottom: 14,
                                      left: 14,
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(color: _green, width: 3.5),
                                            left: BorderSide(color: _green, width: 3.5),
                                          ),
                                          borderRadius: BorderRadius.only(bottomLeft: Radius.circular(5)),
                                        ),
                                      ),
                                    ),
                                    // Bottom-Right
                                    Positioned(
                                      bottom: 14,
                                      right: 14,
                                      child: Container(
                                        width: 26,
                                        height: 26,
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(color: _green, width: 3.5),
                                            right: BorderSide(color: _green, width: 3.5),
                                          ),
                                          borderRadius: BorderRadius.only(bottomRight: Radius.circular(5)),
                                        ),
                                      ),
                                    ),

                                    // Controls (Torch, Flip Camera)
                                    Positioned(
                                      top: 12,
                                      right: 12,
                                      child: Row(
                                        children: [
                                          InkWell(
                                            onTap: () {
                                              try {
                                                _scannerController.toggleTorch();
                                              } catch (_) {}
                                            },
                                            borderRadius: BorderRadius.circular(30),
                                            child: Container(
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(
                                                color: Colors.black45,
                                                borderRadius: BorderRadius.circular(30),
                                              ),
                                              child: const Icon(LucideIcons.zap, color: Colors.white, size: 18),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          InkWell(
                                            onTap: () {
                                              try {
                                                _scannerController.switchCamera();
                                              } catch (_) {}
                                            },
                                            borderRadius: BorderRadius.circular(30),
                                            child: Container(
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(
                                                color: Colors.black45,
                                                borderRadius: BorderRadius.circular(30),
                                              ),
                                              child: const Icon(LucideIcons.switchCamera, color: Colors.white, size: 18),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),

                                    if (_focusPointOffset != null && !_isProcessing)
                                      Positioned(
                                        left: _focusPointOffset!.dx - 28,
                                        top: _focusPointOffset!.dy - 28,
                                        child: IgnorePointer(
                                          child: TweenAnimationBuilder<double>(
                                            key: ValueKey(_focusAnimKey),
                                            tween: Tween(begin: 1.3, end: 1.0),
                                            duration: const Duration(milliseconds: 220),
                                            curve: Curves.easeOutBack,
                                            builder: (context, scale, child) {
                                              return Transform.scale(scale: scale, child: child);
                                            },
                                            child: Container(
                                              width: 56,
                                              height: 56,
                                              decoration: BoxDecoration(
                                                borderRadius: BorderRadius.circular(14),
                                                border: Border.all(color: _green, width: 2.2),
                                                color: _green.withValues(alpha: 0.12),
                                              ),
                                              child: Center(
                                                child: Container(
                                                  width: 6,
                                                  height: 6,
                                                  decoration: const BoxDecoration(
                                                    color: _green,
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],

                                  // Processing Overlay on top of camera
                                  if (_isProcessing)
                                    Positioned.fill(
                                      child: Container(
                                        color: Colors.black.withValues(alpha: 0.72),
                                        child: const Center(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              SizedBox(
                                                width: 44,
                                                height: 44,
                                                child: CircularProgressIndicator(
                                                  color: _green,
                                                  strokeWidth: 3.5,
                                                ),
                                              ),
                                              SizedBox(height: 16),
                                              Text(
                                                'Analyse en cours…',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                              SizedBox(height: 4),
                                              Text(
                                                'Identification du médicament',
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: Colors.white70,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),

                          // Scan & Upload Buttons
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                // Main Action Button: Scanner le produit (Instantly scans the aimed product in the current viewfinder)
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    onPressed: _isProcessing
                                        ? null
                                        : (_hasPermission ? _handleDirectScan : _onPermissionButtonPressed),
                                    icon: const Icon(LucideIcons.scanLine, size: 20),
                                    label: Text(
                                      _hasPermission ? 'Scanner le produit' : 'Autoriser la caméra',
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _green,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 15),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                      elevation: 3,
                                      shadowColor: _green.withValues(alpha: 0.35),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // Secondary Action: Choisir depuis la galerie
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: _isProcessing ? null : _handleGalleryScan,
                                    icon: const Icon(LucideIcons.image, size: 18, color: _green),
                                    label: const Text(
                                      'Choisir depuis la galerie',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: _green,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: _green, width: 1.5),
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                      backgroundColor: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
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
}
