import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/user_model.dart';
import '../network/api_client.dart';
import '../routes/app_routes.dart';
import '../storage/storage_service.dart';
import 'call_service.dart';
import 'treatment_alarm_service.dart';

/// Top-level background notification action handler (Pris / Snooze +10 min)
@pragma('vm:entry-point')
Future<void> _onBackgroundNotificationAction(NotificationResponse response) async {
  try {
    await StorageService.init().timeout(const Duration(seconds: 3));
  } catch (_) {}
  try {
    await TreatmentAlarmService.handleNotificationAction(response);
  } catch (_) {}
}

/// Top-level background message handler for Firebase Cloud Messaging (FCM)
/// This function MUST be a top-level function annotated with @pragma('vm:entry-point')
/// It is called by OS even when the app is completely terminated/closed!
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}

  debugPrint('[FCM Background] Message received while app closed/background: ${message.messageId}');

  try {
    final data = Map<String, dynamic>.from(message.data);
    final rawType = (data['type'] ?? 'message').toString();
    if (rawType == 'call_invite' || rawType == 'call_cancel') {
      await StorageService.initFastForPush().timeout(const Duration(seconds: 2));
    } else {
      await StorageService.init().timeout(const Duration(seconds: 5));
    }
  } catch (_) {}

  try {
    final notification = message.notification;
    final data = Map<String, dynamic>.from(message.data);
    final rawType = (data['type'] ?? 'message').toString();
    if (rawType == 'call_invite') {
      if (!NotificationService.isFreshCallInvite(data)) return;
      final token = StorageService.getToken();
      final user = StorageService.getUser();
      final hasSession = (token != null && token.isNotEmpty) || (user?.id != null && user!.id! > 0);
      if (hasSession) {
        final receiverId = NotificationService._parseInt(
          data['id_receiver'] ?? data['idReceiver'] ?? data['receiverId'],
        );
        if (receiverId == null || user?.id == null || receiverId == user!.id) {
          await CallService.showIncomingCallFromPush(data);
        }
      }
      return;
    }
    if (rawType == 'call_cancel') {
      await CallService.handleRemoteCallCancelFromPush(data);
      return;
    }
    final isAppUpdate = rawType == 'app_update';
    if (isAppUpdate && notification != null) {
      return;
    }

    UserModel? currentUser;
    if (!isAppUpdate) {
      final token = StorageService.getToken();
      currentUser = StorageService.getUser();
      if (token == null || token.isEmpty || currentUser == null || currentUser.id == null) {
        debugPrint('[FCM Background] Logged out -> ignoring notification.');
        return;
      }
      final receiverId = NotificationService._parseInt(
        data['id_receiver'] ?? data['idReceiver'] ?? data['receiverId'],
      );
      if (receiverId != null && receiverId != currentUser.id) {
        debugPrint('[FCM Background] Recipient mismatch ($receiverId != ${currentUser.id}) -> ignoring.');
        return;
      }
      final receiverRole = NotificationService._parseInt(
        data['receiver_role'] ?? data['receiverRole'] ?? data['id_role'] ?? data['role'],
      );
      if (receiverRole != null && receiverRole != currentUser.idRole) {
        debugPrint('[FCM Background] Role mismatch ($receiverRole != ${currentUser.idRole}) -> ignoring.');
        return;
      }
      final receiverName = (data['receiver_name'] ?? data['receiverName'] ?? '').toString().trim();
      if (receiverName.isNotEmpty &&
          !NotificationService._namesMatch(receiverName, currentUser.nom)) {
        debugPrint('[FCM Background] Name mismatch ($receiverName != ${currentUser.nom}) -> ignoring.');
        return;
      }
    }

    // If FCM already includes a system `notification` block, the OS displays it automatically;
    // only render a local notification here for data-only pushes so we don't duplicate banners.
    if (notification != null) {
      return;
    }

    final FlutterLocalNotificationsPlugin localNotif = FlutterLocalNotificationsPlugin();
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/launcher_icon');
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );
    await localNotif.initialize(initSettings);

    final title = data['title'] ?? data['senderName'] ?? 'Apothicare';
    final body = data['body'] ?? data['message'] ?? data['content'] ?? '';
    final payload = NotificationService._buildPayloadFromData(
      data,
      fallbackUser: currentUser,
    );

    if (body.toString().isNotEmpty || title.toString().isNotEmpty) {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        'apothicare_chat_channel_v4',
        'Messages & Alertes Apothicare',
        channelDescription: 'Canal instantané des messages et alertes Apothicare',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        icon: '@mipmap/launcher_icon',
      );
      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      await localNotif.show(
        DateTime.now().millisecondsSinceEpoch % 1000000,
        title.toString(),
        body.toString(),
        const NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: payload,
      );
    }
  } catch (e) {
    debugPrint('[FCM Background Error] $e');
  }
}

