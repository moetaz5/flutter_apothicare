import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/websocket_service.dart';
import '../../../core/storage/storage_service.dart';
import '../../../core/utils/app_toast.dart';
import '../models/call_model.dart';
import '../services/call_api_service.dart';
import '../services/call_notification_service.dart';
import '../services/livekit_service.dart';

class CallProvider extends ChangeNotifier with WidgetsBindingObserver {
  static final CallProvider instance = CallProvider._internal();
  CallProvider._internal();

  static const MethodChannel _callAudioChannel =
      MethodChannel('apothicare/call_audio');

  final CallApiService _api = CallApiService();
  final LiveKitService _livekit = LiveKitService();
  final WebSocketService _ws = WebSocketService();

  void Function(Map<String, dynamic>)? _wsListener;
  StreamSubscription<CallEvent?>? _callKitSub;
  VoidCallback? _openCallScreenCallback;

  LiveKitCallState _state = LiveKitCallState.idle;
  String? _activeCallId;
  String? _roomName;
  String _peerName = '';
  String? _peerAvatar;
  int? _peerId;
  bool _isVideo = false;
  bool _isIncoming = false;
  bool _isGroup = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isCameraEnabled = false;
  bool _isFrontCamera = true;
  bool _isMinimized = false;
  bool _isCallScreenOpen = false;
  bool _initialized = false;
  bool _isCleaningUp = false;
  bool _didProactivelyRequestPerms = false;
  bool _didPromptFullScreen = false;

  CallRecordModel? _currentCall;
  Duration _callDuration = Duration.zero;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;
  Timer? _activeCallPollTimer;
  Timer? _idlePollTimer;
  Timer? _connectingWarnTimer;
  Timer? _connectingFailTimer;
  String? _networkWarning;
  bool _isSlowConnection = false;
  bool _idlePollInFlight = false;
  bool _activePollInFlight = false;

  final Set<String> _recentlyEndedCallIds = <String>{};
  final Set<String> _ignoringCallKitEndIds = <String>{};
  final Set<String> _inFlightAcceptCallIds = <String>{};

  Future<void> _dismissCallKitSilently(String callId) async {
    if (callId.isEmpty) return;
    _ignoringCallKitEndIds.add(callId);
    await CallNotificationService.dismissCall(callId);
    Future.delayed(const Duration(seconds: 2), () {
      _ignoringCallKitEndIds.remove(callId);
    });
  }

  void registerCallScreenOpener(VoidCallback opener) {
    _openCallScreenCallback = opener;
  }

  // Getters
  LiveKitCallState get state => _state;
  String? get activeCallId => _activeCallId;
  String? get roomName => _roomName;
  int? get peerId => _peerId;
  String get peerName => _peerName;
  String? get peerAvatar => _peerAvatar;
  bool get isVideo => _isVideo;
  bool get isIncoming => _isIncoming;
  bool get isGroup => _isGroup;
  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isCameraEnabled => _isCameraEnabled;
  bool get isFrontCamera => _isFrontCamera;
  bool get isMinimized => _isMinimized;
  bool get isCallScreenOpen => _isCallScreenOpen;
  bool get isInCall => _state != LiveKitCallState.idle;
  bool get isAcceptingCall => _inFlightAcceptCallIds.isNotEmpty;
  String? get networkWarning => _networkWarning;
  bool get isSlowConnection => _isSlowConnection;
  Duration get callDuration => _callDuration;
  CallRecordModel? get currentCall => _currentCall;

  Room? get room => _livekit.room;
  LocalParticipant? get localParticipant => _livekit.localParticipant;
  List<RemoteParticipant> get remoteParticipants => _livekit.remoteParticipants;
  VideoTrack? get localVideoTrack => _livekit.localVideoTrack;
  VideoTrack? videoTrackFor(Participant p) => _livekit.videoTrackForParticipant(p);
  bool isParticipantMuted(Participant p) => _livekit.isParticipantMicMuted(p);

  bool get _isPatientOrGuest {
    final user = StorageService.getUser();
    if (user == null) return false;
    return user.isPatient || user.idRole == AppConstants.rolePatient;
  }

