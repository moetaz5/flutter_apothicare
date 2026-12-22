import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/call_model.dart';
import '../providers/call_provider.dart';
import '../services/call_notification_service.dart';
import '../widgets/audio_indicator.dart';
import '../widgets/call_controls.dart';
import '../widgets/participant_view.dart';
import '../widgets/video_view.dart';

class ActiveCallScreen extends StatefulWidget {
  final CallProvider call;

  const ActiveCallScreen({super.key, required this.call});

  @override
  State<ActiveCallScreen> createState() => _ActiveCallScreenState();
}

class _ActiveCallScreenState extends State<ActiveCallScreen> {
  Offset _pipOffset = const Offset(16, 108);

  String? _avatarForIdentity(String identity) {
    final uid = int.tryParse(identity);
    if (uid == null) return widget.call.peerAvatar;
    final parts = widget.call.currentCall?.participants ?? const [];
    for (final p in parts) {
      if (p.userId == uid) {
        return CallNotificationService.resolveAvatarUrl(p.photoProfil);
      }
    }
    return widget.call.peerAvatar;
  }

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final media = MediaQuery.of(context);
    final topPad = media.padding.top;
    final bottomPad = media.padding.bottom;
    final remotes = call.remoteParticipants;
    final localTrack = call.localVideoTrack;
    final isGroupMode = call.isGroup || remotes.length > 1;

    return Scaffold(
      backgroundColor: const Color(0xFF0A1D13),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Main Video / Participants Stage
          if (isGroupMode)
            _buildGroupGrid(context, call, remotes, topPad, bottomPad)
          else
            _buildOneToOneStage(call, remotes),

          // Readability gradient overlay
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.48),
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.65),
                  ],
                  stops: const [0.0, 0.22, 0.68, 1.0],
                ),
              ),
            ),
          ),

          // 2. Draggable Local Camera PiP in 1-to-1 Video Mode
          if (!isGroupMode && call.isVideo && call.isCameraEnabled && localTrack != null)
            Positioned(
              right: _pipOffset.dx,
              top: _pipOffset.dy,
              child: GestureDetector(
                onPanUpdate: (details) {
                  setState(() {
                    _pipOffset = Offset(
                      (_pipOffset.dx - details.delta.dx)
                          .clamp(12.0, media.size.width - 128),
                      (_pipOffset.dy + details.delta.dy)
                          .clamp(topPad + 64, media.size.height - bottomPad - 270),
                    );
                  });
                },
                child: Container(
                  width: 112,
                  height: 164,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CallVideoView(
                    track: localTrack,
                    mirror: call.isFrontCamera,
                  ),
                ),
              ),
            ),

          // 3. Top Header Bar
          Positioned(
            top: topPad + 10,
            left: 14,
            right: 14,
            child: Row(
              children: [
                _CircleHeaderButton(
                  icon: LucideIcons.chevronDown,
                  tooltip: 'Réduire',
                  onTap: () => call.setMinimized(true),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        call.isGroup
                            ? '${call.peerName} (${remotes.length + 1})'
                            : call.peerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.38),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: call.state == LiveKitCallState.connected
                                    ? const Color(0xFF22C55E)
                                    : const Color(0xFFFBBF24),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              call.statusLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (call.isVideo && call.isCameraEnabled)
                  _CircleHeaderButton(
                    icon: LucideIcons.refreshCw,
                    tooltip: 'Changer de caméra',
                    onTap: call.switchCamera,
                  )
                else
                  const SizedBox(width: 44),
              ],
            ),
          ),

          // Network quality / Reconnecting banner
          if (call.state == LiveKitCallState.reconnecting ||
              call.networkWarning != null)
            Positioned(
              top: topPad + 76,
              left: 16,
              right: 16,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade800.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (call.state == LiveKitCallState.reconnecting ||
                          call.state == LiveKitCallState.connecting)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      else
                        const Icon(
                          LucideIcons.wifiOff,
                          size: 15,
                          color: Colors.white,
                        ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          call.networkWarning ??
                              'Connexion faible • Reconnexion...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (call.isVideo &&
                          call.isCameraEnabled &&
                          call.state == LiveKitCallState.connected) ...[
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: call.downgradeToAudioOnly,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'Audio seul',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

          // Remote mute indicator in 1-to-1
          if (!isGroupMode &&
              remotes.isNotEmpty &&
              call.isParticipantMuted(remotes.first))
            Positioned(
              bottom: bottomPad + 128,
              left: 0,
              right: 0,
              child: const Center(
                child: AudioIndicator(
                  isMuted: true,
                  label: 'Micro coupé par le correspondant',
                ),
              ),
            ),

          // 4. Bottom Call Controls
          Positioned(
            left: 18,
            right: 18,
            bottom: bottomPad + 24,
            child: CallControlsBar(
              isSpeakerOn: call.isSpeakerOn,
              isVideo: call.isVideo,
              isCameraEnabled: call.isCameraEnabled,
              isMuted: call.isMuted,
              onToggleSpeaker: call.toggleSpeaker,
              onToggleCamera: call.toggleCamera,
              onToggleMute: call.toggleMute,
              onHangup: () => call.hangup(notifyServer: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOneToOneStage(CallProvider call, List<RemoteParticipant> remotes) {
    final remote = remotes.isNotEmpty ? remotes.first : null;
    final remoteVideo = remote != null ? call.videoTrackFor(remote) : null;

    if (remoteVideo != null) {
      return CallVideoView(track: remoteVideo, mirror: false);
    }

    return ParticipantView(
      name: remote?.name.isNotEmpty == true ? remote!.name : call.peerName,
      avatarUrl:
          remote != null ? _avatarForIdentity(remote.identity) : call.peerAvatar,
      isMuted: remote != null ? call.isParticipantMuted(remote) : false,
      isSpeaking: remote?.isSpeaking ?? false,
      showNameTag: false,
    );
  }

  Widget _buildGroupGrid(
    BuildContext context,
    CallProvider call,
    List<RemoteParticipant> remotes,
    double topPad,
    double bottomPad,
  ) {
    final local = call.localParticipant;
    final total = remotes.length + 1;
    final crossAxisCount = total <= 2 ? 1 : 2;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, topPad + 84, 12, bottomPad + 118),
      child: GridView.builder(
        itemCount: total,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: crossAxisCount == 1 ? 1.15 : 0.78,
        ),
        itemBuilder: (ctx, index) {
          if (index < remotes.length) {
            final r = remotes[index];
            return ParticipantView(
              name: r.name.isNotEmpty ? r.name : 'Participant',
              avatarUrl: _avatarForIdentity(r.identity),
              videoTrack: call.videoTrackFor(r),
              isMuted: call.isParticipantMuted(r),
              isSpeaking: r.isSpeaking,
            );
          }
          return ParticipantView(
            name: 'Vous',
            videoTrack: call.localVideoTrack,
            isMuted: call.isMuted,
            isSpeaking: local?.isSpeaking ?? false,
            mirror: call.isFrontCamera,
          );
        },
      ),
    );
  }
}

class _CircleHeaderButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CircleHeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.38),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}
