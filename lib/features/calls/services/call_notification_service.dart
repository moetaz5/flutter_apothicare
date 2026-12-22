import 'dart:io';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/storage/storage_service.dart';

class CallNotificationService {
  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// iOS CallKit exige un UUID RFC-4122 valide (sinon `UUID(uuidString:)` échoue
  /// et l'appel est ignoré silencieusement). On mappe les IDs numériques de façon
  /// déterministe (`42` -> `00000000-0000-4000-8000-000000000042`), identique à AppDelegate.swift.
  static String toPlatformCallKitId(String callId) {
    final trimmed = callId.trim();
    if (!Platform.isIOS) return trimmed;
    if (_uuidRegex.hasMatch(trimmed)) return trimmed.toLowerCase();
    final numeric = int.tryParse(trimmed);
    if (numeric != null && numeric >= 0) {
      return '00000000-0000-4000-8000-${numeric.toString().padLeft(12, '0')}';
    }
    return trimmed;
  }
  static String? resolveAvatarUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw == 'null') return null;
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('data:')) return null;
    final base = AppConstants.backBaseUrl.endsWith('/')
        ? AppConstants.backBaseUrl
        : '${AppConstants.backBaseUrl}/';
    if (trimmed.startsWith('uploads/') || trimmed.startsWith('/uploads/')) {
      return '$base${trimmed.startsWith('/') ? trimmed.substring(1) : trimmed}';
    }
    return '${base}uploads/$trimmed';
  }

  static Future<void> showIncomingCall(Map<String, dynamic> data) async {
    final callId = (data['callId'] ?? data['id'] ?? '').toString().trim();
    if (callId.isEmpty) return;

    final callerName =
        (data['callerName'] ?? data['nameCaller'] ?? 'ApothiCare').toString();
    final callerAvatarRaw = (data['callerAvatar'] ?? '').toString();
    final isVideo = (data['callType']?.toString() == 'video') ||
        (data['isVideo']?.toString() == 'true');
    final isGroup = data['isGroup']?.toString() == '1' ||
        data['isGroup'] == true;
    final participantCount =
        int.tryParse(data['participantCount']?.toString() ?? '') ?? 2;

    final displayName = isGroup
        ? '$callerName (+${participantCount - 1})'
        : callerName;

    final extraMap = Map<String, dynamic>.from(data)..['callId'] = callId;
    final authToken = StorageService.getToken();
    if (authToken != null && authToken.isNotEmpty) {
      extraMap['authToken'] = authToken;
    }
    extraMap['apiBaseUrl'] = AppConstants.backBaseUrl;

    final callkitId = toPlatformCallKitId(callId);
    final params = CallKitParams(
      id: callkitId,
      nameCaller: displayName,
      appName: 'ApothiCare',
      avatar: resolveAvatarUrl(callerAvatarRaw),
      handle: isVideo ? 'Appel vidéo Apothicare' : 'Appel audio Apothicare',
      type: isVideo ? 1 : 0,
      duration: 45000,
      extra: extraMap,
      headers: const <String, dynamic>{},
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: true,
        logoUrl: 'assets/images/logo1.png',
        ringtonePath: 'ringtone_default',
        backgroundColor: '#0E2417',
        actionColor: '#16A34A',
        textColor: '#FFFFFF',
        incomingCallNotificationChannelName: 'Appels Apothicare',
        missedCallNotificationChannelName: 'Appels manqués',
        isShowFullLockedScreen: true,
        isFullScreen: false,
        textAccept: 'Répondre',
        textDecline: 'Refuser',
      ),
      ios: IOSParams(
        iconName: 'CallKitLogo',
        handleType: 'generic',
        supportsVideo: true,
        maximumCallGroups: 1,
        maximumCallsPerCallGroup: 1,
        includesCallsInRecents: true,
        configureAudioSession: true,
        audioSessionMode: isVideo ? 'videoChat' : 'voiceChat',
        audioSessionActive: true,
      ),
    );

    await FlutterCallkitIncoming.showCallkitIncoming(params);
  }

  static Future<void> dismissCall(String callId) async {
    if (callId.isEmpty) return;
    try {
      await FlutterCallkitIncoming.endCall(toPlatformCallKitId(callId));
    } catch (_) {}
  }

  static Future<void> dismissAllCalls() async {
    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (_) {}
  }

  static Future<void> setCallConnected(String callId) async {
    if (callId.isEmpty) return;
    try {
      await FlutterCallkitIncoming.setCallConnected(toPlatformCallKitId(callId));
    } catch (_) {}
  }

  static Future<void> setMuted(String callId, bool muted) async {
    if (callId.isEmpty) return;
    try {
      await FlutterCallkitIncoming.muteCall(toPlatformCallKitId(callId), isMuted: muted);
    } catch (_) {}
  }

  static Future<List<CallKitParams>> activeCalls() async {
    try {
      return await FlutterCallkitIncoming.activeCalls();
    } catch (_) {
      return const [];
    }
  }
}
