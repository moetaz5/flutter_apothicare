import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';

class LiveKitService {
  Room? _room;
  EventsListener<RoomEvent>? _listener;

  Room? get room => _room;
  bool get isConnected =>
      _room != null && _room!.connectionState == ConnectionState.connected;

  List<RemoteParticipant> get remoteParticipants =>
      _room?.remoteParticipants.values.toList() ?? const [];

  LocalParticipant? get localParticipant => _room?.localParticipant;

  VideoTrack? get localVideoTrack {
    final pubs = _room?.localParticipant?.videoTrackPublications ?? const [];
    for (final pub in pubs) {
      if (pub.track is VideoTrack && !pub.muted) {
        return pub.track as VideoTrack;
      }
    }
    return null;
  }

  VideoTrack? videoTrackForParticipant(Participant participant) {
    for (final pub in participant.videoTrackPublications) {
      if (pub.track is VideoTrack && !pub.muted) {
        return pub.track as VideoTrack;
      }
    }
    return null;
  }

  bool isParticipantMicMuted(Participant participant) {
    for (final pub in participant.audioTrackPublications) {
      if (!pub.muted) return false;
    }
    return true;
  }

  Future<void> connect({
    required String url,
    required String token,
    required bool enableVideo,
    required bool frontCamera,
    required void Function() onRoomChanged,
    required void Function(bool isReconnecting) onReconnectingChanged,
    required void Function() onDisconnected,
    void Function(ConnectionQuality localQuality, ConnectionQuality? remoteQuality)?
        onConnectionQualityChanged,
  }) async {
    await disconnect();

    final room = Room(
      roomOptions: RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultCameraCaptureOptions: CameraCaptureOptions(
          cameraPosition:
              frontCamera ? CameraPosition.front : CameraPosition.back,
          params: VideoParametersPresets.h360_169,
        ),
        defaultVideoPublishOptions: const VideoPublishOptions(
          simulcast: true,
        ),
        defaultAudioPublishOptions: const AudioPublishOptions(
          dtx: true,
          red: true,
        ),
      ),
    );

    final listener = room.createListener();
    listener
      ..on<RoomReconnectingEvent>((_) => onReconnectingChanged(true))
      ..on<RoomReconnectedEvent>((_) {
        onReconnectingChanged(false);
        onRoomChanged();
      })
      ..on<RoomDisconnectedEvent>((_) => onDisconnected())
      ..on<ParticipantConnectedEvent>((_) => onRoomChanged())
      ..on<ParticipantDisconnectedEvent>((_) => onRoomChanged())
      ..on<TrackSubscribedEvent>((_) => onRoomChanged())
      ..on<TrackUnsubscribedEvent>((_) => onRoomChanged())
      ..on<TrackMutedEvent>((_) => onRoomChanged())
      ..on<TrackUnmutedEvent>((_) => onRoomChanged())
      ..on<LocalTrackPublishedEvent>((_) => onRoomChanged())
      ..on<LocalTrackUnpublishedEvent>((_) => onRoomChanged())
      ..on<ActiveSpeakersChangedEvent>((_) => onRoomChanged())
      ..on<ParticipantConnectionQualityUpdatedEvent>((_) {
        if (onConnectionQualityChanged == null) return;
        final localQ = room.localParticipant?.connectionQuality ??
            ConnectionQuality.unknown;
        ConnectionQuality? worstRemote;
        for (final rp in room.remoteParticipants.values) {
          final q = rp.connectionQuality;
          if (worstRemote == null ||
              q == ConnectionQuality.lost ||
              (q == ConnectionQuality.poor &&
                  worstRemote != ConnectionQuality.lost)) {
            worstRemote = q;
          }
        }
        onConnectionQualityChanged(localQ, worstRemote);
      });

    _room = room;
    _listener = listener;

    debugPrint('[LiveKitService] Connecting to $url (video=$enableVideo)');
    await room.connect(
      url,
      token,
      connectOptions: const ConnectOptions(autoSubscribe: true),
    );
    debugPrint('[LiveKitService] Connected to room=${room.name}');

    final mediaTasks = <Future<void>>[
      Future<void>(() async {
        try {
          await room.localParticipant?.setMicrophoneEnabled(true);
        } catch (micErr) {
          debugPrint('[LiveKitService] setMicrophoneEnabled warning: $micErr');
        }
      }),
    ];
    if (enableVideo) {
      mediaTasks.add(
        Future<void>(() async {
          try {
            await room.localParticipant?.setCameraEnabled(
              true,
              cameraCaptureOptions: CameraCaptureOptions(
                cameraPosition:
                    frontCamera ? CameraPosition.front : CameraPosition.back,
                params: VideoParametersPresets.h360_169,
              ),
            );
          } catch (camErr) {
            debugPrint('[LiveKitService] setCameraEnabled warning: $camErr');
          }
        }),
      );
    }
    await Future.wait(mediaTasks);
    onRoomChanged();
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    await _room?.localParticipant?.setMicrophoneEnabled(enabled);
  }

  Future<void> setCameraEnabled(bool enabled, {required bool frontCamera}) async {
    if (enabled) {
      await _room?.localParticipant?.setCameraEnabled(
        true,
        cameraCaptureOptions: CameraCaptureOptions(
          cameraPosition:
              frontCamera ? CameraPosition.front : CameraPosition.back,
          params: VideoParametersPresets.h540_169,
        ),
      );
    } else {
      await _room?.localParticipant?.setCameraEnabled(false);
    }
  }

  Future<void> switchCamera({required bool frontCamera}) async {
    final pubs = _room?.localParticipant?.videoTrackPublications ?? const [];
    for (final pub in pubs) {
      final track = pub.track;
      if (track is LocalVideoTrack) {
        await track.setCameraPosition(
          frontCamera ? CameraPosition.front : CameraPosition.back,
        );
        return;
      }
    }
  }

  Future<void> setSpeakerphoneOn(bool enabled) async {
    try {
      await Hardware.instance.setSpeakerphoneOn(enabled);
    } catch (_) {}
  }

  Future<void> disconnect() async {
    final oldListener = _listener;
    final oldRoom = _room;
    _listener = null;
    _room = null;

    if (oldListener != null) {
      try {
        await oldListener.dispose();
      } catch (_) {}
    }
    if (oldRoom != null) {
      try {
        await oldRoom.disconnect();
      } catch (_) {}
      try {
        await oldRoom.dispose();
      } catch (_) {}
    }
  }
}
