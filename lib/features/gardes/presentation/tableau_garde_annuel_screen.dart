import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart' hide Text, RichText, InputDecoration, Icon;
import 'package:flutter_apothicare/core/localization/tr_widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/garde_provider.dart';
import '../../../core/utils/app_toast.dart';

const Color _kNavy = Color(0xFF163820);
const Color _kGreen = Color(0xFF71A246);
const Color _kOrange = Color(0xFFD3783B);
const Color _kBlue = Color(0xFF3B82F6);
const Color _kBgColor = Color(0xFFF0F4F8);

/// Tableau de garde de toute l'année (identique React GroupePharmacies.jsx)
/// API : POST garde/getGroupesGarde { id: id_garde, annee }
class TableauGardeAnnuelScreen extends StatefulWidget {
  final String? annee;
  const TableauGardeAnnuelScreen({super.key, this.annee});

  @override
  State<TableauGardeAnnuelScreen> createState() => _TableauGardeAnnuelScreenState();
}

class _GroupeGarde {
  final DateTime debut;
  final DateTime fin;
  final List<String> pharmacies;
  _GroupeGarde(this.debut, this.fin, this.pharmacies);
}

class _FerieGarde {
  final DateTime date;
  final String nom;
  final int type; // 1 = national, 2 = religieux
  final List<String> pharmacies;
  _FerieGarde(this.date, this.nom, this.type, this.pharmacies);
}

class _TableauGardeAnnuelScreenState extends State<TableauGardeAnnuelScreen> {
  static const List<String> _monthNames = [
    'JANVIER', 'FÉVRIER', 'MARS', 'AVRIL', 'MAI', 'JUIN',
    'JUILLET', 'AOÛT', 'SEPTEMBRE', 'OCTOBRE', 'NOVEMBRE', 'DÉCEMBRE',
  ];

  bool _isLoading = true;
  bool _isGeneratingPdf = false;
  String? _error;
  late String _annee;
  String _zone = '';
  String _gouvernorat = '';
  List<_GroupeGarde> _groupes = [];
  List<_FerieGarde> _feries = [];

  @override
  void initState() {
    super.initState();
    _annee = widget.annee ?? DateTime.now().year.toString();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final user = context.read<AuthProvider>().currentUser;
    final gardeProvider = context.read<GardeProvider>();
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final idGarde = user?.idGarde;
    if (idGarde == null) {
      setState(() {
        _isLoading = false;
        _error = 'Zone de garde non trouvée pour votre compte.';
      });
      return;
    }

    try {
      final targetYear = int.tryParse(_annee);
      final rawCnopt = user?.numCnopt?.trim();
      final numCnopt = (rawCnopt != null && rawCnopt.isNotEmpty) ? rawCnopt : (user?.idGarde ?? user?.id);

      // Vérifier d'abord s'il existe des données dans le calendrier pour cette année
      if (numCnopt != null) {
        final calData = await gardeProvider.fetchGardesByCnopt(annee: _annee, numCnopt: numCnopt);
        final hasCalendarYearData = calData.any((garde) {
          if (garde is! Map) return false;
          final d1 = DateTime.tryParse(garde['date_debut']?.toString() ?? '');
          if (d1 == null) return false;
          if (targetYear == null) return true;
          return d1.year == targetYear;
        });

        if (!hasCalendarYearData) {
          if (!mounted) return;
          setState(() {
            _groupes = [];
            _feries = [];
            _isLoading = false;
          });
          return;
        }
      }

      final res = await ApiClient().post('garde/getGroupesGarde', data: {'id': idGarde, 'annee': _annee});
      final payload = res.data;
      if (payload is! Map) throw Exception('format');

      // En-tête (zone / gouvernorat)
      final entete = payload['enteteObj'];
      if (entete is Map) {
        final zg = entete['zone_gardes'];
        if (zg is Map) {
          _zone = zg['designation']?.toString() ?? '';
          final gv = zg['gouvernorats'];
          if (gv is Map) _gouvernorat = gv['nom']?.toString() ?? '';
        }
      }

      // Groupes par période (date_debut_date_fin) filtrés sur l'année demandée
      final Map<String, _GroupeGarde> grouped = {};
      for (final item in (payload['data'] as List? ?? const [])) {
        if (item is! Map) continue;
        final d1 = DateTime.tryParse(item['date_debut']?.toString() ?? '');
        final d2 = DateTime.tryParse(item['date_fin']?.toString() ?? '');
        if (d1 == null || d2 == null) continue;
        if (targetYear != null && d1.year != targetYear) continue;
        final key = '${item['date_debut']}_${item['date_fin']}';
        final g = grouped.putIfAbsent(key, () => _GroupeGarde(d1, d2, []));
        final nom = (item['top_pharmacien'] is Map) ? item['top_pharmacien']['nom']?.toString().trim() : null;
        if (nom != null && nom.isNotEmpty && !g.pharmacies.contains(nom)) g.pharmacies.add(nom);
      }
      final groupes = grouped.values.where((g) => g.pharmacies.isNotEmpty).toList()
        ..sort((a, b) => a.debut.compareTo(b.debut));

      // Jours fériés (nationaux / religieux) filtrés sur l'année demandée
      final Map<String, _FerieGarde> feries = {};
      for (final item in (payload['dataJours'] as List? ?? const [])) {
        if (item is! Map) continue;
        final date = DateTime.tryParse(item['jour_ferie']?.toString() ?? '');
        if (date == null) continue;
        if (targetYear != null && date.year != targetYear) continue;
        final jf = item['jours_feries'] is Map ? item['jours_feries'] as Map : const {};
        final type = int.tryParse(jf['type']?.toString() ?? '1') ?? 1;
        final key = '${item['jour_ferie']}_$type';
        final f = feries.putIfAbsent(key, () => _FerieGarde(date, jf['nom']?.toString() ?? 'Jour férié', type, []));
        final nom = (item['top_pharmacien'] is Map) ? item['top_pharmacien']['nom']?.toString().trim() : null;
        if (nom != null && nom.isNotEmpty && !f.pharmacies.contains(nom)) f.pharmacies.add(nom);
      }
      final feriesList = feries.values.toList()..sort((a, b) => a.date.compareTo(b.date));

      if (!mounted) return;
      setState(() {
        _groupes = groupes;
        _feries = feriesList;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Impossible de charger le tableau de garde.';
      });
    }
  }

