import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/services/call_service.dart';
import '../models/call_model.dart';
import '../providers/call_provider.dart';
import '../screens/active_call_screen.dart';
import '../screens/incoming_call_screen.dart';
import '../screens/outgoing_call_screen.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  Offset _pipOffset = const Offset(16, 108);

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (CallFeatureConfig.useLiveKit) {
      final lkCall = context.watch<CallProvider>();
      return PopScope(
        canPop: true,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            lkCall.markCallScreenClosed();
            if (lkCall.isInCall) {
              lkCall.setMinimized(true);
            }
          }
        },
        child: _buildLiveKitBody(lkCall),
      );
    }

    final call = context.watch<CallService>();
    final media = MediaQuery.of(context);
    final topPad = media.padding.top;
    final bottomPad = media.padding.bottom;
    final showRemoteVideo =
        call.isVideo && call.state == CallSessionState.connected && call.peerCameraEnabled && call.hasRemoteVideo;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && call.isInCall) {
          call.setMinimized(true);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A1D13),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Background / Remote Video
            if (showRemoteVideo)
              RTCVideoView(
                call.remoteRenderer,
                objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
              )
            else
              _buildAudioCallBackdrop(call),

            // Top/bottom readability scrim on video mode
            if (showRemoteVideo)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.55),
                        Colors.transparent,
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.72),
                      ],
                      stops: const [0.0, 0.25, 0.65, 1.0],
                    ),
                  ),
                ),
              ),

            // 2. Draggable Local Camera PiP in Video Mode
            if (call.isVideo && call.isCameraEnabled)
              Positioned(
                right: _pipOffset.dx,
                top: _pipOffset.dy,
                child: GestureDetector(
                  onPanUpdate: (details) {
                    setState(() {
                      _pipOffset = Offset(
                        (_pipOffset.dx - details.delta.dx).clamp(12.0, media.size.width - 128),
                        (_pipOffset.dy + details.delta.dy).clamp(topPad + 64, media.size.height - bottomPad - 270),
                      );
                    });
                  },
                  child: Container(
                    width: 112,
                    height: 164,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: RTCVideoView(
                      call.localRenderer,
                      mirror: call.isFrontCamera,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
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
                  _GlassCircleButton(
                    icon: LucideIcons.chevronDown,
                    tooltip: 'Réduire',
                    onTap: () => call.setMinimized(true),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showRemoteVideo) ...[
                          Text(
                            call.peerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.32),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: call.state == CallSessionState.connected
                                      ? const Color(0xFF22C55E)
                                      : const Color(0xFFFBBF24),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                showRemoteVideo
                                    ? call.statusLabel
                                    : (call.isVideo ? 'Appel vidéo chiffré' : 'Appel audio chiffré'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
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
                    _GlassCircleButton(
                      icon: LucideIcons.refreshCw,
                      tooltip: 'Changer de caméra',
                      onTap: call.switchCamera,
                    )
                  else
                    const SizedBox(width: 44),
                ],
              ),
            ),

            // Peer mute indicator
            if (call.peerMuted && call.state == CallSessionState.connected)
              Positioned(
                bottom: bottomPad + 128,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.micOff, color: Colors.white70, size: 14),
                        SizedBox(width: 6),
                        Text(
                          'Micro coupé par le correspondant',
                          style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // 4. Bottom Messenger Control Pill
            Positioned(
              left: 18,
              right: 18,
              bottom: bottomPad + 24,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF102A1C).withValues(alpha: 0.86),
                  borderRadius: BorderRadius.circular(34),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallActionButton(
                      icon: call.isSpeakerOn ? LucideIcons.volume2 : LucideIcons.volume1,
                      label: 'Haut-parleur',
                      isActive: call.isSpeakerOn,
                      onTap: call.toggleSpeaker,
                    ),
                    _CallActionButton(
                      icon: call.isVideo
                          ? (call.isCameraEnabled ? LucideIcons.video : LucideIcons.videoOff)
                          : LucideIcons.video,
                      label: call.isVideo ? 'Caméra' : 'Vidéo',
                      isActive: call.isVideo && call.isCameraEnabled,
                      onTap: call.toggleCamera,
                    ),
                    _CallActionButton(
                      icon: call.isMuted ? LucideIcons.micOff : LucideIcons.mic,
                      label: call.isMuted ? 'Muet' : 'Micro',
                      isActive: call.isMuted,
                      activeColor: Colors.white,
                      activeIconColor: const Color(0xFF0A1D13),
                      onTap: () => call.toggleMute(),
                    ),
                    _HangupButton(
                      onTap: () => call.hangup(sendSignalToPeer: true),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveKitBody(CallProvider lkCall) {
    switch (lkCall.state) {
      case LiveKitCallState.outgoingRinging:
        return OutgoingCallScreen(call: lkCall);
      case LiveKitCallState.incomingRinging:
        return IncomingCallScreen(call: lkCall);
      case LiveKitCallState.connecting:
      case LiveKitCallState.connected:
      case LiveKitCallState.reconnecting:
      case LiveKitCallState.idle:
        return ActiveCallScreen(call: lkCall);
    }
  }

  Widget _buildAudioCallBackdrop(CallService call) {
    final initial = call.peerName.isNotEmpty ? call.peerName[0].toUpperCase() : 'P';
    final isRingingOrConnecting = call.state == CallSessionState.outgoingRinging ||
        call.state == CallSessionState.incomingRinging ||
        call.state == CallSessionState.connecting;

    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.25),
          radius: 1.15,
          colors: [
            Color(0xFF1D4E32),
            Color(0xFF0F2B1C),
            Color(0xFF07160E),
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 70),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 190,
                height: 190,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (isRingingOrConnecting)
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, _) {
                          final v = _pulseController.value;
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              _buildPulseRing(v),
                              _buildPulseRing((v + 0.5) % 1.0),
                            ],
                          );
                        },
                      ),
                    Container(
                      width: 118,
                      height: 118,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [AppColors.primaryGreen, Color(0xFF15803D)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.3), width: 3),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primaryGreen.withValues(alpha: 0.45),
                            blurRadius: 28,
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: (call.peerAvatar != null && call.peerAvatar!.isNotEmpty)
                          ? CachedNetworkImage(
                              imageUrl: call.peerAvatar!,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => _avatarFallback(initial),
                            )
                          : _avatarFallback(initial),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Text(
                  call.peerName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                call.statusLabel,
                style: TextStyle(
                  color: call.state == CallSessionState.connected
                      ? const Color(0xFF86EFAC)
                      : Colors.white.withValues(alpha: 0.78),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              if (call.isVideo && !call.peerCameraEnabled && call.state == CallSessionState.connected) ...[
                const SizedBox(height: 10),
                Text(
                  'Caméra du correspondant désactivée',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPulseRing(double progress) {
    final size = 118 + (progress * 72);
    final opacity = (1.0 - progress) * 0.42;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: const Color(0xFF4ADE80).withValues(alpha: opacity),
          width: 2.2,
        ),
      ),
    );
  }

  Widget _avatarFallback(String initial) {
    return Center(
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 44,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _GlassCircleButton({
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
            color: Colors.black.withValues(alpha: 0.34),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final Color? activeColor;
  final Color? activeIconColor;
  final VoidCallback onTap;

  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
    this.activeColor,
    this.activeIconColor,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isActive
        ? (activeColor ?? Colors.white)
        : Colors.white.withValues(alpha: 0.14);
    final fg = isActive
        ? (activeIconColor ?? const Color(0xFF0A1D13))
        : Colors.white;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: fg, size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _HangupButton extends StatelessWidget {
  final VoidCallback onTap;

  const _HangupButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: Color(0xFFEF4444),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Color(0x66EF4444),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(LucideIcons.phoneOff, color: Colors.white, size: 23),
          ),
          const SizedBox(height: 6),
          Text(
            'Raccrocher',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
