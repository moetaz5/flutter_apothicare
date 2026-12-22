import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/user_model.dart';
import '../network/api_client.dart';
import '../providers/garde_provider.dart';

class CalendarSyncResult {
  final bool success;
  final int syncedCount;
  final String? accountName;
  final bool isGoogle;
  final String? reason;

  const CalendarSyncResult({
    required this.success,
    required this.syncedCount,
    this.accountName,
    this.isGoogle = false,
    this.reason,
  });
}

class CalendarSyncService {
  static const MethodChannel _channel = MethodChannel('apothicare/calendar_sync');
  static Future<CalendarSyncResult>? _inFlightSync;

  /// Synchronise automatiquement la liste des gardes et jours fériés du pharmacien
  /// avec le calendrier Google Calendar / agenda natif du téléphone.
  /// Supprime d'abord tous les anciens événements Apothicare puis réinsère la liste à jour.
  static Future<CalendarSyncResult> syncGardesList({
    required List<dynamic> gardesData,
    required Map<String, String> ferieNames,
    required String year,
    UserModel? user,
  }) async {
    if (gardesData.isEmpty) {
      return const CalendarSyncResult(success: true, syncedCount: 0);
    }

    if (_inFlightSync != null) {
      try {
        await _inFlightSync;
      } catch (_) {}
    }

    final future = _syncGardesListInternal(
      gardesData: gardesData,
      ferieNames: ferieNames,
      year: year,
      user: user,
    );
    _inFlightSync = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    }
  }

  static Future<CalendarSyncResult> _syncGardesListInternal({
    required List<dynamic> gardesData,
    required Map<String, String> ferieNames,
    required String year,
    UserModel? user,
  }) async {
    final events = <Map<String, dynamic>>[];
    final seenUids = <String>{};
    final nomPharmacie = user?.displayName ?? user?.nom ?? 'Ma Pharmacie';
    final adressePharmacie = user?.adresse ?? '';

    for (final garde in gardesData) {
      if (garde is! Map) continue;
      try {
        final startRaw = garde['date_debut']?.toString();
        final endRaw = garde['date_fin']?.toString();
        if (startRaw == null || endRaw == null) continue;

        final start = DateTime.parse(startRaw);
        final end = DateTime.parse(endRaw);
        final isFerie = garde['isFerie'] == true ||
            garde['is_ferie'] == 1 ||
            garde['is_ferie'] == true ||
            garde['type'] == 'ferie';

        final startDayStr = DateFormat('yyyy-MM-dd').format(start);
        final endDayStr = DateFormat('yyyy-MM-dd').format(end);

        String ferieLabel = 'Jour Férié';
        for (final key in ['nom_jour', 'nom_ferie', 'jour_nom', 'designation', 'libelle', 'titre', 'nom']) {
          final v = garde[key]?.toString().trim();
          if (v != null && v.isNotEmpty && v.toLowerCase() != 'null') {
            ferieLabel = v;
            break;
          }
        }
        if (ferieLabel == 'Jour Férié' && ferieNames.containsKey(startDayStr)) {
          ferieLabel = ferieNames[startDayStr]!;
        }

        final title = isFerie
            ? 'Garde Jour Férié ($ferieLabel) - Apothicare'
            : 'Semaine de Garde - Apothicare';

        final description = isFerie
            ? 'Garde de jour férié ($ferieLabel) pour $nomPharmacie le $startDayStr.'
            : 'Période de garde pour $nomPharmacie du $startDayStr au $endDayStr.';

        // Pour un événement "Toute la journée" (ALL_DAY = 1) dans Android CalendarContract
        // et Google Calendar, les timestamps doivent être en UTC à 00:00:00, et DTEND est exclusif (+1 jour).
        final startUtcMs = DateTime.utc(start.year, start.month, start.day).millisecondsSinceEpoch;
        final endExclusiveUtc = DateTime.utc(end.year, end.month, end.day).add(const Duration(days: 1));
        final endUtcMs = endExclusiveUtc.millisecondsSinceEpoch;

        final uid = '${user?.id ?? "ph"}_${year}_${isFerie ? "F" : "G"}_${startDayStr}_$endDayStr';
        if (!seenUids.add(uid)) continue;

        events.add({
          'uid': uid,
          'title': title,
          'description': description,
          'location': adressePharmacie,
          'startMs': startUtcMs,
          'endMs': endUtcMs,
          'isFerie': isFerie,
        });
      } catch (_) {}
    }

    if (events.isEmpty) {
      return const CalendarSyncResult(success: true, syncedCount: 0);
    }

    try {
      final rawRes = await _channel.invokeMethod<dynamic>('syncGardes', {
        'events': events,
      });
      if (rawRes is Map) {
        return CalendarSyncResult(
          success: rawRes['success'] == true,
          syncedCount: (rawRes['synced'] as num?)?.toInt() ?? 0,
          accountName: rawRes['accountName']?.toString(),
          isGoogle: rawRes['isGoogle'] == true,
          reason: rawRes['reason']?.toString(),
        );
      }
    } catch (e) {
      debugPrint('[CalendarSyncService] Error syncing calendar: $e');
    }

    return const CalendarSyncResult(success: false, syncedCount: 0);
  }

  /// Synchronisation automatique en arrière-plan dès l'ouverture de l'espace pharmacien
  static Future<CalendarSyncResult> autoSyncForPharmacien({
    required UserModel? user,
    required GardeProvider gardeProvider,
  }) async {
    if (user == null) {
      return const CalendarSyncResult(success: false, syncedCount: 0);
    }
    final rawCnopt = user.numCnopt?.trim();
    final numCnopt = (rawCnopt != null && rawCnopt.isNotEmpty)
        ? rawCnopt
        : (user.idGarde ?? user.id);
    if (numCnopt == null) {
      return const CalendarSyncResult(success: false, syncedCount: 0);
    }

    final currentYear = DateTime.now().year.toString();
    try {
      final gardes = await gardeProvider.fetchGardesByCnopt(
        annee: currentYear,
        numCnopt: numCnopt,
      );
      if (gardes.isEmpty) {
        return const CalendarSyncResult(success: true, syncedCount: 0);
      }

      final ferieNames = <String, String>{};
      try {
        final response = await ApiClient().post(
          'jour/allJour',
          data: {'annee': currentYear},
          useCache: true,
        );
        final raw = response.data;
        final list = raw is List
            ? raw
            : (raw is Map && raw['result'] is List ? raw['result'] as List : const []);
        for (final j in list) {
          if (j is! Map) continue;
          final date = (j['date'] ?? j['date_debut'] ?? '')
              .toString()
              .split('T')
              .first
              .split(' ')
              .first;
          final nom = (j['nom'] ?? j['nom_jour'] ?? j['designation'] ?? j['libelle'] ?? '')
              .toString()
              .trim();
          if (date.isNotEmpty && nom.isNotEmpty) {
            ferieNames[date] = nom;
          }
        }
      } catch (_) {}

      return await syncGardesList(
        gardesData: gardes,
        ferieNames: ferieNames,
        year: currentYear,
        user: user,
      );
    } catch (_) {
      return const CalendarSyncResult(success: false, syncedCount: 0);
    }
  }

  /// Ouvre directement l'application native Google Calendar / Agenda sur la date choisie
  static Future<void> openNativeCalendarAtDate(DateTime date) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openNativeCalendar', {
        'timeMs': date.millisecondsSinceEpoch,
      });
      if (ok == true) return;
    } catch (_) {}
  }

  /// Ouvre Google Calendar sur une garde spécifique si le pharmacien clique dessus
  static Future<void> openEventInGoogleCalendar({
    required String title,
    required DateTime start,
    required DateTime end,
    String? description,
    String? location,
  }) async {
    final fmt = DateFormat('yyyyMMdd');
    final startStr = fmt.format(start);
    final endExclusiveStr = fmt.format(end.add(const Duration(days: 1)));
    final uri = Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': title,
      'dates': '$startStr/$endExclusiveStr',
      if (description != null && description.isNotEmpty) 'details': description,
      if (location != null && location.isNotEmpty) 'location': location,
    });
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