  String get formattedDuration {
    final mins = _callDuration.inMinutes.toString().padLeft(2, '0');
    final secs = (_callDuration.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String get statusLabel {
    switch (_state) {
      case LiveKitCallState.outgoingRinging:
        return 'Appel en cours...';
      case LiveKitCallState.incomingRinging:
        return _isVideo ? 'Appel vidéo entrant...' : 'Appel audio entrant...';
      case LiveKitCallState.connecting:
        return 'Connexion...';
      case LiveKitCallState.reconnecting:
        return 'Reconnexion en cours...';
      case LiveKitCallState.connected:
        return formattedDuration;
      case LiveKitCallState.idle:
        return '';
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    WidgetsBinding.instance.addObserver(this);
    _ws.connect();
    _wsListener = _onWebSocketEvent;
    _ws.addListener(_wsListener!);

    _callKitSub = FlutterCallkitIncoming.onEvent.listen(_onCallKitEvent);

    await syncVoipTokenIfAvailable();
    unawaited(checkPendingIncomingOrAcceptedCall());
    if (StorageService.getToken()?.isNotEmpty == true) {
      _startIdlePoll();
    }
  }

  bool _voipSyncInFlight = false;
  String? _lastSyncedVoipKey;

  Future<void> syncVoipTokenIfAvailable({bool force = false}) async {
    if (kIsWeb || !Platform.isIOS) return;
    if (_voipSyncInFlight) return;
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;

    _voipSyncInFlight = true;
    try {
      const delays = [0, 2, 4, 8];
      for (final delaySec in delays) {
        if (delaySec > 0) {
          await Future.delayed(Duration(seconds: delaySec));
        }
        final currentAuth = StorageService.getToken();
        if (currentAuth == null || currentAuth.isEmpty) return;
        try {
          final voipToken = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
          if (voipToken == null || voipToken.trim().isEmpty) continue;

          final trimmed = voipToken.trim();
          final key = '${currentAuth.hashCode}:$trimmed';
          if (!force && _lastSyncedVoipKey == key) return;

          await _api.registerVoipToken(trimmed);
          _lastSyncedVoipKey = key;
          debugPrint('[VoIP Sync] iOS VoIP token registered on server');
          return;
        } catch (e) {
          debugPrint('[VoIP Sync] attempt failed: $e');
        }
      }
    } finally {
      _voipSyncInFlight = false;
    }
  }

  Future<void> onLogin() async {
    _ws.connect();
    _ws.authenticateWithCurrentToken();
    unawaited(NotificationService.syncFcmToken(ApiClient(), force: true));
    unawaited(syncVoipTokenIfAvailable(force: true));
    await checkPendingIncomingOrAcceptedCall();
    _startIdlePoll();
    unawaited(ensureCallPermissionsReady(promptFullScreenIfMissing: true));
  }

  Future<void> onLogout() async {
    _stopIdlePoll();
    if (_state != LiveKitCallState.idle) {
      await hangup(notifyServer: true);
    }
    await CallNotificationService.dismissAllCalls();
    if (!kIsWeb && Platform.isIOS) {
      try {
        await _api.registerVoipToken('');
      } catch (_) {}
    }
    _didProactivelyRequestPerms = false;
    _didPromptFullScreen = false;
    _didPromptBattery = false;
    _ws.disconnect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      // En arrière-plan, FCM / PushKit prennent le relais : inutile de poller en boucle
      _stopIdlePoll();
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;
    // Garantit que le serveur possède toujours le jeton FCM & VoIP actuel (appels app fermée)
    unawaited(NotificationService.syncFcmToken(ApiClient()));
    unawaited(syncVoipTokenIfAvailable());
    _ws.connect();
    _startIdlePoll();
    if (_state == LiveKitCallState.idle) {
      unawaited(checkPendingIncomingOrAcceptedCall());
    }
  }

  Future<void> ensureCallPermissionsReady({
    bool promptFullScreenIfMissing = false,
    BuildContext? context,
  }) async {
    if (kIsWeb || _isPatientOrGuest) return;
    final user = StorageService.getUser();
    if (user == null || (user.id ?? 0) <= 0) return;

    try {
      if (!_didProactivelyRequestPerms) {
        _didProactivelyRequestPerms = true;
        if (Platform.isIOS) {
          // iOS : demander Notifications, Microphone et Caméra pour les appels entrants/vidéo
          await NotificationService.requestPermissions();
          if (!(await Permission.microphone.status.isGranted)) {
            await Permission.microphone.request();
          }
          if (!(await Permission.camera.status.isGranted)) {
            await Permission.camera.request();
          }
          // Après l'octroi des notifications sur iOS, resynchroniser FCM et VoIP
          unawaited(NotificationService.syncFcmToken(ApiClient(), force: true));
          unawaited(syncVoipTokenIfAvailable(force: true));

          final notifDenied = await Permission.notification.isPermanentlyDenied;
          final micDenied = await Permission.microphone.isPermanentlyDenied;
          if ((notifDenied || micDenied) &&
              promptFullScreenIfMissing &&
              context != null &&
              context.mounted) {
            await _showIosCallPermissionsDialog(context);
          }
        } else {
          if (!(await Permission.microphone.status.isGranted)) {
            await Permission.microphone.request();
          }
          if (Platform.isAndroid &&
              !(await Permission.notification.status.isGranted)) {
            await Permission.notification.request();
          }
        }
      }
      if (Platform.isAndroid &&
          promptFullScreenIfMissing &&
          !_didPromptFullScreen) {
        final canFull = await FlutterCallkitIncoming.canUseFullScreenIntent();
        if (!canFull) {
          _didPromptFullScreen = true;
          if (context != null && context.mounted) {
            await _showLockScreenPermissionDialog(context);
          } else {
            unawaited(FlutterCallkitIncoming.requestFullIntentPermission());
          }
        }
      }
      if (Platform.isAndroid && promptFullScreenIfMissing && !_didPromptBattery) {
        _didPromptBattery = true;
        final batteryOk = await Permission.ignoreBatteryOptimizations.isGranted;
        if (!batteryOk && context != null && context.mounted) {
          await _showBatteryOptimizationDialog(context);
        }
      }
    } catch (_) {}
  }

  bool _didPromptBattery = false;

  Future<void> _showIosCallPermissionsDialog(BuildContext context) async {
    if (!context.mounted) return;
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Autorisations pour les appels'),
        content: const Text(
          'Pour recevoir les appels Apothicare lorsque vous quittez l\'application '
          'ou que l\'iPhone est verrouillé, activez les Notifications, le Microphone '
          'et la Caméra dans les Réglages de votre iPhone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Plus tard'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ouvrir Réglages'),
          ),
        ],
      ),
    );
    if (shouldOpen == true) {
      unawaited(openAppSettings());
    }
  }

