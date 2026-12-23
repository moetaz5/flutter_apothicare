import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../../features/patient/presentation/treatment_alarm_screen.dart';
import '../storage/storage_service.dart';
import '../utils/app_toast.dart';

/// Service dédié aux alarmes personnalisées de prise de traitement Apothicare.
/// - Sonnerie dédiée (`apothicare_alarm.wav`) sur Android et iOS
/// - Traduction automatique selon la langue active dans l'application (FR / AR)
/// - Fonctionne 100 % hors-ligne et application fermée
class TreatmentAlarmService {
  static const String alarmChannelId = 'apothicare_traitement_alarm_v2';
  static const String alarmSoundAndroid = 'apothicare_alarm';
  static const String alarmSoundIos = 'apothicare_alarm.wav';
  static const String actionMarkTaken = 'apothicare_alarm_taken';
  static const String actionSnooze10 = 'apothicare_alarm_snooze_10';
  static const String iosCategoryFr = 'apothicare_alarm_fr';
  static const String iosCategoryAr = 'apothicare_alarm_ar';
  static const MethodChannel _nativeAlarmChannel =
      MethodChannel('apothicare/treatment_alarm');

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _tzInitialized = false;
  static bool _channelCreated = false;
  static bool _iosChannelBound = false;
  static bool _isAlarmScreenOpen = false;
  static List<dynamic> _lastKnownMedicaments = [];

  static void markAlarmScreenClosed() {
    _isAlarmScreenOpen = false;
  }

  static bool _didPromptAndroidFullScreen = false;

