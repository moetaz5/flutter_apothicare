import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/models/user_model.dart';
import '../../../core/network/api_client.dart';

class TableauGardePdfService {
  static const double _pageWidthPx = 1240;
  static const double _pageHeightPx = 1754;
  static const double _marginX = 56;
  static const double _contentWidth = _pageWidthPx - (_marginX * 2);
  static const double _bottomLimit = _pageHeightPx - 56;

  static const Color _navy = Color(0xFF163820);
  static const Color _headerGreenText = Color(0xFF488349);
  static const Color _headerGreenBg = Color(0xFFF0F3ED);
  static const Color _borderColor = Color(0xFFD1D5DB);
  static const Color _subTextColor = Color(0xFF475569);

  static final Dio _binaryDio = _createBinaryDio();

  static Dio _createBinaryDio() {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 12),
        responseType: ResponseType.bytes,
        validateStatus: (s) => s != null && s < 500,
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.connectionTimeout = const Duration(seconds: 8);
        return client;
      },
    );
    return dio;
  }

  /// Ouvre ou imprime le PDF du tableau de garde sélectionné.
  /// Essaie d'abord le PDF officiel généré par le backend (`garde/getPdfNew/:tva`),
  /// puis génère fidèlement le PDF A4 localement si aucun PDF serveur n'est disponible.
  static Future<void> printOrOpenTableau({
    required int zoneId,
    required String zoneName,
    int? idGouvernorat,
    required List<Map<String, dynamic>> entities,
    required List<Map<String, dynamic>> joursFeries,
    UserModel? currentUser,
  }) async {
    Uint8List? pdfBytes = await _fetchServerPdf(zoneId, currentUser);

    pdfBytes ??= await _buildLocalTableauPdf(
      zoneId: zoneId,
      zoneName: zoneName,
      idGouvernorat: idGouvernorat,
      entities: entities,
      joursFeries: joursFeries,
    );

    final dir = await getTemporaryDirectory();
    final safeZone = zoneName.trim().isNotEmpty
        ? zoneName.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        : 'zone_$zoneId';
    final file = File('${dir.path}/Tableau_de_garde_$safeZone.pdf');
    await file.writeAsBytes(pdfBytes, flush: true);

    unawaited(_logImpressionHistorique());

    final openRes = await OpenFilex.open(file.path, type: 'application/pdf');
    if (openRes.type != ResultType.done) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/pdf')],
          text: 'Tableau de garde - $zoneName',
        ),
      );
    }
  }

  static Future<void> _logImpressionHistorique() async {
    try {
      await ApiClient().post(
        'garde/updateHistorique',
        data: {},
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {}
  }

  static Future<Uint8List?> _fetchServerPdf(
    int zoneId,
    UserModel? currentUser,
  ) async {
    try {
      final candidates = <String>[];
      final userCnopt = currentUser?.numCnopt?.trim() ?? '';
      if (currentUser?.idGarde == zoneId && userCnopt.isNotEmpty) {
        candidates.add(userCnopt);
      } else {
        final res = await ApiClient().post(
          'user/getPharmaciensByTbGardeLight',
          data: {'id_zonegarde': zoneId},
          timeout: const Duration(seconds: 10),
        );
        if (res.statusCode == 200 && res.data is List) {
          for (final item in (res.data as List)) {
            if (item is Map) {
              final tva = item['tva']?.toString().trim() ?? '';
              if (tva.isNotEmpty && !candidates.contains(tva)) {
                candidates.add(tva);
                if (candidates.length >= 3) break;
              }
            }
          }
        }
      }

      final ts = DateTime.now().millisecondsSinceEpoch;
      for (final tva in candidates) {
        final encodedTva = Uri.encodeComponent(tva);
        final url = '${AppConstants.backBaseUrl}garde/getPdfNew/$encodedTva?t=$ts';
        final response = await _binaryDio.get<List<int>>(url);
        final data = response.data;
        if (response.statusCode == 200 && data != null && data.length > 500) {
          if (data[0] == 0x25 &&
              data[1] == 0x50 &&
              data[2] == 0x44 &&
              data[3] == 0x46) {
            return Uint8List.fromList(data);
          }
        }
      }
    } catch (_) {}
    return null;
  }

  static ({String dateDebutFr, String dateFinFr, String todayYmd})
      _computeGardeDateRange() {
    final d = DateTime.now();
    // En Dart: DateTime.saturday == 6, DateTime.sunday == 7.
    final jsDay = d.weekday == DateTime.sunday ? 0 : d.weekday;
    final int diffToSaturday = jsDay == 6 ? (d.hour >= 8 ? 0 : 7) : jsDay + 1;

    final saturday = DateTime(d.year, d.month, d.day).subtract(
      Duration(days: diffToSaturday),
    );
    final friday = saturday.add(const Duration(days: 6));

    String fmtFr(DateTime dt) =>
        '${dt.day.toString().padLeft(2, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.year}';
    String fmtYmd(DateTime dt) =>
        '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

    return (
      dateDebutFr: fmtFr(saturday),
      dateFinFr: fmtFr(friday),
      todayYmd: fmtYmd(d),
    );
  }

  static Future<({String? logoBase64, Map<String, dynamic>? horaireDetails})>
      _fetchMetadata({
    required int zoneId,
    int? idGouvernorat,
    required String todayYmd,
  }) async {
    String? logoBase64;
    Map<String, dynamic>? horaireDetails;

    await Future.wait([
      () async {
        try {
          final res = await ApiClient().post(
            'garde/getLogo',
            data: {
              'id_gouvernorat': idGouvernorat,
              'id_tbgarde': zoneId,
            },
            timeout: const Duration(seconds: 6),
          );
          if (res.statusCode == 200 && res.data is Map) {
            final raw = (res.data as Map)['logo']?.toString().trim();
            if (raw != null && raw.isNotEmpty) {
              logoBase64 = raw;
            }
          }
        } catch (_) {}
      }(),
      () async {
        try {
          final res = await ApiClient().post(
            'horaire/getHoraireByZone',
            data: {'id_zone': zoneId, 'date': todayYmd},
            timeout: const Duration(seconds: 6),
          );
          if (res.statusCode == 200 && res.data is Map) {
            final details = (res.data as Map)['details'];
            if (details is String && details.trim().isNotEmpty) {
              final decoded = jsonDecode(details);
              if (decoded is Map) {
                horaireDetails = Map<String, dynamic>.from(decoded);
              }
            } else if (details is Map) {
              horaireDetails = Map<String, dynamic>.from(details);
            }
          }
        } catch (_) {}
      }(),
    ]);

    return (logoBase64: logoBase64, horaireDetails: horaireDetails);
  }

  static Future<ui.Image?> _decodeAssetImage(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image?> _decodeBase64Image(String? base64OrDataUrl) async {
    if (base64OrDataUrl == null || base64OrDataUrl.trim().isEmpty) return null;
    try {
      var raw = base64OrDataUrl.trim();
      final idx = raw.indexOf('base64,');
      if (idx != -1) {
        raw = raw.substring(idx + 7);
      }
      raw = raw.replaceAll(RegExp(r'\s+'), '');
      final bytes = base64Decode(raw);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List> _buildLocalTableauPdf({
    required int zoneId,
    required String zoneName,
    int? idGouvernorat,
    required List<Map<String, dynamic>> entities,
    required List<Map<String, dynamic>> joursFeries,
  }) async {
    final range = _computeGardeDateRange();
    final meta = await _fetchMetadata(
      zoneId: zoneId,
      idGouvernorat: idGouvernorat,
      todayYmd: range.todayYmd,
    );

    final ui.Image? appLogo = await _decodeAssetImage('assets/images/logo1.png');
    final ui.Image? cropLogo = await _decodeBase64Image(meta.logoBase64);

    final List<ui.Image> renderedPages = [];

    try {
      ui.PictureRecorder? recorder;
      Canvas? canvas;
      double y = 0;

      void startPage() {
        recorder = ui.PictureRecorder();
        canvas = Canvas(
          recorder!,
          const Rect.fromLTWH(0, 0, _pageWidthPx, _pageHeightPx),
        );
        canvas!.drawRect(
          const Rect.fromLTWH(0, 0, _pageWidthPx, _pageHeightPx),
          Paint()..color = Colors.white,
        );
        y = 48;
      }

      Future<void> finishPage() async {
        if (recorder == null) return;
        final picture = recorder!.endRecording();
        recorder = null;
        canvas = null;
        try {
          final img = await picture.toImage(
            _pageWidthPx.toInt(),
            _pageHeightPx.toInt(),
          );
          renderedPages.add(img);
        } finally {
          picture.dispose();
        }
      }

      void drawMainHeader() {
        final c = canvas!;
        final headerTop = y;
        double rightBottom = headerTop;
        double leftBottom = headerTop;

        if (appLogo != null) {
          const double targetW = 115;
          final double targetH = targetW * (appLogo.height / appLogo.width);
          paintImage(
            canvas: c,
            rect: Rect.fromLTWH(_marginX, headerTop, targetW, targetH),
            image: appLogo,
            fit: BoxFit.contain,
          );
          leftBottom = headerTop + targetH;
        }

        final double rightX = _pageWidthPx - _marginX - 110;
        double rightCursorY = headerTop;
        if (cropLogo != null) {
          const double cropW = 105;
          final double cropH =
              (cropW * (cropLogo.height / cropLogo.width)).clamp(40.0, 95.0);
          paintImage(
            canvas: c,
            rect: Rect.fromLTWH(rightX, rightCursorY, cropW, cropH),
            image: cropLogo,
            fit: BoxFit.contain,
          );
          rightCursorY += cropH + 8;
        }
        _paintQr(
          c,
          '${AppConstants.frontBaseUrl}geopharmacie/localisationPharmacies/',
          rightX + 8,
          rightCursorY,
          92,
        );
        rightBottom = rightCursorY + 92;

        final double titleAreaX = _marginX + 130;
        final double titleAreaW = _contentWidth - 260;
        double titleY = headerTop + 4;

        titleY += _drawText(
          c,
          'Tableau de Garde du ${range.dateDebutFr} au ${range.dateFinFr}',
          x: titleAreaX,
          y: titleY,
          maxWidth: titleAreaW,
          style: const TextStyle(
            color: _navy,
            fontSize: 25,
            fontWeight: FontWeight.w800,
          ),
          align: TextAlign.center,
        );
        titleY += 4;
        titleY += _drawText(
          c,
          'جدول المناوبة من ${range.dateDebutFr} إلى ${range.dateFinFr}',
          x: titleAreaX,
          y: titleY,
          maxWidth: titleAreaW,
          style: const TextStyle(
            color: _navy,
            fontSize: 25,
            fontWeight: FontWeight.w800,
          ),
          align: TextAlign.center,
          textDirection: TextDirection.rtl,
        );
        titleY += 8;
        titleY += _drawText(
          c,
          zoneName.toUpperCase(),
          x: titleAreaX,
          y: titleY,
          maxWidth: titleAreaW,
          style: const TextStyle(
            color: _headerGreenText,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
          align: TextAlign.center,
        );
        titleY += 6;
        titleY += _drawText(
          c,
          'Les pharmacies figurant dans ce tableau sont ouvertes de 08h30 à 19h30.',
          x: titleAreaX,
          y: titleY,
          maxWidth: titleAreaW,
          style: const TextStyle(
            color: _subTextColor,
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
          ),
          align: TextAlign.center,
        );
        titleY += 2;
        titleY += _drawText(
          c,
          'الصيدليات الواردة في هذا الجدول مفتوحة من الساعة 08:30 إلى الساعة 19:30.',
          x: titleAreaX,
          y: titleY,
          maxWidth: titleAreaW,
          style: const TextStyle(
            color: _subTextColor,
            fontSize: 16.5,
            fontWeight: FontWeight.w600,
          ),
          align: TextAlign.center,
          textDirection: TextDirection.rtl,
        );

        y = [leftBottom, rightBottom, titleY].reduce((a, b) => a > b ? a : b) +
            22;
      }

      // Page 1
      startPage();
      drawMainHeader();
      _drawTableHeader(canvas!, y);
      y += 46;

      for (int i = 0; i < entities.length; i++) {
        final item = entities[i];
        final rowH = _measurePharmacyRowHeight(item);
        if (y + rowH > _bottomLimit) {
          await finishPage();
          startPage();
          _drawTableHeader(canvas!, y);
          y += 46;
        }
        _drawPharmacyRow(canvas!, y, rowH, item, shaded: i.isOdd);
        y += rowH;
      }

      y += 28;

      // QR code bas de page (app download)
      const double qrSectionHeight = 165;
      if (y + qrSectionHeight > _bottomLimit) {
        await finishPage();
        startPage();
      }
      y += _drawText(
        canvas!,
        'Scannez le QR code pour télécharger l\'application et visualiser les pharmacies.',
        x: _marginX,
        y: y,
        maxWidth: _contentWidth,
        style: const TextStyle(
          color: _navy,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        align: TextAlign.center,
      );
      y += 10;
      _paintQr(
        canvas!,
        'https://www.apothicare.tn/user/telecharger-app',
        (_pageWidthPx - 115) / 2,
        y,
        115,
      );
      y += 135;

      // Bloc horaires de travail
      final schedules = _resolveWorkSchedules(zoneId, meta.horaireDetails);
      final double scheduleH = _measureScheduleHeight(schedules);
      if (y + scheduleH > _bottomLimit) {
        await finishPage();
        startPage();
      }
      _drawScheduleFooter(canvas!, y, schedules);
      y += scheduleH;

      await finishPage();

      // Jours fériés (si présents)
      if (joursFeries.isNotEmpty) {
        final Map<String, List<Map<String, dynamic>>> groupedFeries = {};
        for (final jf in joursFeries) {
          final jfObj = jf['jours_feries'] is Map
              ? Map<String, dynamic>.from(jf['jours_feries'] as Map)
              : const <String, dynamic>{};
          final nom = (jfObj['nom'] ?? '').toString().trim();
          final date = (jfObj['date'] ?? jf['jour_ferie'] ?? '').toString().trim();
          final key = '${nom}_$date';
          groupedFeries.putIfAbsent(key, () => []).add(jf);
        }

        startPage();
        for (final entry in groupedFeries.entries) {
          final parts = entry.key.split('_');
          final ferieNom = parts.first.trim();
          final ferieDate = parts.length > 1 ? parts.sublist(1).join('_').trim() : '';

          if (y + 130 > _bottomLimit) {
            await finishPage();
            startPage();
          }

          y += _drawText(
            canvas!,
            'Pharmacies de garde - Jour férié du $ferieNom',
            x: _marginX,
            y: y,
            maxWidth: _contentWidth,
            style: const TextStyle(
              color: _navy,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
            align: TextAlign.center,
          );
          if (ferieDate.isNotEmpty) {
            y += 4;
            y += _drawText(
              canvas!,
              ferieDate,
              x: _marginX,
              y: y,
              maxWidth: _contentWidth,
              style: const TextStyle(
                color: _headerGreenText,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
              align: TextAlign.center,
            );
          }
          y += 14;
          _drawTableHeader(canvas!, y);
          y += 46;

          final items = entry.value;
          for (int i = 0; i < items.length; i++) {
            final ph = items[i]['top_pharmacien'] is Map
                ? Map<String, dynamic>.from(items[i]['top_pharmacien'] as Map)
                : items[i];
            final rowH = _measurePharmacyRowHeight(ph);
            if (y + rowH > _bottomLimit) {
              await finishPage();
              startPage();
              _drawTableHeader(canvas!, y);
              y += 46;
            }
            _drawPharmacyRow(canvas!, y, rowH, ph, shaded: i.isOdd);
            y += rowH;
          }
          y += 26;
        }

        if (y + 165 > _bottomLimit) {
          await finishPage();
          startPage();
        }
        y += _drawText(
          canvas!,
          'Scannez le QR code pour télécharger l\'application et visualiser les pharmacies.',
          x: _marginX,
          y: y,
          maxWidth: _contentWidth,
          style: const TextStyle(
            color: _navy,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          align: TextAlign.center,
        );
        y += 10;
        _paintQr(
          canvas!,
          'https://www.apothicare.tn/user/telecharger-app',
          (_pageWidthPx - 115) / 2,
          y,
          115,
        );
        await finishPage();
      }

      return await _encodeImagesAsPdf(renderedPages);
    } finally {
      appLogo?.dispose();
      cropLogo?.dispose();
      for (final img in renderedPages) {
        img.dispose();
      }
    }
  }

  static void _paintQr(
    Canvas canvas,
    String data,
    double x,
    double y,
    double size,
  ) {
    final painter = QrPainter(
      data: data,
      version: QrVersions.auto,
      errorCorrectionLevel: QrErrorCorrectLevel.H,
      eyeStyle: const QrEyeStyle(
        eyeShape: QrEyeShape.square,
        color: Colors.black,
      ),
      dataModuleStyle: const QrDataModuleStyle(
        dataModuleShape: QrDataModuleShape.square,
        color: Colors.black,
      ),
    );
    canvas.save();
    canvas.translate(x, y);
    painter.paint(canvas, Size(size, size));
    canvas.restore();
  }

  static TextPainter _layoutText(
    String text, {
    required double maxWidth,
    required TextStyle style,
    TextAlign align = TextAlign.left,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: align,
      textDirection: textDirection,
    );
    tp.layout(minWidth: maxWidth, maxWidth: maxWidth);
    return tp;
  }

  static double _drawText(
    Canvas canvas,
    String text, {
    required double x,
    required double y,
    required double maxWidth,
    required TextStyle style,
    TextAlign align = TextAlign.left,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final tp = _layoutText(
      text,
      maxWidth: maxWidth,
      style: style,
      align: align,
      textDirection: textDirection,
    );
    tp.paint(canvas, Offset(x, y));
    return tp.height;
  }

  static void _drawTableHeader(Canvas canvas, double topY) {
    const double h = 46;
    final col1W = _contentWidth * 0.40;
    final col2W = _contentWidth * 0.20;
    final col3W = _contentWidth * 0.40;

    canvas.drawRect(
      Rect.fromLTWH(_marginX, topY, _contentWidth, h),
      Paint()..color = _headerGreenBg,
    );
    final borderPaint = Paint()
      ..color = _borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRect(
      Rect.fromLTWH(_marginX, topY, _contentWidth, h),
      borderPaint,
    );
    canvas.drawLine(
      Offset(_marginX + col1W, topY),
      Offset(_marginX + col1W, topY + h),
      borderPaint,
    );
    canvas.drawLine(
      Offset(_marginX + col1W + col2W, topY),
      Offset(_marginX + col1W + col2W, topY + h),
      borderPaint,
    );

    const headerStyle = TextStyle(
      color: _headerGreenText,
      fontSize: 17,
      fontWeight: FontWeight.w800,
    );

    _drawText(
      canvas,
      'Pharmacie / Adresse',
      x: _marginX + 14,
      y: topY + 12,
      maxWidth: col1W - 28,
      style: headerStyle,
      align: TextAlign.left,
    );
    _drawText(
      canvas,
      'Téléphone / الهاتف',
      x: _marginX + col1W + 8,
      y: topY + 12,
      maxWidth: col2W - 16,
      style: headerStyle,
      align: TextAlign.center,
    );
    _drawText(
      canvas,
      'الصيدلية / العنوان',
      x: _marginX + col1W + col2W + 14,
      y: topY + 10,
      maxWidth: col3W - 28,
      style: headerStyle.copyWith(fontSize: 18),
      align: TextAlign.right,
      textDirection: TextDirection.rtl,
    );
  }

  static String _formatPhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\s+'), '');
    if (RegExp(r'^\d{8}$').hasMatch(digits)) {
      return '${digits.substring(0, 2)} ${digits.substring(2, 5)} ${digits.substring(5, 8)}';
    }
    return raw.trim();
  }

  static double _measurePharmacyRowHeight(Map<String, dynamic> e) {
    final col1W = (_contentWidth * 0.40) - 28;
    final col3W = (_contentWidth * 0.40) - 28;

    final nom = (e['nom'] ?? '').toString().toUpperCase().trim();
    final adr = (e['adresse'] ?? '').toString().trim();
    final nomAr = (e['nom_ar'] ?? '').toString().trim();
    final adrAr = (e['adresse_ar'] ?? '').toString().trim();

    double hLeft = 0;
    if (nom.isNotEmpty) {
      hLeft += _layoutText(
        nom,
        maxWidth: col1W,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ).height;
    }
    if (adr.isNotEmpty) {
      hLeft += 4 +
          _layoutText(
            adr,
            maxWidth: col1W,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
          ).height;
    }

    double hRight = 0;
    if (nomAr.isNotEmpty) {
      hRight += _layoutText(
        nomAr,
        maxWidth: col3W,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        align: TextAlign.right,
        textDirection: TextDirection.rtl,
      ).height;
    }
    if (adrAr.isNotEmpty) {
      hRight += 4 +
          _layoutText(
            adrAr,
            maxWidth: col3W,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            align: TextAlign.right,
            textDirection: TextDirection.rtl,
          ).height;
    }

    final maxCol = hLeft > hRight ? hLeft : hRight;
    return (maxCol + 26).clamp(62.0, 280.0);
  }

  static void _drawPharmacyRow(
    Canvas canvas,
    double topY,
    double rowH,
    Map<String, dynamic> e, {
    bool shaded = false,
  }) {
    final col1W = _contentWidth * 0.40;
    final col2W = _contentWidth * 0.20;
    final col3W = _contentWidth * 0.40;

    if (shaded) {
      canvas.drawRect(
        Rect.fromLTWH(_marginX, topY, _contentWidth, rowH),
        Paint()..color = const Color(0xFFFAFAFA),
      );
    }

    final borderPaint = Paint()
      ..color = _borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRect(
      Rect.fromLTWH(_marginX, topY, _contentWidth, rowH),
      borderPaint,
    );
    canvas.drawLine(
      Offset(_marginX + col1W, topY),
      Offset(_marginX + col1W, topY + rowH),
      borderPaint,
    );
    canvas.drawLine(
      Offset(_marginX + col1W + col2W, topY),
      Offset(_marginX + col1W + col2W, topY + rowH),
      borderPaint,
    );

    final nom = (e['nom'] ?? '').toString().toUpperCase().trim();
    final adr = (e['adresse'] ?? '').toString().trim();
    final tel = _formatPhone((e['tel'] ?? '').toString());
    final nomAr = (e['nom_ar'] ?? '').toString().trim();
    final adrAr = (e['adresse_ar'] ?? '').toString().trim();

    double leftY = topY + 12;
    if (nom.isNotEmpty) {
      leftY += _drawText(
        canvas,
        nom,
        x: _marginX + 14,
        y: leftY,
        maxWidth: col1W - 28,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 18,
          fontWeight: FontWeight.w800,
        ),
      );
    }
    if (adr.isNotEmpty) {
      leftY += 4;
      _drawText(
        canvas,
        adr,
        x: _marginX + 14,
        y: leftY,
        maxWidth: col1W - 28,
        style: const TextStyle(
          color: _subTextColor,
          fontSize: 15.5,
          fontWeight: FontWeight.w500,
        ),
      );
    }

    if (tel.isNotEmpty) {
      final tpTel = _layoutText(
        tel,
        maxWidth: col2W - 16,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        align: TextAlign.center,
      );
      tpTel.paint(
        canvas,
        Offset(_marginX + col1W + 8, topY + (rowH - tpTel.height) / 2),
      );
    }

    double rightY = topY + 10;
    if (nomAr.isNotEmpty) {
      rightY += _drawText(
        canvas,
        nomAr,
        x: _marginX + col1W + col2W + 14,
        y: rightY,
        maxWidth: col3W - 28,
        style: const TextStyle(
          color: Colors.black,
          fontSize: 19,
          fontWeight: FontWeight.w800,
        ),
        align: TextAlign.right,
        textDirection: TextDirection.rtl,
      );
    }
    if (adrAr.isNotEmpty) {
      rightY += 4;
      _drawText(
        canvas,
        adrAr,
        x: _marginX + col1W + col2W + 14,
        y: rightY,
        maxWidth: col3W - 28,
        style: const TextStyle(
          color: _subTextColor,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
        align: TextAlign.right,
        textDirection: TextDirection.rtl,
      );
    }
  }

  static String _formatHourFr(String t) {
    final parts = t.split(':');
    if (parts.length < 2) return t;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = parts[1];
    return '${h}h${m != '00' ? m : ''}';
  }

  static String _periodAr(String t) {
    final parts = t.split(':');
    final h = int.tryParse(parts.first) ?? 0;
    if (h < 12) return 'صباحًا';
    if (h < 15) return 'ظهرًا';
    return 'مساءً';
  }

  static ({List<String> frLines, List<String> arLines}) _resolveWorkSchedules(
    int zoneId,
    Map<String, dynamic>? details,
  ) {
    if (details != null) {
      final lv = details['lundi_vendredi'] is Map
          ? details['lundi_vendredi'] as Map
          : const {};
      final wk = details['weekend'] is Map
          ? details['weekend'] as Map
          : const {};

      final d1 = lv['debut1']?.toString() ?? '';
      final f1 = lv['fin1']?.toString() ?? '';
      final d2 = lv['debut2']?.toString() ?? '';
      final f2 = lv['fin2']?.toString() ?? '';
      final wkD = wk['debut']?.toString() ?? '';
      final wkF = wk['fin']?.toString() ?? '';

      final fr = <String>[];
      final ar = <String>[];

      if (d1.isNotEmpty && f1.isNotEmpty) {
        fr.add(
          'Lundi - Vendredi : de ${_formatHourFr(d1)} à ${_formatHourFr(f1)}'
          '${(d2.isNotEmpty && f2.isNotEmpty) ? ' et de ${_formatHourFr(d2)} à ${_formatHourFr(f2)}' : ''}',
        );
        ar.add(
          'من الإثنين إلى الجمعة: من الساعة $d1 ${_periodAr(d1)} إلى $f1 ${_periodAr(f1)}'
          '${(d2.isNotEmpty && f2.isNotEmpty) ? '، ومن الساعة $d2 ${_periodAr(d2)} إلى $f2 ${_periodAr(f2)}' : ''}',
        );
      }
      if (wkD.isNotEmpty && wkF.isNotEmpty) {
        fr.add('Samedi : ${_formatHourFr(wkD)} à ${_formatHourFr(wkF)}');
        ar.add(
          'السبت : من الساعة $wkD ${_periodAr(wkD)} إلى $wkF ${_periodAr(wkF)}',
        );
      }
      if (f1.isNotEmpty && d2.isNotEmpty) {
        fr.add(
          'Les pharmacies de service restent ouvertes de ${_formatHourFr(f1)} à ${_formatHourFr(d2)}',
        );
        ar.add(
          'تبقى الصيدليات المناوبة مفتوحة من الساعة $f1 ${_periodAr(f1)} إلى $d2 ${_periodAr(d2)}',
        );
      } else if (f1.isNotEmpty) {
        fr.add(
          'Les pharmacies de service restent ouvertes de ${_formatHourFr(f1)} à 20h',
        );
        ar.add(
          'تبقى الصيدليات المناوبة مفتوحة من الساعة $f1 ${_periodAr(f1)} إلى 8:00 مساءً',
        );
      }
      if (wkD.isNotEmpty && wkF.isNotEmpty) {
        fr.add('Samedi & Dimanche : 8h30 à 19h30');
        ar.add('السبت والأحد: من الساعة 8:30 صباحًا إلى 7:30 مساءً');
      }

      if (fr.isNotEmpty && ar.isNotEmpty) {
        return (frLines: fr, arLines: ar);
      }
    }

    final now = DateTime.now();
    final isSummer = now.month == 7 || now.month == 8;
    final isTunis = const {7, 8, 9, 10, 25}.contains(zoneId);

    if (isTunis && isSummer) {
      return (
        frLines: const [
          'Lundi - Vendredi : de 8h à 14h30 et de 17h à 20h',
          'Samedi : 8h - 13h30',
          'Les pharmacies de service restent ouvertes de 14h30 à 17h',
          'Samedi & Dimanche : 8h30 à 19h30',
        ],
        arLines: const [
          'من الإثنين إلى الجمعة: من الساعة 8:00 صباحًا إلى 2:30 ظهرًا، ومن الساعة 5:00 مساءً إلى 8:00 مساءً',
          'السبت: من الساعة 8:00 صباحًا إلى 1:30 ظهرًا',
          'تبقى الصيدليات المناوبة مفتوحة من الساعة 2:30 ظهرًا إلى 5:00 مساءً',
          'السبت والأحد: من الساعة 8:30 صباحًا إلى 7:30 مساءً',
        ],
      );
    }

    return (
      frLines: const [
        'Lundi - Vendredi : de 8h30 à 13h et de 15h à 19h30',
        'Samedi : 8h30 - 13h',
        'Les pharmacies de service restent ouvertes de 13h à 15h',
        'Samedi & Dimanche : 8h30 à 19h30',
      ],
      arLines: const [
        'من الإثنين إلى الجمعة: من الساعة 8:30 صباحًا إلى 1:00 ظهرًا، ومن الساعة 3:00 مساءً إلى 7:30 مساءً',
        'السبت: من الساعة 8:30 صباحًا إلى 1:00 ظهرًا',
        'تبقى الصيدليات المناوبة مفتوحة من الساعة 1:00 ظهرًا إلى 3:00 مساءً',
        'السبت والأحد: من الساعة 8:30 صباحًا إلى 7:30 مساءً',
      ],
    );
  }

  static double _measureScheduleHeight(
    ({List<String> frLines, List<String> arLines}) s,
  ) {
    final colW = (_contentWidth / 2) - 18;
    double hFr = 34;
    for (final line in s.frLines) {
      hFr += _layoutText(
            line,
            maxWidth: colW,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ).height +
          5;
    }
    double hAr = 34;
    for (final line in s.arLines) {
      hAr += _layoutText(
            line,
            maxWidth: colW,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
            align: TextAlign.right,
            textDirection: TextDirection.rtl,
          ).height +
          5;
    }
    return (hFr > hAr ? hFr : hAr) + 28;
  }

  static void _drawScheduleFooter(
    Canvas canvas,
    double topY,
    ({List<String> frLines, List<String> arLines}) s,
  ) {
    canvas.drawLine(
      Offset(_marginX, topY),
      Offset(_marginX + _contentWidth, topY),
      Paint()
        ..color = _borderColor
        ..strokeWidth = 1.2,
    );

    final colW = (_contentWidth / 2) - 18;
    double yFr = topY + 14;
    yFr += _drawText(
      canvas,
      'HORAIRES DE TRAVAIL',
      x: _marginX,
      y: yFr,
      maxWidth: colW,
      style: const TextStyle(
        color: _navy,
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
    );
    yFr += 6;
    for (final line in s.frLines) {
      yFr += _drawText(
        canvas,
        line,
        x: _marginX,
        y: yFr,
        maxWidth: colW,
        style: const TextStyle(
          color: Colors.black87,
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
      );
      yFr += 4;
    }

    double yAr = topY + 14;
    final arX = _marginX + (_contentWidth / 2) + 18;
    yAr += _drawText(
      canvas,
      'أوقات العمل',
      x: arX,
      y: yAr,
      maxWidth: colW,
      style: const TextStyle(
        color: _navy,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
      align: TextAlign.right,
      textDirection: TextDirection.rtl,
    );
    yAr += 6;
    for (final line in s.arLines) {
      yAr += _drawText(
        canvas,
        line,
        x: arX,
        y: yAr,
        maxWidth: colW,
        style: const TextStyle(
          color: Colors.black87,
          fontSize: 15.5,
          fontWeight: FontWeight.w500,
        ),
        align: TextAlign.right,
        textDirection: TextDirection.rtl,
      );
      yAr += 4;
    }
  }

  /// Assemble les pages `ui.Image` en un document PDF 1.4 A4 compressé (FlateDecode).
  static Future<Uint8List> _encodeImagesAsPdf(List<ui.Image> images) async {
    final pdf = BytesBuilder();
    final offsets = <int, int>{};

    void writeAscii(String s) {
      pdf.add(ascii.encode(s));
    }

    writeAscii('%PDF-1.4\n');
    pdf.add(const [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    offsets[1] = pdf.length;
    writeAscii('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    final pageObjIds = <int>[];
    int nextObjId = 3;

    for (final image in images) {
      final w = image.width;
      final h = image.height;
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) continue;

      final rgba = byteData.buffer.asUint8List();
      final rgb = Uint8List(w * h * 3);
      for (int s = 0, d = 0; s < rgba.length; s += 4, d += 3) {
        rgb[d] = rgba[s];
        rgb[d + 1] = rgba[s + 1];
        rgb[d + 2] = rgba[s + 2];
      }
      final compressedRgb = zlib.encode(rgb);

      final imageObjId = nextObjId++;
      final contentObjId = nextObjId++;
      final pageObjId = nextObjId++;
      pageObjIds.add(pageObjId);

      offsets[imageObjId] = pdf.length;
      writeAscii(
        '$imageObjId 0 obj\n'
        '<< /Type /XObject /Subtype /Image /Width $w /Height $h '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
        '/Filter /FlateDecode /Length ${compressedRgb.length} >>\nstream\n',
      );
      pdf.add(compressedRgb);
      writeAscii('\nendstream\nendobj\n');

      final contentStream = ascii.encode('q\n595 0 0 842 0 0 cm\n/Im1 Do\nQ\n');
      offsets[contentObjId] = pdf.length;
      writeAscii(
        '$contentObjId 0 obj\n<< /Length ${contentStream.length} >>\nstream\n',
      );
      pdf.add(contentStream);
      writeAscii('\nendstream\nendobj\n');

      offsets[pageObjId] = pdf.length;
      writeAscii(
        '$pageObjId 0 obj\n'
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /XObject << /Im1 $imageObjId 0 R >> >> '
        '/Contents $contentObjId 0 R >>\n'
        'endobj\n',
      );
    }

    offsets[2] = pdf.length;
    final kids = pageObjIds.map((id) => '$id 0 R').join(' ');
    writeAscii(
      '2 0 obj\n<< /Type /Pages /Kids [$kids] /Count ${pageObjIds.length} >>\nendobj\n',
    );

    final totalObjs = nextObjId;
    final xrefOffset = pdf.length;
    writeAscii('xref\n0 $totalObjs\n');
    writeAscii('0000000000 65535 f \n');
    for (int id = 1; id < totalObjs; id++) {
      final off = (offsets[id] ?? 0).toString().padLeft(10, '0');
      writeAscii('$off 00000 n \n');
    }
    writeAscii(
      'trailer\n<< /Size $totalObjs /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
    );

    return pdf.toBytes();
  }
}