  Future<void> _showBatteryOptimizationDialog(BuildContext context) async {
    if (!context.mounted) return;
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Recevoir les appels app fermée'),
        content: const Text(
          'Pour que les appels Apothicare sonnent même lorsque l\'application '
          'est fermée ou le téléphone verrouillé, autorisez Apothicare à '
          'fonctionner sans restriction de batterie.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Plus tard'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Autoriser'),
          ),
        ],
      ),
    );
    if (shouldOpen == true) {
      try {
        await Permission.ignoreBatteryOptimizations.request();
      } catch (_) {}
    }
  }

  Future<void> _showLockScreenPermissionDialog(BuildContext context) async {
    if (!context.mounted) return;
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Appels sur écran verrouillé'),
        content: const Text(
          'Pour afficher et accepter les appels entrants sans déverrouiller '
          'le téléphone (ou lorsque l\'application est fermée), activez '
          '« Notifications en plein écran » pour Apothicare.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Plus tard'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Autoriser'),
          ),
        ],
      ),
    );
    if (shouldOpen == true) {
      unawaited(FlutterCallkitIncoming.requestFullIntentPermission());
    }
  }

  Future<({bool granted, bool effectiveVideo})> _ensureMediaPermissions({
    required bool needVideo,
    bool forIncomingAccept = false,
  }) async {
    if (kIsWeb) return (granted: true, effectiveVideo: needVideo);

    var micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      micStatus = await Permission.microphone.request();
    }
    if (!micStatus.isGranted) {
      if (micStatus.isPermanentlyDenied) {
        AppToast.showError(
          'Permission microphone refusée. Activez-la dans les paramètres.',
        );
        unawaited(openAppSettings());
      } else {
        AppToast.showError('Le microphone est nécessaire pour passer un appel.');
      }
      return (granted: false, effectiveVideo: false);
    }

    var effectiveVideo = needVideo;
    if (needVideo) {
      var camStatus = await Permission.camera.status;
      if (!camStatus.isGranted) {
        camStatus = await Permission.camera.request();
      }
      if (!camStatus.isGranted) {
        if (forIncomingAccept) {
          effectiveVideo = false;
          AppToast.showInfo(
            'Caméra refusée : appel accepté en mode audio uniquement.',
          );
        } else {
          if (camStatus.isPermanentlyDenied) {
            AppToast.showError(
              'Permission caméra refusée. Activez-la dans les paramètres.',
            );
            unawaited(openAppSettings());
          } else {
            AppToast.showError('La caméra est nécessaire pour un appel vidéo.');
          }
          return (granted: false, effectiveVideo: false);
        }
      }
    }

    return (granted: true, effectiveVideo: effectiveVideo);
  }

  Future<bool> hasPendingAcceptedCallKitCall() async {
    try {
      final activeCallKit = await CallNotificationService.activeCalls();
      return activeCallKit.any((c) => c.isAccepted);
    } catch (_) {
      return false;
    }
  }

  Future<void> checkPendingIncomingOrAcceptedCall() async {
    if (_state != LiveKitCallState.idle || _inFlightAcceptCallIds.isNotEmpty) {
      return;
    }
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;

    try {
      final activeCallKit = await CallNotificationService.activeCalls();
      if (activeCallKit.isNotEmpty) {
        final call = activeCallKit.first;
        final extra = Map<String, dynamic>.from(call.extra ?? {});
        if (call.isAccepted) {
          await _waitForNavigatorAndAccept(call, extra);
          return;
        }
      }
    } catch (_) {}

    // Vérifier aussi via /api/calls/active s'il y a un appel entrant actif
    await _pollIdleOnce();
  }

  Future<void> _waitForNavigatorAndAccept(
    CallKitParams call,
    Map<String, dynamic> extra,
  ) async {
    for (int i = 0; i < 15; i++) {
      if (AppToast.navigatorKey.currentState != null) break;
      await Future.delayed(const Duration(milliseconds: 200));
    }
    await _acceptFromCallKitParams(call, extra);
  }

  // ───────────────────────────────
  // 1. OUTGOING CALL (1-TO-1 & GROUP)
  // ───────────────────────────────
  Future<void> startOutgoingCall({
    required int peerId,
    required String peerName,
    String? peerAvatar,
    required bool isVideo,
  }) async {
    await startGroupCall(
      participantIds: [peerId],
      displayTitle: peerName,
      peerAvatar: peerAvatar,
      isVideo: isVideo,
    );
  }

  Future<void> startGroupCall({
    required List<int> participantIds,
    required String displayTitle,
    String? peerAvatar,
    required bool isVideo,
  }) async {
    if (_state != LiveKitCallState.idle) {
      openCallScreen();
      return;
    }
    // Verrou synchrone : empêche un double appui de créer deux appels simultanés
    if (_isStartingCall) return;
    _isStartingCall = true;
    try {
      await _startGroupCallInternal(
        participantIds: participantIds,
        displayTitle: displayTitle,
        peerAvatar: peerAvatar,
        isVideo: isVideo,
      );
    } finally {
      _isStartingCall = false;
    }
  }

  bool _isStartingCall = false;

  Future<void> _startGroupCallInternal({
    required List<int> participantIds,
    required String displayTitle,
    String? peerAvatar,
    required bool isVideo,
  }) async {
    final currentUser = StorageService.getUser();
    if (currentUser?.id == null) {
      AppToast.showError('Session expirée. Veuillez vous reconnecter.');
      return;
    }

    final uniqueIds = participantIds
        .where((id) => id > 0 && id != currentUser!.id)
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) {
      AppToast.showError('Veuillez sélectionner au moins un correspondant.');
      return;
    }

    final perms = await _ensureMediaPermissions(needVideo: isVideo);
    if (!perms.granted) return;

    unawaited(_setLockScreenCallMode(true));
    _resetVariables();

    _isIncoming = false;
    _isGroup = uniqueIds.length > 1;
    _peerId = uniqueIds.length == 1 ? uniqueIds.first : null;
    _peerName = displayTitle;
    _peerAvatar = CallNotificationService.resolveAvatarUrl(peerAvatar);
    _isVideo = perms.effectiveVideo;
    _isCameraEnabled = perms.effectiveVideo;
    _isFrontCamera = true;
    _isSpeakerOn = perms.effectiveVideo;
    _isMuted = false;
    _state = LiveKitCallState.outgoingRinging;
    notifyListeners();
    openCallScreen();
    unawaited(_startOutgoingRingback());

    try {
      final creds = await _api.initiateCall(
        participantIds: uniqueIds,
        isVideo: _isVideo,
      );

      if (_state == LiveKitCallState.idle) {
        if (creds.call != null) {
          unawaited(_api.cancelCall(creds.call!.id).catchError((_) {}));
        }
        return;
      }

      _currentCall = creds.call;
      _activeCallId = creds.call?.id;
      _roomName = creds.roomName;

      _startRingTimeout();
      _startActiveCallPoll();
      await _connectRoomWithCredentials(creds);
      if (_state == LiveKitCallState.idle) return;
    } catch (e, st) {
      debugPrint('[CallProvider] startGroupCall error: $e\n$st');
      await _stopCallTones();
      String message = 'Impossible de lancer l\'appel.';
      if (e is DioException && e.response?.data is Map) {
        final serverMsg = (e.response!.data as Map)['message']?.toString();
        if (serverMsg != null && serverMsg.trim().isNotEmpty) {
          message = serverMsg;
        }
      }
      AppToast.showError(message);
      await _cleanupLocalCall(popScreen: true);
    }
  }

  // ───────────────────────────────
  // 2. INCOMING CALL (PUSH / WS / POLL)
  // ───────────────────────────────
  static bool isLiveKitInvite(Map<String, dynamic> data) {
    return (data['engine']?.toString() ?? '') == 'livekit';
  }

  static Future<void> showIncomingCallFromPush(Map<String, dynamic> data) async {
    // Sur iOS, si le serveur a déjà envoyé le push PushKit VoIP, AppDelegate
    // affiche déjà l'écran CallKit natif : éviter un doublon.
    if (!kIsWeb && Platform.isIOS && data['voipSent']?.toString() == '1') {
      return;
    }
    await CallNotificationService.showIncomingCall(data);
  }

  Future<void> onForegroundCallInvitePush(Map<String, dynamic> data) async {
    final callId = (data['callId'] ?? data['id'] ?? '').toString().trim();
    if (callId.isEmpty || _recentlyEndedCallIds.contains(callId)) return;
    if (_state != LiveKitCallState.idle) return;

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle == AppLifecycleState.resumed) {
      final callerId = int.tryParse(
            (data['callerId'] ?? data['id_sender'] ?? '').toString(),
          ) ??
          0;
      _resetVariables();
      _activeCallId = callId;
      _peerId = callerId > 0 ? callerId : null;
      _peerName =
          (data['callerName'] ?? data['nameCaller'] ?? 'ApothiCare').toString();
      _peerAvatar =
          CallNotificationService.resolveAvatarUrl(data['callerAvatar']?.toString());
      _isVideo = (data['callType']?.toString() == 'video');
      _isCameraEnabled = _isVideo;
      _isFrontCamera = true;
      _isSpeakerOn = _isVideo;
      _isIncoming = true;
      _isGroup = data['isGroup']?.toString() == '1';
      _state = LiveKitCallState.incomingRinging;
      notifyListeners();
      openCallScreen();
      unawaited(_startIncomingRingtone());
      _startActiveCallPoll();
      return;
    }

    await CallNotificationService.showIncomingCall(data);
  }

  static Future<void> handleRemoteCallCancelFromPush(
    Map<String, dynamic> data,
  ) async {
    final callId = (data['callId'] ?? data['id'] ?? '').toString().trim();
    if (callId.isNotEmpty) {
      instance._recentlyEndedCallIds.add(callId);
      await instance._dismissCallKitSilently(callId);
    }
    if (instance._state == LiveKitCallState.idle) {
      await CallNotificationService.dismissAllCalls();
    } else if (instance._activeCallId == callId || callId.isEmpty) {
      await instance._cleanupLocalCall(popScreen: true);
    }
  }

  void _presentForegroundIncomingCall(CallRecordModel call) {
    if (_state != LiveKitCallState.idle ||
        _recentlyEndedCallIds.contains(call.id)) {
      return;
    }

    final currentUserId = StorageService.getUser()?.id ?? 0;
    final caller = call.caller;
    final others =
        call.participants.where((p) => p.userId != currentUserId).toList();

    _resetVariables();
    _currentCall = call;
    _activeCallId = call.id;
    _roomName = call.roomName;
    _isIncoming = true;
    _isGroup = call.isGroup || others.length > 1;
    _peerId = caller?.userId ?? (others.isNotEmpty ? others.first.userId : null);
    _peerName = caller?.nom ??
        (others.isNotEmpty ? others.first.nom : 'ApothiCare');
    _peerAvatar = CallNotificationService.resolveAvatarUrl(caller?.photoProfil);
    _isVideo = call.isVideo;
    _isCameraEnabled = call.isVideo;
    _isFrontCamera = true;
    _isSpeakerOn = call.isVideo;
    _state = LiveKitCallState.incomingRinging;

    notifyListeners();
    openCallScreen();
    unawaited(_startIncomingRingtone());
    _startActiveCallPoll();
  }

  Future<void> acceptCurrentIncomingCall() async {
    final callId = _activeCallId;
    if (callId == null || callId.isEmpty) return;

    await _acceptByCallId(
      callId: callId,
      peerId: _peerId,
      peerName: _peerName,
      peerAvatar: _peerAvatar,
      isVideoRequested: _isVideo,
      isGroup: _isGroup,
    );
  }

  Future<void> declineCurrentIncomingCall() async {
    final callId = _activeCallId;
    if (callId == null || callId.isEmpty) {
      await _cleanupLocalCall(popScreen: true);
      return;
    }
    await _declineIncomingCall(callId);
  }

  Future<void> _acceptFromCallKitParams(
    CallKitParams call,
    Map<String, dynamic> extra,
  ) async {
    final callId = (extra['callId'] ?? call.id).toString().trim();
    if (callId.isEmpty ||
        _recentlyEndedCallIds.contains(callId) ||
        _inFlightAcceptCallIds.contains(callId)) {
      return;
    }

    if (_activeCallId == callId &&
        (_state == LiveKitCallState.connecting ||
            _state == LiveKitCallState.connected ||
            _state == LiveKitCallState.reconnecting)) {
      openCallScreen();
      return;
    }

    final callerId = int.tryParse(
          (extra['callerId'] ?? extra['id_sender'] ?? '').toString(),
        ) ??
        _peerId;
    final callerName =
        (extra['callerName'] ?? call.nameCaller ?? 'ApothiCare').toString();
    final avatar = extra['callerAvatar']?.toString();
    final isVideoRequested =
        (extra['callType']?.toString() == 'video') || call.type == 1;
    final isGroup = extra['isGroup']?.toString() == '1' ||
        extra['isGroup'] == true;

    await _acceptByCallId(
      callId: callId,
      peerId: callerId,
      peerName: callerName,
      peerAvatar: avatar,
      isVideoRequested: isVideoRequested,
      isGroup: isGroup,
    );
  }

  Future<void> _acceptByCallId({
    required String callId,
    required int? peerId,
    required String peerName,
    required String? peerAvatar,
    required bool isVideoRequested,
    required bool isGroup,
  }) async {
    if (_inFlightAcceptCallIds.contains(callId)) return;
    _inFlightAcceptCallIds.add(callId);
    try {
      final perms = await _ensureMediaPermissions(
        needVideo: isVideoRequested,
        forIncomingAccept: true,
      );
      if (!perms.granted) {
        await _declineIncomingCall(callId);
        return;
      }

      unawaited(_setLockScreenCallMode(true));
      await _stopCallTones();
      await _dismissCallKitSilently(callId);

      _resetVariables();
      _activeCallId = callId;
      _peerId = peerId;
      _peerName = peerName;
      _peerAvatar = CallNotificationService.resolveAvatarUrl(peerAvatar);
      _isVideo = perms.effectiveVideo;
      _isCameraEnabled = perms.effectiveVideo;
      _isFrontCamera = true;
      _isSpeakerOn = perms.effectiveVideo;
      _isMuted = false;
      _isIncoming = true;
      _isGroup = isGroup;
      _state = LiveKitCallState.connecting;
      _startConnectingWatchdog();
      notifyListeners();
      openCallScreen();

      try {
        debugPrint('[CallProvider] Accepting callId=$callId');
        var creds = await _api.acceptCall(callId);
        if (_state == LiveKitCallState.idle) return;

        if (creds.token.isEmpty || creds.livekitUrl.isEmpty) {
          creds = await _api.getJoinToken(callId);
        }
        if (_state == LiveKitCallState.idle) return;

        _currentCall = creds.call ?? _currentCall;
        _roomName = creds.roomName;

        await _connectRoomWithCredentials(creds);
        if (_state == LiveKitCallState.idle) return;
        if (_livekit.remoteParticipants.isNotEmpty) {
          _markCallConnected();
        }
        _startActiveCallPoll();
      } catch (e, st) {
        debugPrint('[CallProvider] _acceptByCallId error: $e\n$st');
        String message = 'Impossible de rejoindre l\'appel.';
        if (e is DioException && e.response?.data is Map) {
          final msg = (e.response!.data as Map)['message']?.toString();
          if (msg != null && msg.isNotEmpty) message = msg;
        }
        AppToast.showError(message);
        await _cleanupLocalCall(popScreen: true);
      }
    } finally {
      _inFlightAcceptCallIds.remove(callId);
    }
  }

  Future<void> _declineIncomingCall(String callId) async {
    if (_activeCallId == callId &&
        (_state == LiveKitCallState.connecting ||
            _state == LiveKitCallState.connected ||
            _state == LiveKitCallState.reconnecting)) {
      debugPrint('[CallProvider] Ignoring late decline for active callId=$callId');
      return;
    }
    _recentlyEndedCallIds.add(callId);
    final isCurrentCall = _activeCallId == callId;
    await _stopCallTones();
    await _dismissCallKitSilently(callId);
    unawaited(_api.rejectCall(callId).catchError((_) {}));
    if (isCurrentCall) {
      await _cleanupLocalCall(popScreen: true);
    }
  }

  Future<void> _connectRoomWithCredentials(LiveKitJoinCredentials creds) async {
    await _livekit.connect(
      url: creds.livekitUrl,
      token: creds.token,
      enableVideo: _isVideo,
      frontCamera: _isFrontCamera,
      onRoomChanged: () {
        if ((_state == LiveKitCallState.outgoingRinging ||
                _state == LiveKitCallState.connecting) &&
            _livekit.remoteParticipants.isNotEmpty) {
          _markCallConnected();
        } else if (_state == LiveKitCallState.connected &&
            !_isGroup &&
            _livekit.remoteParticipants.isEmpty) {
          // Détection quasi-instantanée quand le correspondant raccroche dans LiveKit
          unawaited(_pollActiveCallOnce());
          notifyListeners();
        } else {
          notifyListeners();
        }
      },
      onReconnectingChanged: (reconnecting) {
        if (_state == LiveKitCallState.idle) return;
        _state = reconnecting
            ? LiveKitCallState.reconnecting
            : LiveKitCallState.connected;
        if (reconnecting) {
          _isSlowConnection = true;
          _networkWarning = 'Connexion perdue • Reconnexion en cours...';
        } else {
          _isSlowConnection = false;
          _networkWarning = null;
        }
        notifyListeners();
      },
      onConnectionQualityChanged: (localQ, remoteQ) {
        if (_state == LiveKitCallState.idle ||
            _state == LiveKitCallState.reconnecting) {
          return;
        }
        String? nextWarning;
        bool slow = false;
        if (localQ == ConnectionQuality.lost ||
            localQ == ConnectionQuality.poor) {
          slow = true;
          nextWarning = 'Connexion lente ou instable';
        } else if (remoteQ == ConnectionQuality.lost ||
            remoteQ == ConnectionQuality.poor) {
          slow = true;
          nextWarning = _peerName.isNotEmpty
              ? 'Connexion faible chez $_peerName'
              : 'Connexion faible du correspondant';
        }
        if (nextWarning != _networkWarning || slow != _isSlowConnection) {
          _networkWarning = nextWarning;
          _isSlowConnection = slow;
          notifyListeners();
        }
      },
      onDisconnected: () {
        if (_state != LiveKitCallState.idle && !_isCleaningUp) {
          unawaited(_cleanupLocalCall(popScreen: true));
        }
      },
    );
    await _livekit.setSpeakerphoneOn(_isSpeakerOn);
  }

  void _startConnectingWatchdog() {
    _cancelConnectingWatchdog();
    _connectingWarnTimer = Timer(const Duration(seconds: 5), () {
      if (_state == LiveKitCallState.connecting) {
        _isSlowConnection = true;
        _networkWarning = 'Connexion lente, établissement en cours...';
        notifyListeners();
      }
    });
    _connectingFailTimer = Timer(const Duration(seconds: 20), () {
      if (_state == LiveKitCallState.connecting) {
        AppToast.showError(
          'Connexion réseau trop lente. Vérifiez votre connexion internet.',
        );
        unawaited(hangup(notifyServer: true));
      }
    });
  }

  void _cancelConnectingWatchdog() {
    _connectingWarnTimer?.cancel();
    _connectingWarnTimer = null;
    _connectingFailTimer?.cancel();
    _connectingFailTimer = null;
  }

  Future<void> downgradeToAudioOnly() async {
    if (!_isCameraEnabled) return;
    await toggleCamera();
    AppToast.showInfo('Caméra désactivée pour améliorer la qualité audio.');
  }

  void _markCallConnected() {
    if (_state == LiveKitCallState.idle) return;
    unawaited(_stopCallTones());
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    _cancelConnectingWatchdog();
    _isSlowConnection = false;
    _networkWarning = null;

    if (_state != LiveKitCallState.connected) {
      _state = LiveKitCallState.connected;
      _startDurationTimer();
      _startActiveCallPoll(interval: const Duration(seconds: 5));
      if (_activeCallId != null) {
        unawaited(CallNotificationService.setCallConnected(_activeCallId!));
      }
      notifyListeners();
    }
  }

  // ───────────────────────────────
  // 3. HANGUP & CONTROLS
  // ───────────────────────────────
  Future<void> hangup({bool notifyServer = true}) async {
    if (_isCleaningUp) return;
    final callId = _activeCallId;
    final wasOutgoingRinging = _state == LiveKitCallState.outgoingRinging;

    if (callId != null && callId.isNotEmpty) {
      _recentlyEndedCallIds.add(callId);
      if (_recentlyEndedCallIds.length > 40) {
        _recentlyEndedCallIds.remove(_recentlyEndedCallIds.first);
      }
    }

    await _cleanupLocalCall(popScreen: true);

    if (notifyServer && callId != null && callId.isNotEmpty) {
      unawaited(
        (wasOutgoingRinging
                ? _api.cancelCall(callId)
                : _api.endCall(callId))
            .catchError((_) {}),
      );
    }
  }

  Future<void> toggleMute({bool syncWithCallKit = true}) async {
    _isMuted = !_isMuted;
    await _livekit.setMicrophoneEnabled(!_isMuted);
    if (syncWithCallKit && _activeCallId != null) {
      unawaited(CallNotificationService.setMuted(_activeCallId!, _isMuted));
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    await _livekit.setSpeakerphoneOn(_isSpeakerOn);
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    if (!_isVideo) {
      final perms = await _ensureMediaPermissions(needVideo: true);
      if (!perms.granted || !perms.effectiveVideo) return;
      _isVideo = true;
      _isCameraEnabled = true;
      _isSpeakerOn = true;
      await _livekit.setSpeakerphoneOn(true);
      await _livekit.setCameraEnabled(true, frontCamera: _isFrontCamera);
      notifyListeners();
      return;
    }

    _isCameraEnabled = !_isCameraEnabled;
    await _livekit.setCameraEnabled(_isCameraEnabled, frontCamera: _isFrontCamera);
    notifyListeners();
  }

  Future<void> switchCamera() async {
    if (!_isVideo || !_isCameraEnabled) return;
    _isFrontCamera = !_isFrontCamera;
    await _livekit.switchCamera(frontCamera: _isFrontCamera);
    notifyListeners();
  }

  void setMinimized(bool minimized) {
    _isMinimized = minimized;
    if (minimized && _isCallScreenOpen) {
      final nav = AppToast.navigatorKey.currentState;
      if (nav != null && nav.canPop()) {
        nav.pop();
      }
      _isCallScreenOpen = false;
    } else if (!minimized &&
        !_isCallScreenOpen &&
        _state != LiveKitCallState.idle) {
      openCallScreen();
    }
    notifyListeners();
  }

  void openCallScreen() {
    if (_isCallScreenOpen || _state == LiveKitCallState.idle) return;
    if (AppToast.navigatorKey.currentState == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        openCallScreen();
      });
      return;
    }
    _isMinimized = false;
    _isCallScreenOpen = true;
    notifyListeners();
    _openCallScreenCallback?.call();
  }

  void markCallScreenClosed() {
    _isCallScreenOpen = false;
  }

  Future<List<CallRecordModel>> fetchHistory({
    int limit = 40,
    int offset = 0,
  }) {
    return _api.getHistory(limit: limit, offset: offset);
  }

  // ───────────────────────────────
  // 4. CALLKIT, WS & POLLING SYNC
  // ───────────────────────────────
  Future<void> _onCallKitEvent(CallEvent? event) async {
    if (event == null) return;
    switch (event) {
      case CallEventActionCallAccept(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        await _acceptFromCallKitParams(callKitParams, extra);
      case CallEventActionCallDecline(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        final callId = (extra['callId'] ?? callKitParams.id).toString();
        await _declineIncomingCall(callId);
      case CallEventActionCallEnded(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        final callId = (extra['callId'] ?? callKitParams.id).toString();
        if (_ignoringCallKitEndIds.remove(callId)) return;
        if (_activeCallId == callId && _state != LiveKitCallState.idle) {
          await hangup(notifyServer: true);
        }
      case CallEventActionCallTimeout(:final id):
        if (_activeCallId == id &&
            _state == LiveKitCallState.incomingRinging) {
          await _declineIncomingCall(id);
        }
      case CallEventActionCallToggleMute(:final id, :final isMuted):
        if (_activeCallId == id && _isMuted != isMuted) {
          await toggleMute(syncWithCallKit: false);
        }
      case CallEventActionDidUpdateDevicePushTokenVoip():
        await syncVoipTokenIfAvailable();
      default:
        break;
    }
  }

  void _onPeerAcceptedSignal() {
    if (_state != LiveKitCallState.outgoingRinging) return;
    unawaited(_stopCallTones());
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    if (_livekit.remoteParticipants.isNotEmpty) {
      _markCallConnected();
    } else {
      _state = LiveKitCallState.connecting;
      _startConnectingWatchdog();
      notifyListeners();
    }
  }

  void _onWebSocketEvent(Map<String, dynamic> data) {
    if (data['action']?.toString() != 'livekit_call_event') return;
    final eventName = data['event']?.toString() ?? '';
    final callId = data['callId']?.toString() ?? '';

    if (eventName == 'incoming' && _state == LiveKitCallState.idle) {
      if (callId.isNotEmpty && !_recentlyEndedCallIds.contains(callId)) {
        unawaited(onForegroundCallInvitePush(data));
      } else {
        unawaited(_pollIdleOnce());
      }
      return;
    }

    if (eventName == 'ended') {
      if (callId.isNotEmpty) {
        _recentlyEndedCallIds.add(callId);
        unawaited(_dismissCallKitSilently(callId));
      }
      if (_state == LiveKitCallState.idle) {
        unawaited(CallNotificationService.dismissAllCalls());
        return;
      }
      if (_activeCallId == null || callId != _activeCallId) return;
      final reason = data['reason']?.toString() ?? 'ended';
      if (reason == 'rejected') {
        AppToast.showInfo('$_peerName a refusé l\'appel.');
      }
      unawaited(_cleanupLocalCall(popScreen: true));
      return;
    }

    if (_activeCallId == null || callId != _activeCallId) return;

    if (eventName == 'accepted' &&
        _state == LiveKitCallState.outgoingRinging) {
      _onPeerAcceptedSignal();
      return;
    }
  }

  void _startIdlePoll() {
    _idlePollTimer?.cancel();
    _scheduleNextIdlePoll();
    unawaited(_pollIdleOnce());
  }

  void _scheduleNextIdlePoll() {
    _idlePollTimer?.cancel();
    // Si WebSocket est connecté, le polling HTTP n'est qu'un filet de sécurité (8s)
    final interval = _ws.isConnected
        ? const Duration(seconds: 8)
        : const Duration(seconds: 3);
    _idlePollTimer = Timer(interval, () {
      if (_idlePollTimer == null) return;
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle == AppLifecycleState.resumed || lifecycle == null) {
        unawaited(_pollIdleOnce());
        _scheduleNextIdlePoll();
      }
    });
  }

  void _stopIdlePoll() {
    _idlePollTimer?.cancel();
    _idlePollTimer = null;
  }

  Future<void> _pollIdleOnce() async {
    if (_idlePollInFlight || _state != LiveKitCallState.idle || _isPatientOrGuest) {
      return;
    }
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;

    _idlePollInFlight = true;
    try {
      final calls = await _api.getActiveCalls();
      if (_state != LiveKitCallState.idle || calls.isEmpty) return;

      final currentUserId = StorageService.getUser()?.id ?? 0;
      for (final c in calls) {
        if (_recentlyEndedCallIds.contains(c.id)) continue;
        final isMine = c.participants.any(
          (p) => p.userId == currentUserId && p.status == 'invited',
        );
        if (isMine && (c.status == 'ringing' || c.status == 'initiated')) {
          _presentForegroundIncomingCall(c);
          return;
        }
      }
    } catch (_) {
    } finally {
      _idlePollInFlight = false;
    }
  }

  void _startActiveCallPoll({Duration interval = const Duration(milliseconds: 1500)}) {
    _activeCallPollTimer?.cancel();
    _activeCallPollTimer = Timer.periodic(interval, (_) {
      unawaited(_pollActiveCallOnce());
    });
  }

  Future<void> _pollActiveCallOnce() async {
    final callId = _activeCallId;
    if (_activePollInFlight || callId == null || _state == LiveKitCallState.idle) {
      return;
    }
    _activePollInFlight = true;
    try {
      final details = await _api.getCallDetails(callId);
      if (details == null || _activeCallId != callId) return;
      _currentCall = details;

      if (details.status == 'accepted' || details.status == 'active') {
        if (_state == LiveKitCallState.outgoingRinging) {
          _onPeerAcceptedSignal();
        } else if (_state == LiveKitCallState.connecting &&
            _livekit.remoteParticipants.isNotEmpty) {
          _markCallConnected();
        }
      } else if (details.status == 'ended' ||
          details.status == 'rejected' ||
          details.status == 'cancelled' ||
          details.status == 'missed' ||
          details.status == 'failed') {
        if (details.status == 'rejected') {
          AppToast.showInfo('$_peerName a refusé l\'appel.');
        }
        _recentlyEndedCallIds.add(callId);
        await _cleanupLocalCall(popScreen: true);
      }
    } catch (_) {
    } finally {
      _activePollInFlight = false;
    }
  }

  void _startDurationTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _callDuration += const Duration(seconds: 1);
      notifyListeners();
    });
  }

  void _startRingTimeout() {
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = Timer(const Duration(seconds: 45), () {
      if (_state == LiveKitCallState.outgoingRinging) {
        AppToast.showInfo('$_peerName ne répond pas.');
        unawaited(hangup(notifyServer: true));
      }
    });
  }

  // ───────────────────────────────
  // 5. AUDIO TONES & CLEANUP
  // ───────────────────────────────
  Future<void> _startOutgoingRingback() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _callAudioChannel.invokeMethod('startOutgoingRingback', {
        'speaker': _isSpeakerOn,
      });
    } catch (_) {}
  }

  Future<void> _startIncomingRingtone() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _callAudioChannel.invokeMethod('startIncomingRingtone');
    } catch (_) {}
  }

  Future<void> _stopCallTones() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _callAudioChannel.invokeMethod('stopCallTones');
    } catch (_) {}
  }

  Future<void> _setLockScreenCallMode(bool enabled) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _callAudioChannel.invokeMethod('setLockScreenCallMode', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  void _resetVariables() {
    _callDuration = Duration.zero;
    _isMuted = false;
    _isMinimized = false;
    _currentCall = null;
  }

  Future<void> _cleanupLocalCall({bool popScreen = false}) async {
    if (_isCleaningUp) return;
    _isCleaningUp = true;

    final callId = _activeCallId;
    unawaited(_stopCallTones());
    unawaited(_setLockScreenCallMode(false));

    _durationTimer?.cancel();
    _durationTimer = null;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    _activeCallPollTimer?.cancel();
    _activeCallPollTimer = null;
    _cancelConnectingWatchdog();
    _networkWarning = null;
    _isSlowConnection = false;

    if (callId != null && callId.isNotEmpty) {
      unawaited(_dismissCallKitSilently(callId));
    }

    await _livekit.disconnect();

    final shouldPop = popScreen && _isCallScreenOpen;
    _state = LiveKitCallState.idle;
    _activeCallId = null;
    _roomName = null;
    _peerId = null;
    _peerName = '';
    _peerAvatar = null;
    _currentCall = null;
    _isVideo = false;
    _isGroup = false;
    _isCameraEnabled = false;
    _isMinimized = false;
    _isCallScreenOpen = false;
    _isCleaningUp = false;
    notifyListeners();

    if (shouldPop) {
      final nav = AppToast.navigatorKey.currentState;
      if (nav != null && nav.canPop()) {
        nav.pop();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopIdlePoll();
    _durationTimer?.cancel();
    _ringTimeoutTimer?.cancel();
    _activeCallPollTimer?.cancel();
    _callKitSub?.cancel();
    if (_wsListener != null) {
      _ws.removeListener(_wsListener!);
    }
    super.dispose();
  }
}
