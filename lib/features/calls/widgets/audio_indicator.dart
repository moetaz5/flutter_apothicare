import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class AudioIndicator extends StatelessWidget {
  final bool isMuted;
  final bool isSpeaking;
  final String label;

  const AudioIndicator({
    super.key,
    required this.isMuted,
    this.isSpeaking = false,
    this.label = '',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: isMuted
            ? Colors.redAccent.withValues(alpha: 0.22)
            : isSpeaking
                ? const Color(0xFF22C55E).withValues(alpha: 0.24)
                : Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isMuted
              ? Colors.redAccent.withValues(alpha: 0.5)
              : isSpeaking
                  ? const Color(0xFF22C55E)
                  : Colors.white.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isMuted ? LucideIcons.micOff : LucideIcons.mic,
            size: 14,
            color: isMuted ? Colors.redAccent.shade100 : Colors.white,
          ),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
