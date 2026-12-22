import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../features/calls/models/call_model.dart';
import '../../features/calls/presentation/call_screen.dart';
import '../../features/calls/providers/call_provider.dart';
import '../constants/app_constants.dart';
import '../network/api_client.dart';
import '../storage/storage_service.dart';
import '../utils/app_toast.dart';
import 'websocket_service.dart';

enum CallSessionState {
  idle,
  outgoingRinging,
  incomingRinging,
  connecting,
  connected,
}

class CallService extends ChangeNotifier {
  static final CallService instance = CallService._internal();
  CallService._internal();

  static const MethodChannel _callAudioChannel = MethodChannel('apothicare/call_audio');

  Future<void> _startOutgoingRingback({required bool speaker}) async {
    if (kIsWeb) return;
    try {
      await _callAudioChannel.invokeMethod('startOutgoingRingback', {'speaker': speaker});
    } catch (_) {}
  }

  Future<void> _startIncomingRingtoneFallback() async {
    if (kIsWeb) return;
    try {
      await _callAudioChannel.invokeMethod('startIncomingRingtone');
    } catch (_) {}
  }

  Future<void> _stopCallTones() async {
    if (kIsWeb) return;
    try {
      await _callAudioChannel.invokeMethod('stopCallTones');
    } catch (_) {}
  }