  /// Sur Android 14+ (API 34+), demande l'autorisation système « Notifications en plein écran »
  /// indispensable pour afficher l'alarme Apothicare en plein écran lorsque l'app est fermée
  /// ou le téléphone verrouillé.
  static Future<void> ensureAndroidFullScreenPermission(BuildContext context) async {
    if (kIsWeb || !Platform.isAndroid || _didPromptAndroidFullScreen) return;
    try {
      final canFull = await _nativeAlarmChannel.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
      if (canFull) return;
      _didPromptAndroidFullScreen = true;
      if (!context.mounted) return;
      final isAr = StorageService.getLanguageCode() == 'ar';
      final shouldOpen = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            isAr ? 'تفعيل المنبه بملء الشاشة' : 'Alarme en plein écran',
          ),
          content: Text(
            isAr
                ? 'لعرض منبه الدواء بملء الشاشة حتى عند إغلاق التطبيق أو قفل الهاتف، يرجى تفعيل خيار « الإشعارات بملء الشاشة » لتطبيق أبوتيكير.'
                : 'Pour afficher l\'alarme de traitement en plein écran même lorsque l\'application est fermée ou le téléphone verrouillé, activez « Notifications en plein écran » pour Apothicare.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(isAr ? 'لاحقاً' : 'Plus tard'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF71A246),
                foregroundColor: Colors.white,
              ),
              child: Text(isAr ? 'تفعيل' : 'Autoriser'),
            ),
          ],
        ),
      );
      if (shouldOpen == true) {
        await _nativeAlarmChannel.invokeMethod('requestFullScreenIntent');
      }
    } catch (_) {}
  }

  static Future<void> playAlarmSound8s() async {
    if (kIsWeb || !Platform.isIOS) return;
    try {
      await _nativeAlarmChannel.invokeMethod('playAlarmSound');
    } catch (_) {}
  }

  static Future<void> stopAlarmSound() async {
    if (kIsWeb || !Platform.isIOS) return;
    try {
      await _nativeAlarmChannel.invokeMethod('stopAlarmSound');
    } catch (_) {}
  }

  static Future<void> ensureInitialized() async {
    if (kIsWeb) return;
    if (!_iosChannelBound && Platform.isIOS) {
      _iosChannelBound = true;
      _nativeAlarmChannel.setMethodCallHandler((call) async {
        if (call.method == 'onAlarmFired') {
          final args = call.arguments is Map
              ? Map<String, dynamic>.from(call.arguments as Map)
              : <String, dynamic>{};
          final payloadStr = (args['payload'] ?? '').toString().trim();
          String produit = '';
          String posologie = '';
          String timeStr = '';
          int? remaining;
          if (payloadStr.startsWith('{')) {
            try {
              final decoded = jsonDecode(payloadStr);
              if (decoded is Map) {
                produit = (decoded['produit'] ?? '').toString().trim();
                posologie = (decoded['posologie'] ?? '').toString();
                timeStr = (decoded['time'] ?? '').toString();
                remaining = int.tryParse(decoded['remaining']?.toString() ?? '');
              }
            } catch (_) {}
          }
          if (produit.isEmpty) {
            produit = (args['body'] ?? 'Médicament').toString();
          }
          if (timeStr.isEmpty) {
            final now = DateTime.now();
            timeStr =
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
          }
          openInAppFullScreenAlarm(
            produit: produit,
            posologie: posologie,
            timeStr: timeStr,
            remainingDays: remaining,
          );
        }
      });
    }
    if (!_tzInitialized) {
      try {
        tz_data.initializeTimeZones();
        tz.setLocalLocation(_resolveLocalLocation());
        _tzInitialized = true;
      } catch (e) {
        debugPrint('[TreatmentAlarm] TZ init error: $e');
      }
    }

    if (!_channelCreated && Platform.isAndroid) {
      try {
        final androidImpl = _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        if (androidImpl != null) {
          final isAr = StorageService.getLanguageCode() == 'ar';
          await androidImpl.createNotificationChannel(
            AndroidNotificationChannel(
              alarmChannelId,
              isAr ? 'منبهات الأدوية - أبوتيكير' : 'Alarmes Traitement Apothicare',
              description: isAr
                  ? 'تنبيهات مخصصة لمواعيد تناول الأدوية'
                  : 'Alarmes personnalisées pour la prise de vos traitements',
              importance: Importance.max,
              playSound: true,
              sound: const RawResourceAndroidNotificationSound(alarmSoundAndroid),
              audioAttributesUsage: AudioAttributesUsage.alarm,
              enableVibration: true,
              vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 800]),
              enableLights: true,
              ledColor: const Color(0xFF71A246),
            ),
          );
          _channelCreated = true;
        }
      } catch (e) {
        debugPrint('[TreatmentAlarm] Channel create error: $e');
      }
    }
  }

  static tz.Location _resolveLocalLocation() {
    try {
      // Tunisia (UTC+1) is the primary timezone; fallback matches device UTC offset
      final nowOffset = DateTime.now().timeZoneOffset;
      if (nowOffset.inMinutes == 60) {
        return tz.getLocation('Africa/Tunis');
      }
      for (final loc in tz.timeZoneDatabase.locations.values) {
        final locOffset = Duration(milliseconds: loc.currentTimeZone.offset);
        if (locOffset == nowOffset) {
          return loc;
        }
      }
    } catch (_) {}
    return tz.UTC;
  }

  /// Génère des heures par défaut propres selon la posologie (ex: "2" -> 08:00, 20:00)
  static List<String> defaultTimesForPosologie(dynamic posologie) {
    final raw = (posologie ?? '').toString().trim();
    final match = RegExp(r'\d+').firstMatch(raw);
    final count = int.tryParse(match?.group(0) ?? '') ?? 1;
    switch (count.clamp(1, 4)) {
      case 1:
        return ['08:00'];
      case 2:
        return ['08:00', '20:00'];
      case 3:
        return ['08:00', '14:00', '20:00'];
      default:
        return ['08:00', '12:00', '16:00', '20:00'];
    }
  }

  /// Normalise une liste d'heures depuis le serveur ou le stockage local (`["08:00", "20:00"]`)
  static List<String> parseTimes(dynamic rawTimes) {
    final List<String> result = [];
    dynamic source = rawTimes;
    if (source is String && source.trim().isNotEmpty) {
      try {
        source = jsonDecode(source);
      } catch (_) {
        source = source.split(',');
      }
    }
    if (source is List) {
      for (final entry in source) {
        final s = entry?.toString().trim() ?? '';
        final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s);
        if (m != null) {
          final h = int.tryParse(m.group(1)!) ?? -1;
          final min = int.tryParse(m.group(2)!) ?? -1;
          if (h >= 0 && h <= 23 && min >= 0 && min <= 59) {
            final formatted =
                '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
            if (!result.contains(formatted)) {
              result.add(formatted);
            }
          }
        }
      }
    }
    result.sort();
    return result;
  }

  static String _treatmentKey(Map<String, dynamic> item) {
    final id = item['id']?.toString().trim() ?? '';
    if (id.isNotEmpty && id != '0') return 't_$id';
    final medId = item['id_medicament']?.toString().trim() ?? '';
    final debut = item['date_debut']?.toString().trim() ?? '';
    return 'm_${medId}_$debut';
  }

  static String _extractProductName(Map<String, dynamic> item) {
    final nested = item['medicaments'] is Map
        ? Map<String, dynamic>.from(item['medicaments'] as Map)
        : <String, dynamic>{};
    final raw = (nested['produit'] ??
            item['produit'] ??
            item['nom_medicament'] ??
            item['medicamentName'] ??
            'Médicament')
        .toString()
        .trim();
    return raw.isNotEmpty ? raw : 'Médicament';
  }

  /// Retourne la configuration locale d'alarme pour un traitement donné
  static ({bool enabled, List<String> times}) getAlarmConfigForTreatment(
    Map<String, dynamic> item, {
    int? userId,
  }) {
    final uid = userId ?? StorageService.getUser()?.id;
    final serverTimes = parseTimes(item['times']);
    final fallbackTimes = serverTimes.isNotEmpty
        ? serverTimes
        : defaultTimesForPosologie(item['posologie']);

    if (uid == null) {
      return (enabled: true, times: fallbackTimes);
    }

    final allConfigs = StorageService.getTreatmentAlarmConfigs(uid);
    final key = _treatmentKey(item);
    final saved = allConfigs[key];
    if (saved is Map) {
      final enabled = saved['enabled'] != false;
      final savedTimes = parseTimes(saved['times']);
      return (
        enabled: enabled,
        times: savedTimes.isNotEmpty ? savedTimes : fallbackTimes,
      );
    }

    return (enabled: true, times: fallbackTimes);
  }

  /// Sauvegarde la configuration d'alarme d'un traitement et replanifie les alarmes
  static Future<void> saveAlarmConfigForTreatment({
    required Map<String, dynamic> item,
    required bool enabled,
    required List<String> times,
    required List<dynamic> allMedicaments,
    int? userId,
  }) async {
    final uid = userId ?? StorageService.getUser()?.id;
    if (uid == null) return;

    final cleanTimes = parseTimes(times);
    final allConfigs = StorageService.getTreatmentAlarmConfigs(uid);
    allConfigs[_treatmentKey(item)] = {
      'enabled': enabled,
      'times': cleanTimes,
      'produit': _extractProductName(item),
      'posologie': (item['posologie'] ?? '').toString(),
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await StorageService.saveTreatmentAlarmConfigs(uid, allConfigs);
    // Planifier les notifications système immédiatement en arrière-plan
    // afin que la popup « Alarme Apothicare » se ferme instantanément sur iOS & Android.
    unawaited(
      syncAllActiveTreatmentAlarms(allMedicaments, userId: uid).catchError((e) {
        debugPrint('[TreatmentAlarm] Background sync error: $e');
      }),
    );
  }

  static NotificationDetails _buildAlarmDetails({
    required bool isAr,
    required String title,
    required String body,
    required String bigText,
  }) {
    final androidDetails = AndroidNotificationDetails(
      alarmChannelId,
      isAr ? 'منبهات الأدوية - أبوتيكير' : 'Alarmes Traitement Apothicare',
      channelDescription: isAr
          ? 'تنبيهات مخصصة لمواعيد تناول الأدوية'
          : 'Alarmes personnalisées pour la prise de vos traitements',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      fullScreenIntent: true,
      onlyAlertOnce: true,
      playSound: true,
      sound: const RawResourceAndroidNotificationSound(alarmSoundAndroid),
      enableVibration: true,
      vibrationPattern: Int64List.fromList([0, 600, 300, 600, 300, 600, 400, 800]),
      color: const Color(0xFF71A246),
      icon: '@mipmap/launcher_icon',
      visibility: NotificationVisibility.public,
      styleInformation: BigTextStyleInformation(
        bigText,
        contentTitle: title,
        summaryText: isAr ? 'أبوتيكير • تذكير العلاج' : 'Apothicare • Suivi traitement',
      ),
      actions: <AndroidNotificationAction>[
        AndroidNotificationAction(
          actionMarkTaken,
          isAr ? 'تم التناول ✓' : 'Pris ✓',
          cancelNotification: true,
          showsUserInterface: false,
        ),
        AndroidNotificationAction(
          actionSnooze10,
          isAr ? 'تذكير (+10 د)' : 'Rappeler (+10 min)',
          cancelNotification: true,
          showsUserInterface: false,
        ),
      ],
    );

    final iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: alarmSoundIos,
      categoryIdentifier: isAr ? iosCategoryAr : iosCategoryFr,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    return NotificationDetails(android: androidDetails, iOS: iosDetails);
  }

  static ({String title, String body, String bigText}) _localizedAlarmTexts({
    required bool isAr,
    required String produit,
    required String posologie,
    required String timeStr,
    int? remainingDays,
    bool isSnooze = false,
  }) {
    final cleanPoso = posologie.trim();
    if (isAr) {
      final title = isSnooze
          ? '⏰ تذكير أبوتيكير (+10 د) — موعد الدواء'
          : '⏰ منبه أبوتيكير — موعد الدواء';
      final body = 'العلاج : $produit • الوقت : $timeStr';
      final lines = <String>[
        'الدواء : $produit',
        if (cleanPoso.isNotEmpty && cleanPoso != '-') 'الجرعة : $cleanPoso مرات / يوم',
        'الموعد : $timeStr',
        if (remainingDays != null && remainingDays > 0)
          'المدة المتبقية : $remainingDays أيام',
        'حافظ على انتظامك في تناول علاجك مع أبوتيكير.',
      ];
      return (title: title, body: body, bigText: lines.join('\n'));
    }

    final title = isSnooze
        ? '⏰ Rappel Apothicare (+10 min) — Prise de médicament'
        : '⏰ Alarme Apothicare — Prise de médicament';
    final body = 'Traitement : $produit • Heure : $timeStr';
    final lines = <String>[
      'Traitement : $produit',
      if (cleanPoso.isNotEmpty && cleanPoso != '-')
        'Posologie : $cleanPoso fois / jour',
      'Heure prévue : $timeStr',
      if (remainingDays != null && remainingDays > 0)
        'Jours restants : $remainingDays j',
      'Pensez à prendre votre médicament à l\'heure avec Apothicare.',
    ];
    return (title: title, body: body, bigText: lines.join('\n'));
  }

  static int _computeNotificationId(int userId, String treatmentKey, int timeIndex) {
    final hash = ('$userId:$treatmentKey:$timeIndex').hashCode.abs() % 800000;
    return 100000 + hash; // Namespace réservé 100000..899999 (sans conflit avec le chat)
  }

  /// Synchronise et programme toutes les alarmes locales des traitements actifs du patient
  static Future<void> syncAllActiveTreatmentAlarms(
    List<dynamic> medicaments, {
    int? userId,
  }) async {
    if (kIsWeb) return;
    final user = StorageService.getUser();
    final uid = userId ?? user?.id;
    if (uid == null) return;
    // Uniquement pour les patients (rôle 3)
    if (user != null && user.idRole != null && user.idRole != 3 && !user.isPatient) {
      return;
    }

    _lastKnownMedicaments = List<dynamic>.from(medicaments);
    await ensureInitialized();

    // 1. Annuler les anciennes alarmes programmées de cet utilisateur
    final previousIds = StorageService.getScheduledTreatmentAlarmIds(uid);
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _nativeAlarmChannel.invokeMethod('cancelAllAlarms');
      } catch (_) {}
    }
    for (final oldId in previousIds) {
      try {
        await _plugin.cancel(oldId);
      } catch (_) {}
    }

    final bool isAr = StorageService.getLanguageCode() == 'ar';
    final List<int> newScheduledIds = [];
    final nowTz = tz.TZDateTime.now(tz.local);

    for (final rawItem in medicaments) {
      if (rawItem is! Map) continue;
      final item = Map<String, dynamic>.from(rawItem);

      // Ne planifier que les traitements encore actifs
      final dateDebut = item['date_debut']?.toString();
      final dateFin = item['date_fin']?.toString();
      final duree = item['duree'];
      final remaining = _computeRemainingDays(dateDebut, duree, dateFin);
      if (remaining != null && remaining <= 0) continue;

      final config = getAlarmConfigForTreatment(item, userId: uid);
      if (!config.enabled || config.times.isEmpty) continue;

      final produit = _extractProductName(item);
      final posologie = (item['posologie'] ?? '').toString();
      final tKey = _treatmentKey(item);

      for (int idx = 0; idx < config.times.length; idx++) {
        final timeStr = config.times[idx];
        final parts = timeStr.split(':');
        if (parts.length != 2) continue;
        final hour = int.tryParse(parts[0]) ?? 8;
        final minute = int.tryParse(parts[1]) ?? 0;

        var scheduledDate = tz.TZDateTime(
          tz.local,
          nowTz.year,
          nowTz.month,
          nowTz.day,
          hour,
          minute,
        );
        if (scheduledDate.isBefore(nowTz.add(const Duration(seconds: 5)))) {
          scheduledDate = scheduledDate.add(const Duration(days: 1));
        }

        final notifId = _computeNotificationId(uid, tKey, idx);
        final texts = _localizedAlarmTexts(
          isAr: isAr,
          produit: produit,
          posologie: posologie,
          timeStr: timeStr,
          remainingDays: remaining,
        );

        final payload = jsonEncode({
          'routeType': 'rappel_medicament',
          'type': 'rappel_medicament',
          'user_id': uid,
          'produit': produit,
          'posologie': posologie,
          'time': timeStr,
          'remaining': remaining,
        });

        final details = _buildAlarmDetails(
          isAr: isAr,
          title: texts.title,
          body: texts.body,
          bigText: texts.bigText,
        );

        if (Platform.isAndroid) {
          // Utilise l'alarme native Android (AlarmClock + TreatmentAlarmActivity plein écran sur verrouillage)
          try {
            await _nativeAlarmChannel.invokeMethod('scheduleAlarm', {
              'alarmId': notifId,
              'triggerAtMillis': scheduledDate.millisecondsSinceEpoch,
              'produit': produit,
              'posologie': posologie,
              'timeStr': timeStr,
              'remainingDays': remaining ?? -1,
              'isArabic': isAr,
              'repeatDaily': true,
              'hour': hour,
              'minute': minute,
            });
            newScheduledIds.add(notifId);
            continue;
          } catch (e) {
            debugPrint('[TreatmentAlarm] Native Android schedule fallback: $e');
          }
        }

        if (Platform.isIOS) {
          // Sur iOS 26+, utiliser l'API officielle Apple AlarmKit (vraie alarme plein écran
          // par-dessus l'écran verrouillé, avec Pris ✓ et Rappeler +10 min).
          // Sur iOS 15–18 ou si refusé, renvoie false et bascule automatiquement sur UNUserNotificationCenter.
          try {
            final scheduledByAlarmKit = await _nativeAlarmChannel.invokeMethod<bool>(
              'scheduleAlarmKit',
              {
                'alarmId': notifId,
                'triggerAtMillis': scheduledDate.millisecondsSinceEpoch,
                'produit': produit,
                'posologie': posologie,
                'timeStr': timeStr,
                'remainingDays': remaining ?? -1,
                'isArabic': isAr,
                'repeatDaily': true,
                'hour': hour,
                'minute': minute,
              },
            );
            if (scheduledByAlarmKit == true) {
              newScheduledIds.add(notifId);
              continue;
            }
          } catch (e) {
            debugPrint('[TreatmentAlarm] AlarmKit iOS fallback: $e');
          }
        }

        try {
          await _plugin.zonedSchedule(
            notifId,
            texts.title,
            texts.body,
            scheduledDate,
            details,
            androidScheduleMode: AndroidScheduleMode.alarmClock,
            uiLocalNotificationDateInterpretation:
                UILocalNotificationDateInterpretation.absoluteTime,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: payload,
          );
          newScheduledIds.add(notifId);
        } catch (_) {
          // Fallback exactAllowWhileIdle puis inexactAllowWhileIdle
          try {
            await _plugin.zonedSchedule(
              notifId,
              texts.title,
              texts.body,
              scheduledDate,
              details,
              androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
              uiLocalNotificationDateInterpretation:
                  UILocalNotificationDateInterpretation.absoluteTime,
              matchDateTimeComponents: DateTimeComponents.time,
              payload: payload,
            );
            newScheduledIds.add(notifId);
          } catch (_) {
            try {
              await _plugin.zonedSchedule(
                notifId,
                texts.title,
                texts.body,
                scheduledDate,
                details,
                androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
                uiLocalNotificationDateInterpretation:
                    UILocalNotificationDateInterpretation.absoluteTime,
                matchDateTimeComponents: DateTimeComponents.time,
                payload: payload,
              );
              newScheduledIds.add(notifId);
            } catch (err) {
              debugPrint('[TreatmentAlarm] Schedule error for $produit @ $timeStr: $err');
            }
          }
        }
      }
    }

    await StorageService.saveScheduledTreatmentAlarmIds(uid, newScheduledIds);
  }

  /// Reprogramme immédiatement toutes les alarmes dans la nouvelle langue (FR <-> AR)
  static Future<void> rescheduleForCurrentLanguage() async {
    if (kIsWeb) return;
    if (_lastKnownMedicaments.isEmpty) return;
    await syncAllActiveTreatmentAlarms(_lastKnownMedicaments);
  }

  /// Teste immédiatement l'alarme Apothicare pour un traitement (plein écran + sonnerie 8s + langue active)
  static Future<void> showTestAlarm({
    required Map<String, dynamic> item,
    required String timeStr,
  }) async {
    if (kIsWeb) return;
    await ensureInitialized();
    final bool isAr = StorageService.getLanguageCode() == 'ar';
    final produit = _extractProductName(item);
    final posologie = (item['posologie'] ?? '').toString();
    final remaining = _computeRemainingDays(
      item['date_debut']?.toString(),
      item['duree'],
      item['date_fin']?.toString(),
    );

    if (Platform.isAndroid) {
      try {
        await _nativeAlarmChannel.invokeMethod('showTestFullScreenAlarm', {
          'produit': produit,
          'posologie': posologie,
          'timeStr': timeStr,
          'remainingDays': remaining ?? -1,
          'isArabic': isAr,
        });
        return;
      } catch (_) {}
    }

    if (Platform.isIOS) {
      // Sur iOS en premier plan : ouvrir directement l'écran plein écran d'alarme Apothicare
      // avec les 2 boutons (Pris ✓ / Rappeler +10 min) et la sonnerie complète de 8 secondes.
      openInAppFullScreenAlarm(
        produit: produit,
        posologie: posologie,
        timeStr: timeStr,
        remainingDays: remaining,
      );
      return;
    }

    final texts = _localizedAlarmTexts(
      isAr: isAr,
      produit: produit,
      posologie: posologie,
      timeStr: timeStr,
      remainingDays: remaining,
    );

    final details = _buildAlarmDetails(
      isAr: isAr,
      title: texts.title,
      body: texts.body,
      bigText: texts.bigText,
    );

    final uid = StorageService.getUser()?.id;
    final payload = jsonEncode({
      'routeType': 'rappel_medicament',
      'type': 'rappel_medicament',
      if (uid != null) 'user_id': uid,
      'produit': produit,
      'posologie': posologie,
      'time': timeStr,
      'remaining': remaining,
    });

    await _plugin.show(
      999001,
      texts.title,
      texts.body,
      details,
      payload: payload,
    );
  }

  static void openInAppFullScreenAlarm({
    required String produit,
    String posologie = '',
    String timeStr = '08:00',
    int? remainingDays,
  }) {
    if (_isAlarmScreenOpen) return;
    final nav = AppToast.navigatorKey.currentState;
    if (nav == null) return;
    _isAlarmScreenOpen = true;
    nav.push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => TreatmentAlarmScreen(
          produit: produit,
          posologie: posologie,
          timeStr: timeStr,
          remainingDays: remainingDays,
        ),
      ),
    ).whenComplete(() {
      _isAlarmScreenOpen = false;
      stopAlarmSound();
    });
  }

  static Future<void> scheduleSnooze10Min({
    required String produit,
    String posologie = '',
    int? remainingDays,
  }) async {
    if (kIsWeb) return;
    await ensureInitialized();
    final bool isAr = StorageService.getLanguageCode() == 'ar';
    final snoozeTime = tz.TZDateTime.now(tz.local).add(const Duration(minutes: 10));
    final timeStr =
        '${snoozeTime.hour.toString().padLeft(2, '0')}:${snoozeTime.minute.toString().padLeft(2, '0')}';
    final snoozeId = 950000 + (DateTime.now().millisecondsSinceEpoch % 40000);

    if (Platform.isAndroid) {
      try {
        await _nativeAlarmChannel.invokeMethod('scheduleAlarm', {
          'alarmId': snoozeId,
          'triggerAtMillis': snoozeTime.millisecondsSinceEpoch,
          'produit': produit,
          'posologie': posologie,
          'timeStr': timeStr,
          'remainingDays': remainingDays ?? -1,
          'isArabic': isAr,
          'repeatDaily': false,
          'hour': snoozeTime.hour,
          'minute': snoozeTime.minute,
        });
        return;
      } catch (_) {}
    }

    if (Platform.isIOS) {
      try {
        final ok = await _nativeAlarmChannel.invokeMethod<bool>('scheduleAlarmKit', {
          'alarmId': snoozeId,
          'triggerAtMillis': snoozeTime.millisecondsSinceEpoch,
          'produit': produit,
          'posologie': posologie,
          'timeStr': timeStr,
          'remainingDays': remainingDays ?? -1,
          'isArabic': isAr,
          'repeatDaily': false,
          'hour': snoozeTime.hour,
          'minute': snoozeTime.minute,
        });
        if (ok == true) return;
      } catch (_) {}
    }

    final texts = _localizedAlarmTexts(
      isAr: isAr,
      produit: produit,
      posologie: posologie,
      timeStr: timeStr,
      remainingDays: remainingDays,
      isSnooze: true,
    );
    final details = _buildAlarmDetails(
      isAr: isAr,
      title: texts.title,
      body: texts.body,
      bigText: texts.bigText,
    );
    final uid = StorageService.getUser()?.id;
    final payload = jsonEncode({
      'routeType': 'rappel_medicament',
      'type': 'rappel_medicament',
      if (uid != null) 'user_id': uid,
      'produit': produit,
      'posologie': posologie,
      'time': timeStr,
      'remaining': remainingDays,
    });
    try {
      await _plugin.zonedSchedule(
        snoozeId,
        texts.title,
        texts.body,
        snoozeTime,
        details,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    } catch (_) {}
  }

  /// Gère les boutons d'action sur la notification (« Pris ✓ » / « Rappeler +10 min »)
  static Future<bool> handleNotificationAction(NotificationResponse response) async {
    final actionId = response.actionId;
    if (actionId != actionSnooze10 && actionId != actionMarkTaken) {
      return false;
    }

    if (actionId == actionMarkTaken) {
      if (response.id != null) {
        try {
          await _plugin.cancel(response.id!);
        } catch (_) {}
      }
      return true;
    }

    // Snooze +10 minutes dans la langue courante
    await ensureInitialized();
    final bool isAr = StorageService.getLanguageCode() == 'ar';
    String produit = isAr ? 'دواء' : 'Médicament';
    String posologie = '';
    int? remaining;

    if (response.payload != null && response.payload!.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.payload!);
        if (decoded is Map) {
          produit = (decoded['produit'] ?? produit).toString();
          posologie = (decoded['posologie'] ?? '').toString();
          remaining = int.tryParse(decoded['remaining']?.toString() ?? '');
        }
      } catch (_) {}
    }

    final snoozeTime = tz.TZDateTime.now(tz.local).add(const Duration(minutes: 10));
    final timeStr =
        '${snoozeTime.hour.toString().padLeft(2, '0')}:${snoozeTime.minute.toString().padLeft(2, '0')}';

    final texts = _localizedAlarmTexts(
      isAr: isAr,
      produit: produit,
      posologie: posologie,
      timeStr: timeStr,
      remainingDays: remaining,
      isSnooze: true,
    );

    final details = _buildAlarmDetails(
      isAr: isAr,
      title: texts.title,
      body: texts.body,
      bigText: texts.bigText,
    );

    final snoozeId = 950000 + (DateTime.now().millisecondsSinceEpoch % 40000);
    try {
      await _plugin.zonedSchedule(
        snoozeId,
        texts.title,
        texts.body,
        snoozeTime,
        details,
        androidScheduleMode: AndroidScheduleMode.alarmClock,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: response.payload,
      );
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          snoozeId,
          texts.title,
          texts.body,
          snoozeTime,
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: response.payload,
        );
      } catch (_) {}
    }
    return true;
  }

  /// Annule toutes les alarmes de traitement (lors de la déconnexion)
  static Future<void> cancelAllTreatmentAlarms({int? userId}) async {
    if (kIsWeb) return;
    _lastKnownMedicaments = [];
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _nativeAlarmChannel.invokeMethod('cancelAllAlarms');
      } catch (_) {}
    }
    final uid = userId ?? StorageService.getUser()?.id;
    if (uid == null) return;
    final ids = StorageService.getScheduledTreatmentAlarmIds(uid);
    for (final id in ids) {
      try {
        await _plugin.cancel(id);
      } catch (_) {}
    }
    await StorageService.saveScheduledTreatmentAlarmIds(uid, []);
  }

  static int? _computeRemainingDays(String? dateDebut, dynamic duree, String? dateFin) {
    if (dateDebut == null || dateDebut.trim().isEmpty) return null;
    final debutParsed = DateTime.tryParse(dateDebut.trim());
    if (debutParsed == null) return null;

    int dureeInt = 0;
    if (duree is int) {
      dureeInt = duree;
    } else if (duree != null) {
      final raw = duree.toString().trim();
      dureeInt = int.tryParse(raw) ??
          int.tryParse(RegExp(r'\d+').firstMatch(raw)?.group(0) ?? '') ??
          0;
    }

    final debutDay = DateTime(debutParsed.year, debutParsed.month, debutParsed.day);
    if (dureeInt <= 0 && dateFin != null && dateFin.trim().isNotEmpty) {
      final finParsed = DateTime.tryParse(dateFin.trim());
      if (finParsed != null) {
        final finDay = DateTime(finParsed.year, finParsed.month, finParsed.day);
        final diff = finDay.difference(debutDay).inDays;
        if (diff > 0) dureeInt = diff;
      }
    }
    if (dureeInt <= 0) return null;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final reste = dureeInt - today.difference(debutDay).inDays;
    return reste >= 0 ? reste : 0;
  }
}
