import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CallControlsBar extends StatelessWidget {
  final bool isSpeakerOn;
  final bool isVideo;
  final bool isCameraEnabled;
  final bool isMuted;
  final VoidCallback onToggleSpeaker;
  final VoidCallback onToggleCamera;
  final VoidCallback onToggleMute;
  final VoidCallback onHangup;

  const CallControlsBar({
    super.key,
    required this.isSpeakerOn,
    required this.isVideo,
    required this.isCameraEnabled,
    required this.isMuted,
    required this.onToggleSpeaker,
    required this.onToggleCamera,
    required this.onToggleMute,
    required this.onHangup,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF102A1C).withValues(alpha: 0.88),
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
          _ControlButton(
            icon: isSpeakerOn ? LucideIcons.volume2 : LucideIcons.volume1,
            label: 'Haut-parleur',
            isActive: isSpeakerOn,
            onTap: onToggleSpeaker,
          ),
          _ControlButton(
            icon: isVideo && !isCameraEnabled
                ? LucideIcons.videoOff
                : LucideIcons.video,
            label: 'Vidéo',
            isActive: isVideo && isCameraEnabled,
            onTap: onToggleCamera,
          ),
          _ControlButton(
            icon: isMuted ? LucideIcons.micOff : LucideIcons.mic,
            label: isMuted ? 'Muet' : 'Micro',
            isActive: isMuted,
            activeColor: Colors.white,
            activeIconColor: const Color(0xFF0F172A),
            onTap: onToggleMute,
          ),
          _ControlButton(
            icon: LucideIcons.phoneOff,
            label: 'Raccrocher',
            isHangup: true,
            onTap: onHangup,
          ),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final bool isHangup;
  final Color? activeColor;
  final Color? activeIconColor;
  final VoidCallback onTap;

  const _ControlButton({
    required this.icon,
    required this.label,
    this.isActive = false,
    this.isHangup = false,
    this.activeColor,
    this.activeIconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isHangup
        ? const Color(0xFFEF4444)
        : isActive
            ? (activeColor ?? Colors.white)
            : Colors.white.withValues(alpha: 0.14);
    final iconColor = isHangup
        ? Colors.white
        : isActive
            ? (activeIconColor ?? const Color(0xFF0F172A))
            : Colors.white;

    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