class NotificationService {
  static final FlutterLocalNotificationsPlugin _notificationsPlugin = FlutterLocalNotificationsPlugin();
  static bool _isInitialized = false;

  static const String updateTopicAll = 'apothicare_updates_all';
  static const String updateTopicAndroid = 'apothicare_updates_android';
  static const String updateTopicIos = 'apothicare_updates_ios';
  static const String _defaultAndroidStoreUrl =
      'https://play.google.com/store/apps/details?id=tn.medicacom.epharmacie';
  static const String _defaultIosStoreUrl =
      'https://apps.apple.com/tn/app/apothicare/id6760540666';

  /// Global Navigation Key accessor for notification tap redirects
  static GlobalKey<NavigatorState>? navigatorKey;

  static const Set<int> _messagerieRoles = {1, 2, 4, 6, 7, 8};
  static String? _pendingLaunchPayload;

  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString().trim());
  }

  /// Ignore stale `call_invite` pushes delivered late after the call window closed,
  /// without dropping valid calls when device/server clocks are skewed.
  static bool isFreshCallInvite(Map<String, dynamic> data, {int maxAgeMs = 90000}) {
    final tsMs = _parseInt(data['timestamp']);
    if (tsMs == null || tsMs <= 0) return true;
    final ageMs = DateTime.now().millisecondsSinceEpoch - tsMs;
    if (ageMs < -5000 || ageMs > 600000) return true;
    return ageMs <= maxAgeMs;
  }

  static String _normalizeName(String? value) =>
      (value ?? '').trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static bool _namesMatch(String? a, String? b) {
    final na = _normalizeName(a);
    final nb = _normalizeName(b);
    return na.isNotEmpty && nb.isNotEmpty && na == nb;
  }

  static bool _isMessageRouteType(String routeType) =>
      routeType.contains('message') ||
      routeType.contains('chat') ||
      routeType == 'group';

  static String _buildScopedPayload({
    required String routeType,
    int? senderId,
    int? targetUserId,
    int? targetRoleId,
    String? targetUserName,
  }) {
    final user = StorageService.getUser();
    final effectiveUserId = targetUserId ?? user?.id;
    final effectiveRoleId = targetRoleId ?? user?.idRole;
    final effectiveUserName = (targetUserName != null && targetUserName.trim().isNotEmpty)
        ? targetUserName.trim()
        : (user?.nom ?? '').trim();

    return jsonEncode({
      'routeType': routeType,
      if (senderId != null) 'senderId': senderId,
      if (effectiveUserId != null) 'targetUserId': effectiveUserId,
      if (effectiveRoleId != null) 'targetRoleId': effectiveRoleId,
      if (effectiveUserName.isNotEmpty) 'targetUserName': effectiveUserName,
    });
  }

  static String _buildPayloadFromData(
    Map<String, dynamic> data, {
    UserModel? fallbackUser,
  }) {
    final rawType = (data['type'] ?? 'message').toString();
    if (rawType == 'app_update') {
      final storeUrl = (data['store_url'] ?? '').toString().trim();
      return 'app_update|$storeUrl';
    }

    final user = fallbackUser ?? StorageService.getUser();
    final senderId = _parseInt(data['id_sender'] ?? data['senderId']);
    final targetUserId = _parseInt(
          data['id_receiver'] ?? data['idReceiver'] ?? data['receiverId'],
        ) ??
        user?.id;
    final targetRoleId = _parseInt(
          data['receiver_role'] ??
              data['receiverRole'] ??
              data['id_role'] ??
              data['role'],
        ) ??
        user?.idRole;
    final rawTargetName =
        (data['receiver_name'] ?? data['receiverName'] ?? '').toString().trim();
    final targetUserName =
        rawTargetName.isNotEmpty ? rawTargetName : (user?.nom ?? '').trim();

    return jsonEncode({
      'routeType': rawType,
      if (senderId != null) 'senderId': senderId,
      if (targetUserId != null) 'targetUserId': targetUserId,
      if (targetRoleId != null) 'targetRoleId': targetRoleId,
      if (targetUserName.isNotEmpty) 'targetUserName': targetUserName,
    });
  }

  static Map<String, dynamic>? _parsePayload(String payload) {
    final trimmed = payload.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    // Legacy string fallback (e.g. 'message:123' or 'actualite')
    String routeType = trimmed;
    int? senderId;
    if (trimmed.contains(':')) {
      final parts = trimmed.split(':');
      routeType = parts[0].trim();
      if (parts.length > 1) {
        senderId = int.tryParse(parts[1].trim());
      }
    }
    return {
      'routeType': routeType,
      if (senderId != null) 'senderId': senderId,
    };
  }

  static bool _isRecipientAuthorizedForPayload(Map<String, dynamic> parsed) {
    final token = StorageService.getToken();
    final currentUser = StorageService.getUser();
    if (token == null ||
        token.isEmpty ||
        currentUser == null ||
        currentUser.id == null) {
      return false;
    }

    final routeType = (parsed['routeType'] ?? parsed['type'] ?? '').toString();
    final isMsg = _isMessageRouteType(routeType);

    if (isMsg &&
        (currentUser.idRole == null ||
            !_messagerieRoles.contains(currentUser.idRole))) {
      return false;
    }

    final targetUserId = _parseInt(parsed['targetUserId']);
    if (targetUserId != null && targetUserId != currentUser.id) {
      return false;
    }

    final targetRoleId = _parseInt(parsed['targetRoleId']);
    if (targetRoleId != null && targetRoleId != currentUser.idRole) {
      return false;
    }

    final targetUserName = (parsed['targetUserName'] ?? '').toString().trim();
    if (targetUserName.isNotEmpty &&
        !_namesMatch(targetUserName, currentUser.nom)) {
      return false;
    }

    // Never auto-open a message thread unless the notification explicitly belongs to a known target user
    if (isMsg && targetUserId == null) {
      return false;
    }

    return true;
  }

  /// Clears any pending chat or notification navigation state (called on logout/expiry).
  static void clearPendingNavigation() {
    pendingOpenChatUserId = null;
    activeOpenChatUserId = null;
    _pendingLaunchPayload = null;
  }

  /// Executes any notification navigation captured during cold SplashScreen startup.
  static Future<void> consumePendingLaunchNavigation() async {
    final pending = _pendingLaunchPayload;
    _pendingLaunchPayload = null;
    if (pending == null || pending.isEmpty) return;
    await _handlePayloadNavigation(pending);
  }

  /// Subscribes device to global & platform-specific FCM update topics.
  static Future<void> subscribeToUpdateTopics() async {
    try {
      if (Platform.isIOS) {
        String? apnsToken = await FirebaseMessaging.instance
            .getAPNSToken()
            .timeout(const Duration(seconds: 3));
        if (apnsToken == null) {
          // Wait briefly for iOS APNs registration to complete on first launch
          await Future.delayed(const Duration(milliseconds: 1500));
          apnsToken = await FirebaseMessaging.instance
              .getAPNSToken()
              .timeout(const Duration(seconds: 3));
        }
        if (apnsToken == null) return;
      }

      final topics = <String>[
        updateTopicAll,
        if (Platform.isAndroid) updateTopicAndroid,
        if (Platform.isIOS) updateTopicIos,
      ];

      for (final topic in topics) {
        try {
          await FirebaseMessaging.instance
              .subscribeToTopic(topic)
              .timeout(const Duration(seconds: 4));
        } catch (e) {
          debugPrint('[FCM Topic] Failed to subscribe to $topic: $e');
        }
      }
    } catch (_) {}
  }

  /// Initialize notifications for iOS and Android (Local + Firebase Push)
  static Future<void> initialize({GlobalKey<NavigatorState>? navKey}) async {
    if (_isInitialized) return;
    navigatorKey = navKey;

    // 1. Android Local Initialization Settings
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/launcher_icon');

    // 2. iOS Local Initialization Settings (do not prompt OS alert before first frame)
    final DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: <DarwinNotificationCategory>[
        DarwinNotificationCategory(
          TreatmentAlarmService.iosCategoryFr,
          actions: <DarwinNotificationAction>[
            DarwinNotificationAction.plain(
              TreatmentAlarmService.actionMarkTaken,
              'Pris ✓',
            ),
            DarwinNotificationAction.plain(
              TreatmentAlarmService.actionSnooze10,
              'Rappeler (+10 min)',
            ),
          ],
        ),
        DarwinNotificationCategory(
          TreatmentAlarmService.iosCategoryAr,
          actions: <DarwinNotificationAction>[
            DarwinNotificationAction.plain(
              TreatmentAlarmService.actionMarkTaken,
              'تم التناول ✓',
            ),
            DarwinNotificationAction.plain(
              TreatmentAlarmService.actionSnooze10,
              'تذكير (+10 د)',
            ),
          ],
        ),
      ],
    );

    final InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    try {
      await _notificationsPlugin
          .initialize(
            initSettings,
            onDidReceiveNotificationResponse: _onNotificationTapped,
            onDidReceiveBackgroundNotificationResponse: _onBackgroundNotificationAction,
          )
          .timeout(const Duration(seconds: 4));
      final launchDetails =
          await _notificationsPlugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final launchPayload = launchDetails?.notificationResponse?.payload;
        if (launchPayload != null && launchPayload.isNotEmpty) {
          _handlePayloadNavigation(launchPayload);
        }
      }
      final initialToken = StorageService.getToken();
      if (initialToken == null || initialToken.isEmpty) {
        await _notificationsPlugin.cancelAll();
      }
    } catch (e) {
      debugPrint('[NotificationService] Local init warning: $e');
    }

    // 3. Create high-importance Android Notification Channel
    if (Platform.isAndroid) {
      final androidImplementation = _notificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (androidImplementation != null) {
        await androidImplementation.createNotificationChannel(
          const AndroidNotificationChannel(
            'apothicare_chat_channel_v4',
            'Messages & Alertes Apothicare',
            description: 'Canal instantané des messages et alertes Apothicare',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          ),
        );
        // Request runtime permission for Android 13+
        await androidImplementation.requestNotificationsPermission();
      }
    }
    await TreatmentAlarmService.ensureInitialized();

    // 4. Initialize Firebase & FCM (bounded timeouts, without blocking prompt)
    try {
      await Firebase.initializeApp().timeout(const Duration(seconds: 4));
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
      subscribeToUpdateTopics();

      try {
        // Present notification alert while app is in foreground
        await FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
              alert: true,
              badge: true,
              sound: true,
            )
            .timeout(const Duration(seconds: 3));
      } catch (_) {}

      // Handle Foreground FCM Messages
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        final data = Map<String, dynamic>.from(message.data);
        final rawType = (data['type'] ?? 'message').toString();
        if (rawType == 'call_invite') {
          if (!isFreshCallInvite(data)) return;
          final currentUser = StorageService.getUser();
          final token = StorageService.getToken();
          if (token != null && token.isNotEmpty && currentUser?.id != null) {
            final receiverId = _parseInt(
              data['id_receiver'] ?? data['idReceiver'] ?? data['receiverId'],
            );
            if (receiverId == null || receiverId == currentUser!.id) {
              CallService.handleForegroundCallInvitePush(data);
            }
          }
          return;
        }
        if (rawType == 'call_cancel') {
          CallService.handleRemoteCallCancelFromPush(data);
          return;
        }
        final isAppUpdate = rawType == 'app_update';
        if (!isAppUpdate) {
          final parsed = {
            'routeType': rawType,
            'targetUserId': _parseInt(
              data['id_receiver'] ?? data['idReceiver'] ?? data['receiverId'],
            ) ?? StorageService.getUser()?.id,
            'targetRoleId': _parseInt(
              data['receiver_role'] ?? data['receiverRole'] ?? data['id_role'] ?? data['role'],
            ),
            'targetUserName': (data['receiver_name'] ?? data['receiverName'] ?? '').toString().trim(),
          };
          if (!_isRecipientAuthorizedForPayload(parsed)) {
            debugPrint('[FCM Foreground] Logged out or recipient mismatch -> ignoring notification.');
            return;
          }
        }
        debugPrint('[FCM Foreground] Message received: ${message.messageId}');
        final notification = message.notification;
        final senderId = _parseInt(data['id_sender'] ?? data['senderId']);
        final title = isAppUpdate
            ? (notification?.title ?? data['title'] ?? 'Mise à jour Apothicare disponible').toString()
            : (data['senderName'] ?? notification?.title ?? data['title'] ?? 'Apothicare').toString();
        final body = (notification?.body ?? data['body'] ?? data['message'] ?? '').toString();
        final payload = _buildPayloadFromData(data);

        if (title.isNotEmpty || body.isNotEmpty) {
          if (!isAppUpdate && _isMessageRouteType(rawType)) {
            showMessengerInAppBanner(
              senderId: senderId,
              senderName: title.replaceFirst(RegExp(r'^Nouveau message de\s*', caseSensitive: false), '').replaceFirst(RegExp(r'\s*!$'), ''),
              message: body.isNotEmpty ? body : '📷 Pièce jointe',
            );
          }
          // On iOS, APNs already displays FCM notifications containing a `notification` block in foreground
          if (!(Platform.isIOS && notification != null && isAppUpdate)) {
            showNotification(
              id: isAppUpdate ? 777001 : (senderId ?? (DateTime.now().millisecondsSinceEpoch % 1000000)),
              title: title,
              body: body,
              payload: payload,
            );
          }
        }
      });

      // Handle notification tap when app is in background (but not terminated)
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final data = Map<String, dynamic>.from(message.data);
        final rawType = (data['type'] ?? 'message').toString();
        if (rawType == 'call_invite') {
          if (isFreshCallInvite(data)) {
            CallService.handleForegroundCallInvitePush(data);
          }
          return;
        }
        final isAppUpdate = rawType == 'app_update';
        if (!isAppUpdate) {
          final parsed = _parsePayload(_buildPayloadFromData(data));
          if (parsed == null || !_isRecipientAuthorizedForPayload(parsed)) {
            debugPrint('[FCM onMessageOpenedApp] Logged out or recipient mismatch -> ignoring tap.');
            return;
          }
        }
        debugPrint('[FCM onMessageOpenedApp] Notification tapped: $data');
        _handlePayloadNavigation(_buildPayloadFromData(data));
      });

      // Handle notification tap when app is opened from a terminated (completely closed) state
      FirebaseMessaging.instance.getInitialMessage().then((RemoteMessage? message) {
        if (message == null) return;
        final data = Map<String, dynamic>.from(message.data);
        final rawType = (data['type'] ?? 'message').toString();
        if (rawType == 'call_invite') {
          if (isFreshCallInvite(data)) {
            CallService.handleForegroundCallInvitePush(data);
          }
          return;
        }
        final isAppUpdate = rawType == 'app_update';
        final payload = _buildPayloadFromData(data);
        if (!isAppUpdate) {
          final parsed = _parsePayload(payload);
          if (parsed == null || !_isRecipientAuthorizedForPayload(parsed)) {
            debugPrint('[FCM getInitialMessage] Logged out or recipient mismatch -> ignoring launch.');
            return;
          }
        }
        debugPrint('[FCM getInitialMessage] Launched from closed state: $data');
        _handlePayloadNavigation(payload);
      });

      // Listen for token refresh
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        if (kDebugMode) {
          debugPrint('[FCM] Token refreshed: $newToken');
        }
        subscribeToUpdateTopics();
        final token = StorageService.getToken();
        if (token != null && token.isNotEmpty) {
          syncFcmToken(ApiClient(), force: true);
        }
      });
    } catch (e) {
      debugPrint('[NotificationService] Firebase init warning: $e');
    }

    _isInitialized = true;
  }

  /// Request permissions on demand
  static Future<bool> requestPermissions() async {
    try {
      if (!_isInitialized) {
        try {
          await initialize(navKey: navigatorKey).timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      if (Platform.isIOS) {
        final settings = await FirebaseMessaging.instance
            .requestPermission(
              alert: true,
              badge: true,
              sound: true,
              provisional: false,
            )
            .timeout(const Duration(seconds: 5));
        final iosImplementation = _notificationsPlugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
        await iosImplementation
            ?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            )
            .timeout(const Duration(seconds: 5));
        final granted = settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
        if (granted) {
          subscribeToUpdateTopics();
        }
        return granted;
      } else if (Platform.isAndroid) {
        final androidImplementation = _notificationsPlugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        final granted = await androidImplementation?.requestNotificationsPermission() ?? false;
        if (granted) {
          subscribeToUpdateTopics();
        }
        return granted;
      }
    } catch (_) {}
    return true;
  }

  /// Get current FCM Device Token with iOS APNs token resilience
  static Future<String?> getFcmToken() async {
    try {
      if (Platform.isIOS) {
        final apnsToken = await FirebaseMessaging.instance.getAPNSToken();
        if (apnsToken == null) {
          debugPrint('[FCM Info] Simulateur iOS : pas de jeton APNs (normal sur simulateur Mac). Les notifications in-app et locales restent 100% actives.');
          return null;
        }
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (kDebugMode) {
        debugPrint('[FCM Token] $token');
      }
      return token;
    } catch (e) {
      debugPrint('[FCM Token Info] $e');
      return null;
    }
  }

  /// Sync FCM Device Token with Apothicare Backend (user/updateFcmToken)
  /// Avec plusieurs tentatives : indispensable pour recevoir les appels quand l'app est fermée.
  static bool _fcmSyncInFlight = false;
  static String? _lastSyncedFcmKey;

  static Future<void> syncFcmToken(ApiClient api, {bool force = false}) async {
    if (_fcmSyncInFlight) return;
    final authToken = StorageService.getToken();
    if (authToken == null || authToken.isEmpty) return;
    _fcmSyncInFlight = true;
    try {
      const delays = [0, 2, 4, 8];
      for (final delaySec in delays) {
        if (delaySec > 0) {
          await Future.delayed(Duration(seconds: delaySec));
        }
        final currentAuth = StorageService.getToken();
        if (currentAuth == null || currentAuth.isEmpty) return;
        try {
          if (Firebase.apps.isEmpty) {
            await Firebase.initializeApp().timeout(const Duration(seconds: 5));
          }
          final token = await getFcmToken();
          if (token == null || token.isEmpty) continue;

          final key = '${currentAuth.hashCode}:$token';
          if (!force && _lastSyncedFcmKey == key) return;

          await api.post(
            'user/updateFcmToken',
            data: {'fcm_token': token},
            timeout: const Duration(seconds: 8),
          );
          _lastSyncedFcmKey = key;
          if (kDebugMode) {
            debugPrint('[FCM Sync] Token successfully registered on server: $token');
          }
          return;
        } catch (e) {
          debugPrint('[FCM Sync Error] attempt failed: $e');
        }
      }
    } finally {
      _fcmSyncInFlight = false;
    }
  }

  /// Cleanup when user logs out: clear server token, cancel local notifications, and delete FCM token
  static Future<void> onLogout(ApiClient api, {String? authToken}) async {
    clearPendingNavigation();
    try {
      // 1. Tell backend to detach FCM token for this user (using captured token before storage clear)
      final effectiveToken = (authToken != null && authToken.isNotEmpty)
          ? authToken
          : StorageService.getToken();
      if (effectiveToken != null && effectiveToken.isNotEmpty) {
        await api.post(
          'user/updateFcmToken',
          data: {'fcm_token': ''},
          options: Options(headers: {'x-access-token': effectiveToken}),
        );
        debugPrint('[FCM Logout] Successfully cleared token on backend');
      }
    } catch (e) {
      debugPrint('[FCM Logout Error] Backend update failed: $e');
    }

    try {
      // 2. Cancel all pending local notifications on the device
      await _notificationsPlugin.cancelAll();
      debugPrint('[FCM Logout] Cancelled all pending notifications');
    } catch (_) {}

    try {
      await CallService.instance.onLogout();
    } catch (_) {}

    try {
      // 3. Delete FCM token so Google/Apple push servers permanently stop routing notifications to this device token
      if (Platform.isIOS) {
        final apns = await FirebaseMessaging.instance.getAPNSToken();
        if (apns == null) return;
      }
      await FirebaseMessaging.instance.deleteToken();
      debugPrint('[FCM Logout] Successfully deleted FCM registration token');
    } catch (_) {}
  }

  /// Show standard system notification
  static Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      'apothicare_chat_channel_v4',
      'Messages & Alertes Apothicare',
      channelDescription: 'Canal instantané des messages et alertes Apothicare',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
      icon: '@mipmap/launcher_icon',
      color: const Color(0xFF71A246),
      category: AndroidNotificationCategory.message,
      styleInformation: BigTextStyleInformation(
        body,
        contentTitle: title,
      ),
      visibility: NotificationVisibility.public,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _notificationsPlugin.show(
      id,
      title,
      body,
      notificationDetails,
      payload: payload,
    );
  }

  /// Test notification helper
  static Future<void> showTestNotification() async {
    await showNotification(
      id: 9999,
      title: '🔔 Test Notification Apothicare',
      body: 'Les notifications système fonctionnent parfaitement sur votre téléphone !',
      payload: 'actualite',
    );
  }

  /// Active chat user ID to suppress redundant banners when already chatting with that user
  static int? activeOpenChatUserId;

  /// Pending chat user ID to open when navigating to /messagerie
  static int? pendingOpenChatUserId;

  static OverlayEntry? _activeBannerEntry;

  /// Show Messenger-style floating in-app chat notification banner at the top of the screen
  static void showMessengerInAppBanner({
    int? senderId,
    required String senderName,
    required String message,
  }) {
    if (senderId != null && activeOpenChatUserId == senderId) {
      return;
    }
    final navState = navigatorKey?.currentState;
    final overlay = navState?.overlay;
    if (overlay == null) return;

    _activeBannerEntry?.remove();
    _activeBannerEntry = null;

    final cleanName = senderName.trim().isEmpty ? 'Contact Apothicare' : senderName.trim();
    final initial = cleanName[0].toUpperCase();

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) {
        final topPad = MediaQuery.of(ctx).padding.top;
        return Positioned(
          top: topPad + 10,
          left: 14,
          right: 14,
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: () {
                if (_activeBannerEntry == entry) {
                  entry.remove();
                  _activeBannerEntry = null;
                }
                _handlePayloadNavigation(
                  _buildScopedPayload(routeType: 'message', senderId: senderId),
                );
              },
              onVerticalDragEnd: (_) {
                if (_activeBannerEntry == entry) {
                  entry.remove();
                  _activeBannerEntry = null;
                }
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.16),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    // Messenger Avatar with Online green dot
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF71A246), Color(0xFF5D8A38)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initial,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'MESSENGER',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF15803D),
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                '• À l\'instant',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            cleanName.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF71A246), Color(0xFF5D8A38)],
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const Text(
                        'Répondre',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    _activeBannerEntry = entry;
    overlay.insert(entry);

    Future.delayed(const Duration(seconds: 5), () {
      if (_activeBannerEntry == entry) {
        entry.remove();
        _activeBannerEntry = null;
      }
    });
  }

  /// Helper for new message notification
  static Future<void> showMessageNotification({
    int? senderId,
    required String senderName,
    required String message,
    String? payload,
  }) async {
    final token = StorageService.getToken();
    final currentUser = StorageService.getUser();
    if (token == null || token.isEmpty || currentUser == null || currentUser.id == null) {
      return;
    }
    if (senderId != null && activeOpenChatUserId == senderId) {
      return;
    }
    showMessengerInAppBanner(
      senderId: senderId,
      senderName: senderName,
      message: message,
    );
    final notifId = senderId ?? (DateTime.now().millisecondsSinceEpoch % 1000000);
    final effectivePayload = (payload != null && payload.trim().startsWith('{'))
        ? payload
        : _buildScopedPayload(routeType: 'message', senderId: senderId);
    await showNotification(
      id: notifId,
      title: senderName,
      body: message,
      payload: effectivePayload,
    );
  }

  /// Helper for new actualité notification
  static Future<void> showActualiteNotification({
    required String titre,
    required String resume,
    String? payload,
  }) async {
    final token = StorageService.getToken();
    final currentUser = StorageService.getUser();
    if (token == null || token.isEmpty || currentUser == null || currentUser.id == null) {
      return;
    }
    await showNotification(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: '📰 Nouvelle actualité Apothicare',
      body: titre,
      payload: (payload != null && payload.trim().startsWith('{'))
          ? payload
          : _buildScopedPayload(routeType: 'actualite'),
    );
  }

  // Section
  static Future<void> showDispensationNotification({
    required String patientName,
    required String medicament,
    String? payload,
  }) async {
    final token = StorageService.getToken();
    final currentUser = StorageService.getUser();
    if (token == null || token.isEmpty || currentUser == null || currentUser.id == null) {
      return;
    }
    await showNotification(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: '💊 Nouvelle dispensation enregistrée',
      body: '$patientName : $medicament',
      payload: (payload != null && payload.trim().startsWith('{'))
          ? payload
          : _buildScopedPayload(routeType: 'dispensation'),
    );
  }

  /// Helper for medication reminder notification (localized FR/AR + Apothicare alarm sound)
  static Future<void> showRappelMedicamentNotification({
    required String medicament,
    required String posologie,
    String? payload,
  }) async {
    final token = StorageService.getToken();
    final currentUser = StorageService.getUser();
    if (token == null || token.isEmpty || currentUser == null || currentUser.id == null) {
      return;
    }
    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    await TreatmentAlarmService.showTestAlarm(
      item: {
        'produit': medicament,
        'posologie': posologie,
      },
      timeStr: timeStr,
    );
  }

  /// Helper for app update system notification
  static Future<void> showAppUpdateNotification({
    required String storeVersion,
    String? storeUrl,
    String? releaseNotes,
  }) async {
    final cleanNotes = (releaseNotes ?? '').trim();
    final body = cleanNotes.isNotEmpty
        ? 'Version $storeVersion disponible : $cleanNotes'
        : 'La version $storeVersion est disponible. Appuyez pour mettre à jour l\'application.';
    await showNotification(
      id: 777001,
      title: '🚀 Mise à jour Apothicare disponible',
      body: body,
      payload: 'app_update|${(storeUrl ?? '').trim()}',
    );
  }

  /// Helper for routing payload
  static Future<void> _handlePayloadNavigation(String payload) async {
    if (payload.startsWith('app_update')) {
      final parts = payload.split('|');
      final customUrl = parts.length > 1 ? parts.sublist(1).join('|').trim() : '';
      final targetUrl = customUrl.isNotEmpty
          ? customUrl
          : (Platform.isIOS ? _defaultIosStoreUrl : _defaultAndroidStoreUrl);
      try {
        final uri = Uri.parse(targetUrl);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } catch (_) {}
      return;
    }

    final parsed = _parsePayload(payload);
    if (parsed == null || !_isRecipientAuthorizedForPayload(parsed)) {
      clearPendingNavigation();
      final token = StorageService.getToken();
      if (token == null || token.isEmpty) {
        try {
          await _notificationsPlugin.cancelAll();
        } catch (_) {}
      }
      debugPrint('[NotificationService] Navigation blocked: user logged out or account/role/name mismatch.');
      return;
    }

    final currentRoute = AppRoutes.stackObserver.currentRouteName;
    if (currentRoute == null ||
        currentRoute == AppRoutes.initial ||
        currentRoute == AppRoutes.splash) {
      // Wait until SplashScreen resolves auth and lands on HomeScreen
      _pendingLaunchPayload = payload;
      return;
    }

    if (currentRoute == AppRoutes.signIn || currentRoute == AppRoutes.signUp) {
      clearPendingNavigation();
      return;
    }

    final nav = navigatorKey?.currentState;
    if (nav == null) return;

    final routeType = (parsed['routeType'] ?? parsed['type'] ?? '').toString();
    if (_isMessageRouteType(routeType)) {
      final senderId = _parseInt(parsed['senderId']);
      pendingOpenChatUserId = senderId;
      nav.pushNamed('/messagerie', arguments: {
        if (senderId != null) 'userId': senderId,
      });
    } else if (routeType.contains('actualite')) {
      nav.pushNamed('/actualites');
    } else if (routeType.contains('observance') ||
        routeType.contains('dispensation') ||
        routeType.contains('rappel_medicament')) {
      final prod = (parsed['produit'] ?? '').toString().trim();
      if (routeType.contains('rappel_medicament') && prod.isNotEmpty) {
        TreatmentAlarmService.openInAppFullScreenAlarm(
          produit: prod,
          posologie: (parsed['posologie'] ?? '').toString(),
          timeStr: (parsed['time'] ?? '').toString(),
          remainingDays: int.tryParse(parsed['remaining']?.toString() ?? ''),
        );
      } else {
        nav.pushNamed('/observance');
      }
    } else if (routeType.contains('garde')) {
      nav.pushNamed('/gardes-map');
    }
  }

  /// Handle tap on system notification
  static void _onNotificationTapped(NotificationResponse response) {
    if (response.actionId == TreatmentAlarmService.actionSnooze10 ||
        response.actionId == TreatmentAlarmService.actionMarkTaken) {
      TreatmentAlarmService.handleNotificationAction(response);
      return;
    }
    final payload = response.payload;
    if (payload == null) return;
    _handlePayloadNavigation(payload);
  }

  /// Cancel all notifications
  static Future<void> cancelAll() async {
    await TreatmentAlarmService.cancelAllTreatmentAlarms();
    await _notificationsPlugin.cancelAll();
  }
}