  bool _isMine(String pharmacie) {
    final nom = context.read<AuthProvider>().currentUser?.nom?.trim().toLowerCase();
    return nom != null && nom.isNotEmpty && pharmacie.trim().toLowerCase() == nom;
  }

  @override
  Widget build(BuildContext context) {
    final byMonth = <int, List<_GroupeGarde>>{};
    for (final g in _groupes) {
      byMonth.putIfAbsent(g.debut.month, () => []).add(g);
    }

    return Scaffold(
      backgroundColor: _kBgColor,
      body: SafeArea(
        child: RefreshIndicator(
          color: _kGreen,
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(child: _buildHeader()),
              if (_isLoading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator(color: _kGreen)),
                )
              else if (_error != null)
                SliverFillRemaining(hasScrollBody: false, child: _buildEmpty(LucideIcons.circleAlert, _error!))
              else if (_groupes.isEmpty && _feries.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildEmpty(LucideIcons.calendarX, 'Aucune donnée'),
                )
              else ...[
                for (final m in List.generate(12, (i) => i + 1))
                  if (byMonth[m] != null) SliverToBoxAdapter(child: _buildMonth(m, byMonth[m]!)),
                if (_feries.isNotEmpty) ...[
                  SliverToBoxAdapter(child: _buildFeriesSection(1, 'Fériés nationaux', _kBlue)),
                  SliverToBoxAdapter(child: _buildFeriesSection(2, 'Fêtes religieuses', _kOrange)),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 30)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(30),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: const Color(0xFF70BA8E), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.undo2, size: 16, color: Color(0xFF22C55E)),
                      SizedBox(width: 6),
                      Text(
                        'Retour',
                        style: TextStyle(
                          color: Color(0xFF22C55E),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!_isLoading && (_groupes.isNotEmpty || _feries.isNotEmpty))
                InkWell(
                  onTap: _isGeneratingPdf ? null : _handleDownloadTableauPdf,
                  borderRadius: BorderRadius.circular(30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444),
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.32),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isGeneratingPdf)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        else
                          const Icon(LucideIcons.download, size: 15, color: Colors.white),
                        const SizedBox(width: 6),
                        const Text(
                          'Télécharger PDF',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Tableau de service $_annee',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _kNavy, letterSpacing: -0.2),
          ).animate().fadeIn(duration: 350.ms).slideY(begin: 0.1, end: 0),
          if (_zone.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: _kGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.mapPin, size: 13, color: _kGreen),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      (_gouvernorat.isNotEmpty && _gouvernorat.trim().toLowerCase() != _zone.trim().toLowerCase())
                          ? 'Zone : $_zone · $_gouvernorat'
                          : 'Zone de garde : $_zone',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _kGreen),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _handleDownloadTableauPdf() async {
    if (_isGeneratingPdf) return;
    setState(() => _isGeneratingPdf = true);

    try {
      final pdfBytes = _buildAnnualServiceTablePdfBytes();
      final dir = await getTemporaryDirectory();
      final cleanZone = _zone.isNotEmpty
          ? _zone.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
          : 'garde';
      final file = File('${dir.path}/Tableau_de_service_${_annee}_$cleanZone.pdf');
      await file.writeAsBytes(pdfBytes, flush: true);

      if (mounted) {
        context.read<GardeProvider>().logPdfDownloadHistory();
      }

      final openRes = await OpenFilex.open(file.path, type: 'application/pdf');
      if (openRes.type != ResultType.done) {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/pdf')],
            text: 'Tableau de service $_annee - $_zone',
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.showError('Erreur lors de la génération du PDF', context);
      }
    } finally {
      if (mounted) {
        setState(() => _isGeneratingPdf = false);
      }
    }
  }

  List<int> _encodePdfWinAnsi(String input) {
    final normalized = input
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('·', '-')
        .replaceAll('…', '...');
    final out = <int>[];
    for (final rune in normalized.runes) {
      if (rune == 0x28 || rune == 0x29 || rune == 0x5C) {
        out.add(0x5C); // '\'
        out.add(rune);
      } else if (rune >= 0x20 && rune <= 0xFF) {
        out.add(rune);
      } else {
        out.add(0x20);
      }
    }
    return out;
  }

  List<String> _wrapText(String text, int maxChars) {
    final words = text.trim().split(RegExp(r'\s+'));
    if (words.isEmpty) return [''];
    final lines = <String>[];
    var current = '';
    for (final w in words) {
      if (current.isEmpty) {
        current = w;
      } else if (current.length + 1 + w.length <= maxChars) {
        current = '$current $w';
      } else {
        lines.add(current);
        current = w;
      }
    }
    if (current.isNotEmpty) lines.add(current);
    return lines;
  }

  List<int> _buildAnnualServiceTablePdfBytes() {
    final byMonth = <int, List<_GroupeGarde>>{};
    for (final g in _groupes) {
      byMonth.putIfAbsent(g.debut.month, () => []).add(g);
    }

    final pages = <BytesBuilder>[];
    late BytesBuilder currentStream;
    double y = 0;

    void writeCmd(String cmd) {
      currentStream.add(ascii.encode('$cmd\n'));
    }

    void drawRect({
      required double x,
      required double topY,
      required double w,
      required double h,
      required List<double> fillRgb,
      List<double>? strokeRgb,
      double lineWidth = 0.7,
    }) {
      final bottomY = topY - h;
      writeCmd('q');
      writeCmd('${fillRgb[0].toStringAsFixed(3)} ${fillRgb[1].toStringAsFixed(3)} ${fillRgb[2].toStringAsFixed(3)} rg');
      if (strokeRgb != null) {
        writeCmd('${strokeRgb[0].toStringAsFixed(3)} ${strokeRgb[1].toStringAsFixed(3)} ${strokeRgb[2].toStringAsFixed(3)} RG');
        writeCmd('${lineWidth.toStringAsFixed(2)} w');
        writeCmd('${x.toStringAsFixed(1)} ${bottomY.toStringAsFixed(1)} ${w.toStringAsFixed(1)} ${h.toStringAsFixed(1)} re B');
      } else {
        writeCmd('${x.toStringAsFixed(1)} ${bottomY.toStringAsFixed(1)} ${w.toStringAsFixed(1)} ${h.toStringAsFixed(1)} re f');
      }
      writeCmd('Q');
    }

    void drawStrokeRect({
      required double x,
      required double topY,
      required double w,
      required double h,
      required List<double> strokeRgb,
      double lineWidth = 0.6,
    }) {
      final bottomY = topY - h;
      writeCmd('q');
      writeCmd('${strokeRgb[0].toStringAsFixed(3)} ${strokeRgb[1].toStringAsFixed(3)} ${strokeRgb[2].toStringAsFixed(3)} RG');
      writeCmd('${lineWidth.toStringAsFixed(2)} w');
      writeCmd('${x.toStringAsFixed(1)} ${bottomY.toStringAsFixed(1)} ${w.toStringAsFixed(1)} ${h.toStringAsFixed(1)} re S');
      writeCmd('Q');
    }

    void drawText({
      required String text,
      required double x,
      required double baselineY,
      double size = 10,
      bool bold = false,
      List<double> rgb = const [0.09, 0.22, 0.13],
    }) {
      writeCmd('q');
      writeCmd('${rgb[0].toStringAsFixed(3)} ${rgb[1].toStringAsFixed(3)} ${rgb[2].toStringAsFixed(3)} rg');
      writeCmd('BT');
      writeCmd('/${bold ? "F2" : "F1"} ${size.toStringAsFixed(1)} Tf');
      writeCmd('${x.toStringAsFixed(1)} ${baselineY.toStringAsFixed(1)} Td');
      currentStream.addByte(0x28); // '('
      currentStream.add(_encodePdfWinAnsi(text));
      currentStream.add(ascii.encode(') Tj\n'));
      writeCmd('ET');
      writeCmd('Q');
    }

    void startNewPage({bool isFirstPage = false}) {
      currentStream = BytesBuilder();
      pages.add(currentStream);
      y = 805;

      if (isFirstPage) {
        drawRect(
          x: 35,
          topY: y,
          w: 525,
          h: 54,
          fillRgb: const [0.122, 0.306, 0.169],
        );
        drawText(
          text: 'TABLEAU DE SERVICE $_annee',
          x: 50,
          baselineY: y - 22,
          size: 16,
          bold: true,
          rgb: const [1, 1, 1],
        );
        final sub = _zone.isNotEmpty
            ? 'Zone : $_zone${_gouvernorat.isNotEmpty ? " - $_gouvernorat" : ""}'
            : 'Calendrier annuel des gardes';
        drawText(
          text: sub,
          x: 50,
          baselineY: y - 40,
          size: 10.5,
          bold: false,
          rgb: const [0.88, 0.96, 0.85],
        );
        y -= 68;
      } else {
        drawText(
          text: 'Tableau de service $_annee - $_zone',
          x: 35,
          baselineY: y - 10,
          size: 9,
          bold: true,
          rgb: const [0.45, 0.50, 0.55],
        );
        y -= 24;
      }
    }

    void ensureSpace(double neededHeight) {
      if (y - neededHeight < 45) {
        startNewPage(isFirstPage: false);
      }
    }

    startNewPage(isFirstPage: true);
    final fmt = DateFormat('dd MMM', 'fr_FR');

    // 1. Parcourir les 12 mois
    for (int m = 1; m <= 12; m++) {
      final list = byMonth[m];
      if (list == null || list.isEmpty) continue;

      ensureSpace(55);
      // Bandeau du mois
      drawRect(
        x: 35,
        topY: y,
        w: 525,
        h: 22,
        fillRgb: const [0.443, 0.635, 0.275],
      );
      drawText(
        text: _monthNames[m - 1],
        x: 45,
        baselineY: y - 15,
        size: 11,
        bold: true,
        rgb: const [1, 1, 1],
      );
      drawText(
        text: '${list.length} periode${list.length > 1 ? "s" : ""}',
        x: 490,
        baselineY: y - 15,
        size: 9.5,
        bold: true,
        rgb: const [1, 1, 1],
      );
      y -= 22;

      for (int i = 0; i < list.length; i++) {
        final grp = list[i];
        final pharmLines = <({String text, bool isMine})>[];
        for (final p in grp.pharmacies) {
          final mine = _isMine(p);
          final wrapped = _wrapText('- $p', 64);
          for (final wl in wrapped) {
            pharmLines.add((text: wl, isMine: mine));
          }
        }
        final rowHeight = (pharmLines.length * 13.5 + 10).clamp(28.0, 300.0);
        ensureSpace(rowHeight + 4);

        final bgRgb = (i % 2 == 0)
            ? const [1.0, 1.0, 1.0]
            : const [0.965, 0.976, 0.961];
        drawRect(
          x: 35,
          topY: y,
          w: 525,
          h: rowHeight,
          fillRgb: bgRgb,
          strokeRgb: const [0.85, 0.88, 0.85],
          lineWidth: 0.5,
        );
        // Séparateur colonne date | pharmacies
        drawStrokeRect(
          x: 35,
          topY: y,
          w: 115,
          h: rowHeight,
          strokeRgb: const [0.85, 0.88, 0.85],
          lineWidth: 0.5,
        );

        final dateText = '${fmt.format(grp.debut)} -> ${fmt.format(grp.fin)}';
        drawText(
          text: dateText,
          x: 42,
          baselineY: y - (rowHeight / 2) - 3,
          size: 9.2,
          bold: true,
          rgb: const [0.086, 0.220, 0.125],
        );

        double lineY = y - 14;
        for (final pl in pharmLines) {
          drawText(
            text: pl.text,
            x: 158,
            baselineY: lineY,
            size: 9.5,
            bold: pl.isMine,
            rgb: pl.isMine
                ? const [0.827, 0.471, 0.231]
                : const [0.18, 0.22, 0.26],
          );
          lineY -= 13.5;
        }

        y -= rowHeight;
      }
      y -= 10;
    }

    // 2. Jours fériés nationaux & Fêtes religieuses
    void renderFeriesPdfSection(int type, String sectionTitle, List<double> headerRgb) {
      final list = _feries.where((f) => f.type == type).toList();
      if (list.isEmpty) return;

      ensureSpace(60);
      drawRect(
        x: 35,
        topY: y,
        w: 525,
        h: 22,
        fillRgb: headerRgb,
      );
      drawText(
        text: '${sectionTitle.toUpperCase()} $_annee',
        x: 45,
        baselineY: y - 15,
        size: 11,
        bold: true,
        rgb: const [1, 1, 1],
      );
      y -= 22;

      final ferieFmt = DateFormat('dd/MM/yyyy', 'fr_FR');
      for (int i = 0; i < list.length; i++) {
        final f = list[i];
        final pharmLines = <({String text, bool isMine})>[];
        for (final p in f.pharmacies) {
          final mine = _isMine(p);
          for (final wl in _wrapText('- $p', 58)) {
            pharmLines.add((text: wl, isMine: mine));
          }
        }
        final labelLines = _wrapText('${f.nom} (${ferieFmt.format(f.date)})', 26);
        final maxLines = pharmLines.length > labelLines.length ? pharmLines.length : labelLines.length;
        final rowHeight = (maxLines * 13.5 + 10).clamp(28.0, 300.0);
        ensureSpace(rowHeight + 4);

        drawRect(
          x: 35,
          topY: y,
          w: 525,
          h: rowHeight,
          fillRgb: (i % 2 == 0) ? const [1, 1, 1] : const [0.97, 0.98, 0.99],
          strokeRgb: const [0.85, 0.88, 0.90],
          lineWidth: 0.5,
        );
        drawStrokeRect(
          x: 35,
          topY: y,
          w: 155,
          h: rowHeight,
          strokeRgb: const [0.85, 0.88, 0.90],
          lineWidth: 0.5,
        );

        double lY = y - 14;
        for (final ll in labelLines) {
          drawText(
            text: ll,
            x: 42,
            baselineY: lY,
            size: 9.2,
            bold: true,
            rgb: const [0.086, 0.220, 0.125],
          );
          lY -= 13.5;
        }

        double pY = y - 14;
        for (final pl in pharmLines) {
          drawText(
            text: pl.text,
            x: 198,
            baselineY: pY,
            size: 9.5,
            bold: pl.isMine,
            rgb: pl.isMine
                ? const [0.827, 0.471, 0.231]
                : const [0.18, 0.22, 0.26],
          );
          pY -= 13.5;
        }

        y -= rowHeight;
      }
      y -= 12;
    }

    renderFeriesPdfSection(1, 'Feries nationaux', const [0.231, 0.510, 0.965]);
    renderFeriesPdfSection(2, 'Fetes religieuses', const [0.827, 0.471, 0.231]);

    // Assemblage final du document PDF 1.4
    final pdf = BytesBuilder();
    final offsets = <int, int>{};

    void writeRaw(String s) {
      pdf.add(ascii.encode(s));
    }

    writeRaw('%PDF-1.4\n');
    pdf.add(const [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    // Objet 1 : Catalog
    offsets[1] = pdf.length;
    writeRaw('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    // Objet 3 : Police normale Helvetica (WinAnsiEncoding pour les accents français)
    offsets[3] = pdf.length;
    writeRaw('3 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>\nendobj\n');

    // Objet 4 : Police gras Helvetica-Bold
    offsets[4] = pdf.length;
    writeRaw('4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>\nendobj\n');

    final pageObjIds = <int>[];
    int nextObjId = 5;

    for (final pageStream in pages) {
      final pageBytes = pageStream.toBytes();
      final contentObjId = nextObjId++;
      final pageObjId = nextObjId++;
      pageObjIds.add(pageObjId);

      offsets[contentObjId] = pdf.length;
      writeRaw('$contentObjId 0 obj\n<< /Length ${pageBytes.length} >>\nstream\n');
      pdf.add(pageBytes);
      writeRaw('\nendstream\nendobj\n');

      offsets[pageObjId] = pdf.length;
      writeRaw(
        '$pageObjId 0 obj\n'
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> '
        '/Contents $contentObjId 0 R >>\n'
        'endobj\n',
      );
    }

    // Objet 2 : Pages
    offsets[2] = pdf.length;
    final kids = pageObjIds.map((id) => '$id 0 R').join(' ');
    writeRaw('2 0 obj\n<< /Type /Pages /Kids [$kids] /Count ${pageObjIds.length} >>\nendobj\n');

    final totalObjs = nextObjId;
    final xrefOffset = pdf.length;
    writeRaw('xref\n0 $totalObjs\n');
    writeRaw('0000000000 65535 f \n');
    for (int id = 1; id < totalObjs; id++) {
      final off = (offsets[id] ?? 0).toString().padLeft(10, '0');
      writeRaw('$off 00000 n \n');
    }
    writeRaw('trailer\n<< /Size $totalObjs /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');

    return pdf.toBytes();
  }

  Widget _buildEmpty(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 40, color: const Color(0xFF9CA3AF)),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: Color(0xFF6B7280), fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: const Color(0xFF244082).withValues(alpha: 0.06), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _buildMonth(int month, List<_GroupeGarde> list) {
    final fmt = DateFormat('d MMM', 'fr_FR');
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [Color(0xFF1F4E2B), _kGreen]),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.calendarDays, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                Text(_monthNames[month - 1],
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14, letterSpacing: 1)),
                const Spacer(),
                Text('${list.length} période${list.length > 1 ? 's' : ''}',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          for (int i = 0; i < list.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFF1F3F5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 78,
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F7EA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFD7EAC8)),
                    ),
                    child: Column(
                      children: [
                        Text(fmt.format(list[i].debut),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                        const Icon(LucideIcons.arrowDown, size: 11, color: _kGreen),
                        Text(fmt.format(list[i].fin),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _kNavy)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _buildPharmacies(list[i].pharmacies)),
                ],
              ),
            ),
          ],
        ],
      ),
    ).animate().fadeIn(duration: 300.ms);
  }

  Widget _buildPharmacies(List<String> pharmacies) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: pharmacies.map((p) {
        final mine = _isMine(p);
        return Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(LucideIcons.minus, size: 12, color: mine ? _kOrange : _kGreen),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  p,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: mine ? FontWeight.w800 : FontWeight.w600,
                    color: mine ? _kOrange : const Color(0xFF374151),
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildFeriesSection(int type, String title, Color color) {
    final list = _feries.where((f) => f.type == type).toList();
    if (list.isEmpty) return const SizedBox.shrink();
    final fmt = DateFormat('EEEE d MMM', 'fr_FR');
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            color: color,
            child: Row(
              children: [
                const Icon(LucideIcons.partyPopper, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${title.toUpperCase()} $_annee',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5, letterSpacing: 0.6)),
                ),
              ],
            ),
          ),
          for (int i = 0; i < list.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFF1F3F5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(list[i].nom, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _kNavy)),
                  const SizedBox(height: 2),
                  Text(fmt.format(list[i].date),
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
                  const SizedBox(height: 8),
                  _buildPharmacies(list[i].pharmacies),
                ],
              ),
            ),
          ],
        ],
      ),
    ).animate().fadeIn(duration: 300.ms);
  }
}