  Future<void> _setLockScreenCallMode(bool enabled) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _callAudioChannel.invokeMethod('setLockScreenCallMode', {'enabled': enabled});
    } catch (_) {}
  }

  bool _didProactivelyRequestCallPerms = false;
  bool _didPromptFullScreenIntent = false;

  bool get _isPatientOrGuest {
    final user = StorageService.getUser();
    if (user == null) return true;
    return user.isPatient || user.idRole == 3;
  }

  /// Demande à l'avance (téléphone déverrouillé) les autorisations nécessaires pour recevoir
  /// et accepter un appel sans demander le mot de passe lorsque l'écran est verrouillé.
  Future<void> ensureCallPermissionsReady({
    bool promptFullScreenIfMissing = false,
    BuildContext? context,
  }) async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.instance.ensureCallPermissionsReady(
        promptFullScreenIfMissing: promptFullScreenIfMissing,
        context: context,
      );
      return;
    }
    if (kIsWeb || _isPatientOrGuest) return;
    final user = StorageService.getUser();
    if (user == null || (user.id ?? 0) <= 0) return;

    try {
      if (!_didProactivelyRequestCallPerms) {
        _didProactivelyRequestCallPerms = true;
        if (!(await Permission.microphone.status.isGranted)) {
          await Permission.microphone.request();
        }
        if (Platform.isAndroid && !(await Permission.notification.status.isGranted)) {
          await Permission.notification.request();
        }
      }
      if (Platform.isAndroid && promptFullScreenIfMissing && !_didPromptFullScreenIntent) {
        final canFull = await FlutterCallkitIncoming.canUseFullScreenIntent();
        if (!canFull) {
          _didPromptFullScreenIntent = true;
          if (context != null && context.mounted) {
            await _showLockScreenCallPermissionDialog(context);
          } else {
            unawaited(FlutterCallkitIncoming.requestFullIntentPermission());
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _showLockScreenCallPermissionDialog(BuildContext context) async {
    if (!context.mounted) return;
    final shouldOpen = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Appels sur écran verrouillé'),
        content: const Text(
          'Pour afficher et accepter les appels entrants sans déverrouiller '
          'le téléphone (ou lorsque l\'app est fermée), activez l\'autorisation '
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

  final ApiClient _api = ApiClient();
  final WebSocketService _ws = WebSocketService();

  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final b = bytes.map(hex).join();
    return '${b.substring(0, 8)}-${b.substring(8, 12)}-${b.substring(12, 16)}-${b.substring(16, 20)}-${b.substring(20, 32)}';
  }

  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersInitialized = false;

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;

  CallSessionState _state = CallSessionState.idle;
  String? _activeCallId;
  int? _peerId;
  String _peerName = '';
  String? _peerAvatar;
  bool _isVideo = false;
  bool _isIncoming = false;
  bool _isMuted = false;
  bool _isSpeakerOn = false;
  bool _isCameraEnabled = true;
  bool _isFrontCamera = true;
  bool _peerMuted = false;
  bool _peerCameraEnabled = true;
  bool _isMinimized = false;
  bool _isCallScreenOpen = false;
  bool _initialized = false;
  bool _isCleaningUp = false;
  bool _hasRemoteVideo = false;

  Duration _callDuration = Duration.zero;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;
  Timer? _signalPollTimer;
  Timer? _idleIncomingPollTimer;
  bool _idlePollInFlight = false;
  bool _activePollInFlight = false;
  bool _hasFetchedIceServers = false;
  int _lastSignalId = 0;
  int _lastIdleSignalId = 0;
  final Set<int> _processedSignalIds = {};
  final Set<String> _recentlyEndedCallIds = {};
  final List<RTCIceCandidate> _pendingRemoteIceCandidates = [];
  bool _remoteDescriptionSet = false;
  List<Map<String, dynamic>> _cachedIceServers = [
    {
      'urls': [
        'stun:stun.l.google.com:19302',
        'stun:stun1.l.google.com:19302',
        'stun:stun2.l.google.com:19302',
        'stun:stun3.l.google.com:19302',
      ],
    },
  ];
  StreamSubscription<CallEvent?>? _callKitSub;
  void Function(Map<String, dynamic> data)? _wsListener;

  CallSessionState get state => _state;
  bool get isInCall => _state != CallSessionState.idle;
  String? get activeCallId => _activeCallId;
  int? get peerId => _peerId;
  String get peerName => _peerName;
  String? get peerAvatar => _peerAvatar;
  bool get isVideo => _isVideo;
  bool get isIncoming => _isIncoming;
  bool get isMuted => _isMuted;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isCameraEnabled => _isCameraEnabled;
  bool get isFrontCamera => _isFrontCamera;
  bool get peerMuted => _peerMuted;
  bool get peerCameraEnabled => _peerCameraEnabled;
  bool get isMinimized => _isMinimized;
  bool get isCallScreenOpen => _isCallScreenOpen;
  bool get hasRemoteVideo => _hasRemoteVideo;
  Duration get callDuration => _callDuration;

  String get formattedDuration {
    final mins = _callDuration.inMinutes.toString().padLeft(2, '0');
    final secs = (_callDuration.inSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String get statusLabel {
    switch (_state) {
      case CallSessionState.outgoingRinging:
        return 'Appel en cours…';
      case CallSessionState.incomingRinging:
        return 'Appel entrant…';
      case CallSessionState.connecting:
        return 'Connexion…';
      case CallSessionState.connected:
        return formattedDuration;
      case CallSessionState.idle:
        return '';
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (CallFeatureConfig.useLiveKit) {
      CallProvider.instance.registerCallScreenOpener(_pushLiveKitCallScreen);
      await CallProvider.instance.initialize();
      return;
    }

    _ws.connect();
    _wsListener = _onWebSocketEvent;
    _ws.addListener(_wsListener!);

    _callKitSub = FlutterCallkitIncoming.onEvent.listen(_onCallKitEvent);

    await syncVoipTokenIfAvailable();
    unawaited(checkPendingAcceptedCall());
    if (StorageService.getToken()?.isNotEmpty == true) {
      unawaited(_refreshIceServers(onlyIfMissing: true));
      _startIdleIncomingPoll();
    }
  }

  Future<void> _refreshIceServers({bool onlyIfMissing = false}) async {
    if (onlyIfMissing && _hasFetchedIceServers) return;
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;
    try {
      final resp = await _api.post(
        'call/ice-servers',
        timeout: const Duration(seconds: 5),
      );
      if (resp.data is Map && (resp.data as Map)['iceServers'] is List) {
        _applyIceServersFromResponse((resp.data as Map)['iceServers']);
        _hasFetchedIceServers = true;
      }
    } catch (_) {}
  }

  Future<void> syncVoipTokenIfAvailable() async {
    if (kIsWeb || !Platform.isIOS) return;
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;

    try {
      final voipToken = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
      if (voipToken != null && voipToken.trim().isNotEmpty) {
        await _api.post('call/voip-token', data: {
          'voip_token': voipToken.trim(),
          'platform': 'ios',
        });
      }
    } catch (_) {}
  }

  Future<void> onLogin() async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.instance.onLogin();
      return;
    }
    _ws.connect();
    _ws.authenticateWithCurrentToken();
    await syncVoipTokenIfAvailable();
    await checkPendingAcceptedCall();
    unawaited(_refreshIceServers(onlyIfMissing: false));
    _startIdleIncomingPoll();
    unawaited(ensureCallPermissionsReady(promptFullScreenIfMissing: true));
  }

  Future<void> onLogout() async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.instance.onLogout();
      return;
    }
    _stopIdleIncomingPoll();
    _lastIdleSignalId = 0;
    if (_state != CallSessionState.idle) {
      await hangup(sendSignalToPeer: true);
    }
    try {
      await FlutterCallkitIncoming.endAllCalls();
    } catch (_) {}
    if (!kIsWeb && Platform.isIOS) {
      try {
        await _api.post('call/voip-token', data: {
          'voip_token': '',
          'platform': 'ios',
        });
      } catch (_) {}
    }
    _didProactivelyRequestCallPerms = false;
    _didPromptFullScreenIntent = false;
    _ws.disconnect();
  }

  Future<void> checkPendingAcceptedCall() async {
    if (_state != CallSessionState.idle) return;
    final authToken = StorageService.getToken();
    if (authToken == null || authToken.isEmpty) return;

    try {
      final active = await FlutterCallkitIncoming.activeCalls();
      if (active.isEmpty) return;
      final call = active.first;
      final extra = Map<String, dynamic>.from(call.extra ?? {});
      if (call.isAccepted) {
        await _waitForNavigatorAndAccept(call, extra);
      } else {
        // Call was still ringing in native UI when app opened
        await _handleIncomingCallUiOpened(call, extra);
      }
    } catch (e) {
      debugPrint('[CallService] checkPendingAcceptedCall warning: $e');
    }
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

  Future<void> _handleIncomingCallUiOpened(
    CallKitParams call,
    Map<String, dynamic> extra,
  ) async {
    final callId = (extra['callId'] ?? call.id).toString();
    final callerId = _parseInt(extra['callerId'] ?? extra['id_sender']);
    if (callId.isEmpty || callerId == null || callerId <= 0) return;
    if (_activeCallId == callId && _state != CallSessionState.idle) return;

    _activeCallId = callId;
    _peerId = callerId;
    _peerName = (extra['callerName'] ?? call.nameCaller ?? 'ApothiCare').toString();
    _peerAvatar = _resolveAvatarUrl(extra['callerAvatar']?.toString());
    _isVideo = (extra['callType']?.toString() == 'video') || call.type == 1;
    _isIncoming = true;
    _state = CallSessionState.incomingRinging;
    unawaited(_refreshIceServers(onlyIfMissing: true));
    _startSignalPolling();
    notifyListeners();
  }

  /// Displays native incoming call screen (also safe in FCM background isolate)
  static Future<void> handleForegroundCallInvitePush(Map<String, dynamic> data) async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.instance.onForegroundCallInvitePush(data);
      return;
    }
    await showIncomingCallFromPush(data);
  }

  static Future<void> showIncomingCallFromPush(Map<String, dynamic> data) async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.showIncomingCallFromPush(data);
      return;
    }
    final rawCallId = (data['callId'] ?? data['id'] ?? '').toString().trim();
    final callId = rawCallId.isNotEmpty ? rawCallId : _generateUuidV4();
    final callerName = (data['callerName'] ?? data['nameCaller'] ?? 'ApothiCare').toString();
    final callerAvatarRaw = (data['callerAvatar'] ?? '').toString();
    final isVideo = (data['callType']?.toString() == 'video') ||
        (data['isVideo']?.toString() == 'true');
    final resolvedAvatar = _resolveAvatarUrlStatic(callerAvatarRaw);

    final params = CallKitParams(
      id: callId,
      nameCaller: callerName,
      appName: 'ApothiCare',
      avatar: resolvedAvatar,
      handle: callerName,
      type: isVideo ? 1 : 0,
      duration: 45000,
      extra: Map<String, dynamic>.from(data)..['callId'] = callId,
      android: const AndroidParams(
        isCustomNotification: true,
        isShowLogo: true,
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

  static Future<void> handleRemoteCallCancelFromPush(Map<String, dynamic> data) async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.handleRemoteCallCancelFromPush(data);
      return;
    }
    final callId = (data['callId'] ?? data['id'] ?? '').toString().trim();
    if (callId.isNotEmpty) {
      instance._recentlyEndedCallIds.add(callId);
    }
    unawaited(instance._stopCallTones());
    try {
      if (callId.isNotEmpty) {
        await FlutterCallkitIncoming.endCall(callId);
      } else {
        await FlutterCallkitIncoming.endAllCalls();
      }
    } catch (_) {}

    if (instance._activeCallId == callId || callId.isEmpty) {
      await instance._cleanupLocalCall(popScreen: true);
    }
  }

  Future<({bool granted, bool effectiveVideo})> _ensurePermissions({
    required bool needVideo,
    bool forIncomingAccept = false,
  }) async {
    var micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      if (!forIncomingAccept) {
        micStatus = await Permission.microphone.request();
      }
      if (!micStatus.isGranted) {
        if (!forIncomingAccept) {
          AppToast.showError(
            'Autorisez l\'accès au microphone dans les réglages pour passer un appel.',
          );
          if (micStatus.isPermanentlyDenied) {
            await openAppSettings();
          }
        }
        return (granted: false, effectiveVideo: false);
      }
    }

    bool effectiveVideo = needVideo;
    if (needVideo) {
      var camStatus = await Permission.camera.status;
      if (!camStatus.isGranted) {
        if (!forIncomingAccept) {
          camStatus = await Permission.camera.request();
        }
        if (!camStatus.isGranted) {
          if (forIncomingAccept) {
            // Sur écran verrouillé, continuer en audio sans bloquer l'appel ni demander les paramètres
            effectiveVideo = false;
          } else {
            AppToast.showError(
              'Autorisez l\'accès à la caméra pour passer un appel vidéo.',
            );
            if (camStatus.isPermanentlyDenied) {
              await openAppSettings();
            }
            return (granted: false, effectiveVideo: false);
          }
        }
      }
    }

    if (!kIsWeb && Platform.isAndroid && !forIncomingAccept) {
      try {
        final notifStatus = await Permission.notification.status;
        if (!notifStatus.isGranted) {
          await Permission.notification.request();
        }
        final canFull = await FlutterCallkitIncoming.canUseFullScreenIntent();
        if (!canFull) {
          // Non-blocking prompt for Android 14+ full-screen lockscreen capability
          unawaited(FlutterCallkitIncoming.requestFullIntentPermission());
        }
      } catch (_) {}
    }

    return (granted: true, effectiveVideo: effectiveVideo);
  }

  Future<void> _ensureRenderersInitialized() async {
    if (!_renderersInitialized) {
      await localRenderer.initialize();
      await remoteRenderer.initialize();
      _renderersInitialized = true;
    }
  }

  /// Start a new outgoing Audio or Video call from Messagerie
  Future<void> startOutgoingCall({
    required int peerId,
    required String peerName,
    String? peerAvatar,
    required bool isVideo,
  }) async {
    if (CallFeatureConfig.useLiveKit) {
      await CallProvider.instance.startOutgoingCall(
        peerId: peerId,
        peerName: peerName,
        peerAvatar: peerAvatar,
        isVideo: isVideo,
      );
      return;
    }
    if (_state != CallSessionState.idle) {
      openCallScreen();
      return;
    }

    final currentUser = StorageService.getUser();
    if (currentUser?.id == null || currentUser!.id == peerId) return;

    final permResult = await _ensurePermissions(needVideo: isVideo);
    if (!permResult.granted) return;

    await _ensureRenderersInitialized();

    final callId = _generateUuidV4();
    _resetSessionStateVariables();

    _activeCallId = callId;
    _peerId = peerId;
    _peerName = peerName;
    _peerAvatar = _resolveAvatarUrl(peerAvatar);
    _isVideo = isVideo;
    _isIncoming = false;
    _isMuted = false;
    _isCameraEnabled = isVideo;
    _isFrontCamera = true;
    _isSpeakerOn = isVideo;
    _state = CallSessionState.outgoingRinging;
    _lastSignalId = 0;
    _processedSignalIds.clear();

    notifyListeners();
    openCallScreen();

    try {
      unawaited(_startOutgoingRingback(speaker: _isSpeakerOn));

      await Future.wait([
        _openLocalMedia(video: isVideo),
        _refreshIceServers(onlyIfMissing: true),
      ]);
      await Helper.setSpeakerphoneOn(_isSpeakerOn);

      // Créer le PeerConnection et l'offre SDP avant /call/initiate pour les envoyer en un seul aller-retour
      await _createPeerConnection();
      final offer = await _pc!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': true,
      });
      await _pc!.setLocalDescription(offer);
      final offerMap = {
        'sdp': offer.sdp,
        'type': offer.type,
      };

      final initResp = await _api.post('call/initiate', data: {
        'id_receiver': peerId,
        'call_type': isVideo ? 'video' : 'audio',
        'call_id': callId,
        'offer': offerMap,
      });

      if (initResp.statusCode == 409) {
        AppToast.showInfo('$peerName est déjà en appel.');
        await _cleanupLocalCall(popScreen: true);
        return;
      }

      if (initResp.statusCode != 200 || initResp.data is! Map) {
        AppToast.showError('Impossible de lancer l\'appel.');
        await _cleanupLocalCall(popScreen: true);
        return;
      }

      final respMap = Map<String, dynamic>.from(initResp.data as Map);
      _applyIceServersFromResponse(respMap['iceServers']);
      _hasFetchedIceServers = true;

      if (Platform.isIOS) {
        unawaited(
          FlutterCallkitIncoming.startCall(
            CallKitParams(
              id: callId,
              nameCaller: peerName,
              handle: peerName,
              type: isVideo ? 1 : 0,
              ios: IOSParams(
                supportsVideo: true,
                configureAudioSession: true,
                audioSessionMode: isVideo ? 'videoChat' : 'voiceChat',
                audioSessionActive: true,
              ),
            ),
          ),
        );
      }

      unawaited(_sendSignal('offer', offerMap));

      _startSignalPolling();
      _startRingTimeout();
    } catch (e) {
      debugPrint('[CallService] startOutgoingCall error: $e');
      AppToast.showError('Erreur lors de l\'initialisation de l\'appel.');
      await hangup(sendSignalToPeer: true);
    }
  }

  Future<void> _onCallKitEvent(CallEvent? event) async {
    if (event == null) return;
    switch (event) {
      case CallEventActionCallIncoming(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        await _handleIncomingCallUiOpened(callKitParams, extra);
      case CallEventActionCallAccept(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        await _acceptFromCallKitParams(callKitParams, extra);
      case CallEventActionCallDecline(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        final callId = (extra['callId'] ?? callKitParams.id).toString();
        final callerId = _parseInt(extra['callerId'] ?? extra['id_sender']);
        await _declineIncomingCall(callId, peerId: callerId);
      case CallEventActionCallEnded(:final callKitParams):
        final extra = Map<String, dynamic>.from(callKitParams.extra ?? {});
        final callId = (extra['callId'] ?? callKitParams.id).toString();
        if (_activeCallId == callId && _state != CallSessionState.idle) {
          await hangup(sendSignalToPeer: true);
        }
      case CallEventActionCallTimeout(:final id):
        if (_activeCallId == id && _state == CallSessionState.incomingRinging) {
          await _declineIncomingCall(id, peerId: _peerId, type: 'timeout');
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

  Future<void> _acceptFromCallKitParams(
    CallKitParams call,
    Map<String, dynamic> extra,
  ) async {
    final callId = (extra['callId'] ?? call.id).toString().trim();
    if (callId.isEmpty || _recentlyEndedCallIds.contains(callId)) return;
    if (_activeCallId == callId &&
        (_state == CallSessionState.connecting ||
            _state == CallSessionState.connected)) {
      openCallScreen();
      return;
    }

    final callerId = _parseInt(extra['callerId'] ?? extra['id_sender']) ?? _peerId;
    if (callerId == null || callerId <= 0) return;

    final isVideoRequested = (extra['callType']?.toString() == 'video') || call.type == 1;
    final permResult = await _ensurePermissions(
      needVideo: isVideoRequested,
      forIncomingAccept: true,
    );
    if (!permResult.granted) {
      await _declineIncomingCall(callId, peerId: callerId);
      return;
    }
    final isVideo = permResult.effectiveVideo;

    unawaited(_setLockScreenCallMode(true));
    await _stopCallTones();
    await _ensureRenderersInitialized();
    _resetSessionStateVariables();

    _activeCallId = callId;
    _peerId = callerId;
    _peerName = (extra['callerName'] ?? call.nameCaller ?? 'ApothiCare').toString();
    _peerAvatar = _resolveAvatarUrl(extra['callerAvatar']?.toString());
    _isVideo = isVideo;
    _isIncoming = true;
    _isMuted = false;
    _isCameraEnabled = isVideo;
    _isFrontCamera = true;
    _isSpeakerOn = isVideo;
    _state = CallSessionState.connecting;
    _lastSignalId = 0;
    _processedSignalIds.clear();

    notifyListeners();
    openCallScreen();

    try {
      unawaited(_sendSignal('accept', null));

      await Future.wait([
        _openLocalMedia(video: isVideo),
        _refreshIceServers(onlyIfMissing: true),
      ]);
      await Helper.setSpeakerphoneOn(_isSpeakerOn);

      await _createPeerConnection();
      _startSignalPolling();

      // Récupérer immédiatement les signaux déjà envoyés (invite / offer / ice)
      await _pollSignalsOnce();
    } catch (e) {
      debugPrint('[CallService] acceptIncomingCall error: $e');
      AppToast.showError('Connexion à l\'appel impossible.');
      await hangup(sendSignalToPeer: true);
    }
  }

  Future<void> _declineIncomingCall(
    String callId, {
    int? peerId,
    String type = 'reject',
  }) async {
    if (callId.isNotEmpty) {
      _recentlyEndedCallIds.add(callId);
      if (_recentlyEndedCallIds.length > 30) {
        _recentlyEndedCallIds.remove(_recentlyEndedCallIds.first);
      }
    }
    await _stopCallTones();
    try {
      await _api.post('call/signal', data: {
        'call_id': callId,
        if (peerId != null && peerId > 0) 'to_user': peerId,
        'type': type,
      });
    } catch (_) {}
    try {
      await FlutterCallkitIncoming.endCall(callId);
    } catch (_) {}
    if (_activeCallId == callId || _state == CallSessionState.incomingRinging) {
      await _cleanupLocalCall(popScreen: true);
    }
  }

  Future<void> hangup({bool sendSignalToPeer = true}) async {
    if (_isCleaningUp) return;
    unawaited(_stopCallTones());
    final callId = _activeCallId;
    if (callId != null && callId.isNotEmpty) {
      _recentlyEndedCallIds.add(callId);
      if (_recentlyEndedCallIds.length > 30) {
        _recentlyEndedCallIds.remove(_recentlyEndedCallIds.first);
      }
    }
    final targetPeer = _peerId;
    final currentState = _state;

    if (sendSignalToPeer && callId != null && targetPeer != null) {
      final signalType =
          currentState == CallSessionState.outgoingRinging ? 'cancel' : 'end';
      _ws.send({
        'action': 'call_signal',
        'call_id': callId,
        'to_user': targetPeer,
        'type': signalType,
      });
      unawaited(_postSignalWithRetry(
        callId: callId,
        toUser: targetPeer,
        type: signalType,
      ));
    }

    if (callId != null) {
      try {
        await FlutterCallkitIncoming.endCall(callId);
      } catch (_) {}
    }

    await _cleanupLocalCall(popScreen: true);
  }

  Future<void> _cleanupLocalCall({bool popScreen = false}) async {
    if (_isCleaningUp) return;
    _isCleaningUp = true;
    unawaited(_stopCallTones());
    unawaited(_setLockScreenCallMode(false));

    _durationTimer?.cancel();
    _durationTimer = null;
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;
    _signalPollTimer?.cancel();
    _signalPollTimer = null;

    try {
      _localStream?.getTracks().forEach((t) => t.stop());
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      _remoteStream?.getTracks().forEach((t) => t.stop());
      await _remoteStream?.dispose();
    } catch (_) {}
    _remoteStream = null;

    try {
      await _pc?.close();
    } catch (_) {}
    _pc = null;

    if (_renderersInitialized) {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
    }

    final shouldPop = popScreen && _isCallScreenOpen;
    _resetSessionStateVariables();
    _state = CallSessionState.idle;
    _activeCallId = null;
    _peerId = null;
    _peerName = '';
    _peerAvatar = null;
    _isMinimized = false;
    _isCleaningUp = false;

    notifyListeners();

    if (shouldPop) {
      final nav = AppToast.navigatorKey.currentState;
      if (nav != null && nav.canPop()) {
        nav.pop();
      }
      _isCallScreenOpen = false;
    }
  }

  void _resetSessionStateVariables() {
    _pendingRemoteIceCandidates.clear();
    _remoteDescriptionSet = false;
    _hasRemoteVideo = false;
    _peerMuted = false;
    _peerCameraEnabled = true;
    _callDuration = Duration.zero;
    _isMinimized = false;
  }

  Future<void> _openLocalMedia({required bool video}) async {
    final constraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video
          ? {
              'facingMode': _isFrontCamera ? 'user' : 'environment',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 30},
            }
          : false,
    };
    _localStream = await navigator.mediaDevices.getUserMedia(constraints);
    localRenderer.srcObject = _localStream;
    notifyListeners();
  }

  Future<void> _createPeerConnection() async {
    final config = <String, dynamic>{
      'iceServers': _cachedIceServers,
      'sdpSemantics': 'unified-plan',
    };
    _pc = await createPeerConnection(config);

    if (_localStream != null) {
      for (final track in _localStream!.getTracks()) {
        await _pc!.addTrack(track, _localStream!);
      }
    }

    _pc!.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate == null || _activeCallId == null) return;
      _sendSignal('ice', {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };

    _pc!.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        remoteRenderer.srcObject = _remoteStream;
        if (event.track.kind == 'video') {
          _hasRemoteVideo = true;
        }
        notifyListeners();
      } else {
        if (event.track.kind == 'video') {
          _hasRemoteVideo = true;
          notifyListeners();
        }
      }
    };

    _pc!.onConnectionState = (RTCPeerConnectionState connState) {
      if (connState == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _onCallConnected();
      } else if (connState == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        AppToast.showError('La connexion réseau de l\'appel a échoué.');
        hangup(sendSignalToPeer: true);
      } else if (connState == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        // Petite tolérance avant coupure en cas de changement Wi-Fi/4G
        Future.delayed(const Duration(seconds: 5), () {
          if (_pc?.connectionState ==
                  RTCPeerConnectionState.RTCPeerConnectionStateDisconnected &&
              _state != CallSessionState.idle) {
            hangup(sendSignalToPeer: true);
          }
        });
      }
    };
  }

  void _onCallConnected() {
    unawaited(_stopCallTones());
    _ringTimeoutTimer?.cancel();
    _ringTimeoutTimer = null;

    if (_state != CallSessionState.connected) {
      _state = CallSessionState.connected;
      _startDurationTimer();
      if (_activeCallId != null) {
        unawaited(FlutterCallkitIncoming.setCallConnected(_activeCallId!));
      }
      notifyListeners();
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
      if (_state == CallSessionState.outgoingRinging) {
        AppToast.showInfo('$_peerName ne répond pas.');
        hangup(sendSignalToPeer: true);
      }
    });
  }

  void _startIdleIncomingPoll() {
    _idleIncomingPollTimer?.cancel();
    _idleIncomingPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_pollIdleIncomingCalls());
    });
    unawaited(_pollIdleIncomingCalls());
  }

  void _stopIdleIncomingPoll() {
    _idleIncomingPollTimer?.cancel();
    _idleIncomingPollTimer = null;
  }

  Future<void> _pollIdleIncomingCalls() async {
    if (_idlePollInFlight) return;
    if (_state != CallSessionState.idle || _isPatientOrGuest) return;
    final token = StorageService.getToken();
    if (token == null || token.isEmpty) return;

    _idlePollInFlight = true;
    try {
      final resp = await _api.get(
        'call/poll',
        queryParameters: {'after_id': _lastIdleSignalId},
        timeout: const Duration(seconds: 6),
      );
      if (resp.data is Map) {
        final data = resp.data as Map;
        final maxId = _parseInt(data['max_signal_id']);
        if (maxId != null && maxId > _lastIdleSignalId) {
          _lastIdleSignalId = maxId;
        }
        if (data['signals'] is List) {
          for (final raw in (data['signals'] as List)) {
            if (raw is Map) {
              final sid = _parseInt(raw['signal_id']);
              if (sid != null && sid > _lastIdleSignalId) {
                _lastIdleSignalId = sid;
              }
              await _handleIncomingSignal(Map<String, dynamic>.from(raw));
            }
          }
        }
      }
    } catch (_) {
    } finally {
      _idlePollInFlight = false;
    }
  }

  void _startSignalPolling() {
    _signalPollTimer?.cancel();
    _signalPollTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (_state == CallSessionState.idle) {
        _signalPollTimer?.cancel();
        return;
      }
      _pollSignalsOnce();
    });
  }

  Future<void> _pollSignalsOnce() async {
    if (_activePollInFlight) return;
    final callId = _activeCallId;
    if (callId == null || _state == CallSessionState.idle) return;
    _activePollInFlight = true;
    try {
      final resp = await _api.get(
        'call/poll',
        queryParameters: {
          'after_id': _lastSignalId,
          'call_id': callId,
        },
        timeout: const Duration(seconds: 5),
      );
      if (resp.data is Map && resp.data['signals'] is List) {
        final list = resp.data['signals'] as List;
        for (final raw in list) {
          if (raw is Map) {
            await _handleIncomingSignal(Map<String, dynamic>.from(raw));
          }
        }
      }
    } catch (_) {
    } finally {
      _activePollInFlight = false;
    }
  }

  void _onWebSocketEvent(Map<String, dynamic> data) {
    final action = data['action']?.toString();
    if (action != 'call_signal') return;
    unawaited(_handleIncomingSignal(data));
  }

  Future<void> _handleIncomingSignal(Map<String, dynamic> msg) async {
    final signalId = _parseInt(msg['signal_id']);
    if (signalId != null) {
      if (!_processedSignalIds.add(signalId)) return;
      if (signalId > _lastSignalId) _lastSignalId = signalId;
    }

    final type = msg['type']?.toString() ?? '';
    final callId = msg['call_id']?.toString() ?? '';
    final payload = msg['payload'] is Map
        ? Map<String, dynamic>.from(msg['payload'] as Map)
        : <String, dynamic>{};

    if (type == 'invite' && _state == CallSessionState.idle) {
      if (_recentlyEndedCallIds.contains(callId)) return;
      await showIncomingCallFromPush({
        'callId': callId,
        'callType': payload['callType'] ?? 'audio',
        'callerId': payload['callerId'] ?? msg['from_user'],
        'callerName': payload['callerName'] ?? 'ApothiCare',
        'callerAvatar': payload['callerAvatar'] ?? '',
      });
      if (!kIsWeb && Platform.isAndroid) {
        try {
          final notifGranted = await Permission.notification.isGranted;
          if (!notifGranted) {
            unawaited(_startIncomingRingtoneFallback());
          }
        } catch (_) {}
      }
      return;
    }

    if (_activeCallId == null || callId != _activeCallId) return;

    switch (type) {
      case 'invite':
        if (payload['offer'] is Map && !_remoteDescriptionSet && _pc != null) {
          await _applyRemoteOffer(
            Map<String, dynamic>.from(payload['offer'] as Map),
          );
        }
      case 'accept':
        if (_state == CallSessionState.outgoingRinging) {
          unawaited(_stopCallTones());
          _ringTimeoutTimer?.cancel();
          _state = CallSessionState.connecting;
          notifyListeners();
        }
      case 'offer':
        if (!_remoteDescriptionSet && _pc != null) {
          await _applyRemoteOffer(payload);
        }
      case 'answer':
        if (_pc != null && !_remoteDescriptionSet && payload['sdp'] != null) {
          await _pc!.setRemoteDescription(
            RTCSessionDescription(
              payload['sdp'].toString(),
              (payload['type'] ?? 'answer').toString(),
            ),
          );
          _remoteDescriptionSet = true;
          await _flushPendingRemoteIceCandidates();
        }
      case 'ice':
        if (payload['candidate'] != null) {
          final candidate = RTCIceCandidate(
            payload['candidate'].toString(),
            payload['sdpMid']?.toString(),
            _parseInt(payload['sdpMLineIndex']),
          );
          if (_pc != null && _remoteDescriptionSet) {
            await _pc!.addCandidate(candidate);
          } else {
            _pendingRemoteIceCandidates.add(candidate);
          }
        }
      case 'media_state':
        if (payload.containsKey('muted')) {
          _peerMuted = payload['muted'] == true;
        }
        if (payload.containsKey('camera')) {
          _peerCameraEnabled = payload['camera'] == true;
        }
        if (payload['isVideo'] == true) {
          _isVideo = true;
          _hasRemoteVideo = true;
        }
        notifyListeners();
      case 'reject':
      case 'busy':
        _recentlyEndedCallIds.add(callId);
        AppToast.showInfo(
          type == 'busy'
              ? '$_peerName est occupé.'
              : '$_peerName a refusé l\'appel.',
        );
        await FlutterCallkitIncoming.endCall(callId).catchError((_) {});
        await _cleanupLocalCall(popScreen: true);
      case 'cancel':
      case 'end':
      case 'timeout':
        _recentlyEndedCallIds.add(callId);
        await FlutterCallkitIncoming.endCall(callId).catchError((_) {});
        await _cleanupLocalCall(popScreen: true);
    }
  }

  Future<void> _applyRemoteOffer(Map<String, dynamic> offerMap) async {
    if (_pc == null || offerMap['sdp'] == null) return;
    await _pc!.setRemoteDescription(
      RTCSessionDescription(
        offerMap['sdp'].toString(),
        (offerMap['type'] ?? 'offer').toString(),
      ),
    );
    _remoteDescriptionSet = true;
    await _flushPendingRemoteIceCandidates();

    final answer = await _pc!.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': true,
    });
    await _pc!.setLocalDescription(answer);
    await _sendSignal('answer', {
      'sdp': answer.sdp,
      'type': answer.type,
    });
  }

  Future<void> _flushPendingRemoteIceCandidates() async {
    if (_pc == null || !_remoteDescriptionSet) return;
    final queued = List<RTCIceCandidate>.from(_pendingRemoteIceCandidates);
    _pendingRemoteIceCandidates.clear();
    for (final c in queued) {
      try {
        await _pc!.addCandidate(c);
      } catch (_) {}
    }
  }

  Future<void> _postSignalWithRetry({
    required String callId,
    required int toUser,
    required String type,
    Map<String, dynamic>? payload,
    int maxAttempts = 3,
  }) async {
    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        await _api.post(
          'call/signal',
          data: {
            'call_id': callId,
            'to_user': toUser,
            'type': type,
            'payload': payload,
          },
          timeout: const Duration(seconds: 6),
        );
        return;
      } catch (_) {
        if (attempt + 1 < maxAttempts) {
          await Future.delayed(const Duration(milliseconds: 250));
        }
      }
    }
  }

  Future<void> _sendSignal(String type, Map<String, dynamic>? payload) async {
    final callId = _activeCallId;
    final toUser = _peerId;
    if (callId == null || toUser == null) return;

    _ws.send({
      'action': 'call_signal',
      'call_id': callId,
      'to_user': toUser,
      'type': type,
      'payload': payload,
    });

    // Ne jamais bloquer les boucles WebRTC sur l'envoi HTTP des candidats ICE / états média
    if (type == 'ice' || type == 'media_state') {
      unawaited(
        _api
            .post(
              'call/signal',
              data: {
                'call_id': callId,
                'to_user': toUser,
                'type': type,
                'payload': payload,
              },
              timeout: const Duration(seconds: 5),
            )
            .then<void>((_) {})
            .catchError((_) {}),
      );
      return;
    }

    if (type == 'accept') {
      unawaited(
        _postSignalWithRetry(
          callId: callId,
          toUser: toUser,
          type: type,
          payload: payload,
        ),
      );
      return;
    }

    await _postSignalWithRetry(
      callId: callId,
      toUser: toUser,
      type: type,
      payload: payload,
    );
  }

  Future<void> toggleMute({bool syncWithCallKit = true}) async {
    _isMuted = !_isMuted;
    final tracks = _localStream?.getAudioTracks() ?? [];
    for (final t in tracks) {
      t.enabled = !_isMuted;
    }
    if (syncWithCallKit && _activeCallId != null) {
      unawaited(
        FlutterCallkitIncoming.muteCall(_activeCallId!, isMuted: _isMuted)
            .catchError((_) {}),
      );
    }
    unawaited(_sendSignal('media_state', {'muted': _isMuted}));
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    if (!_isVideo) {
      // Passer d'appel audio vers appel vidéo en cours d'appel
      final perm = await _ensurePermissions(needVideo: true);
      if (!perm.granted || !perm.effectiveVideo) return;
      try {
        final camStream = await navigator.mediaDevices.getUserMedia({
          'audio': false,
          'video': {
            'facingMode': _isFrontCamera ? 'user' : 'environment',
            'width': {'ideal': 1280},
            'height': {'ideal': 720},
          },
        });
        final videoTracks = camStream.getVideoTracks();
        if (videoTracks.isNotEmpty) {
          final vTrack = videoTracks.first;
          await _localStream?.addTrack(vTrack);
          await _pc?.addTrack(vTrack, _localStream!);
          localRenderer.srcObject = _localStream;
          _isVideo = true;
          _isCameraEnabled = true;
          _isSpeakerOn = true;
          await Helper.setSpeakerphoneOn(true);
          if (_pc != null) {
            final offer = await _pc!.createOffer({
              'offerToReceiveAudio': true,
              'offerToReceiveVideo': true,
            });
            await _pc!.setLocalDescription(offer);
            await _sendSignal('offer', {
              'sdp': offer.sdp,
              'type': offer.type,
            });
          }
          await _sendSignal('media_state', {'isVideo': true, 'camera': true});
        }
      } catch (e) {
        debugPrint('[CallService] upgrade to video error: $e');
      }
      notifyListeners();
      return;
    }

    _isCameraEnabled = !_isCameraEnabled;
    final videoTracks = _localStream?.getVideoTracks() ?? [];
    for (final t in videoTracks) {
      t.enabled = _isCameraEnabled;
    }
    unawaited(_sendSignal('media_state', {'camera': _isCameraEnabled}));
    notifyListeners();
  }

  Future<void> switchCamera() async {
    final videoTracks = _localStream?.getVideoTracks() ?? [];
    if (videoTracks.isEmpty) return;
    try {
      await Helper.switchCamera(videoTracks.first);
      _isFrontCamera = !_isFrontCamera;
      notifyListeners();
    } catch (_) {}
  }

  void setMinimized(bool minimized) {
    _isMinimized = minimized;
    notifyListeners();
    if (minimized && _isCallScreenOpen) {
      final nav = AppToast.navigatorKey.currentState;
      if (nav != null && nav.canPop()) {
        nav.pop();
      }
      _isCallScreenOpen = false;
    } else if (!minimized && !_isCallScreenOpen && _state != CallSessionState.idle) {
      openCallScreen();
    }
  }

  void _pushLiveKitCallScreen() {
    final nav = AppToast.navigatorKey.currentState;
    if (nav == null) return;
    nav
        .push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const CallScreen(),
          ),
        )
        .then((_) {
      CallProvider.instance.markCallScreenClosed();
      if (CallProvider.instance.isInCall) {
        CallProvider.instance.setMinimized(true);
      }
    });
  }

  void openCallScreen() {
    if (_isCallScreenOpen || _state == CallSessionState.idle) return;
    final nav = AppToast.navigatorKey.currentState;
    if (nav == null) return;

    _isMinimized = false;
    _isCallScreenOpen = true;
    notifyListeners();

    nav
        .push(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => const CallScreen(),
          ),
        )
        .then((_) {
      _isCallScreenOpen = false;
      if (_state != CallSessionState.idle) {
        _isMinimized = true;
        notifyListeners();
      }
    });
  }

  void _applyIceServersFromResponse(dynamic rawServers) {
    if (rawServers is List && rawServers.isNotEmpty) {
      _cachedIceServers = rawServers
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    }
  }

  String? _resolveAvatarUrl(String? raw) => _resolveAvatarUrlStatic(raw);

  static String? _resolveAvatarUrlStatic(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw == 'null') return null;
    final clean = raw.trim();
    if (clean.startsWith('http://') || clean.startsWith('https://')) {
      return clean;
    }
    if (clean.startsWith('data:')) return null;
    return '${AppConstants.backBaseUrl}uploads/$clean';
  }

  static int? _parseInt(dynamic value) {
    if (value is int) return value;
    return int.tryParse(value?.toString() ?? '');
  }

  @override
  void dispose() {
    _stopIdleIncomingPoll();
    _callKitSub?.cancel();
    if (_wsListener != null) {
      _ws.removeListener(_wsListener!);
    }
    super.dispose();
  }
}
