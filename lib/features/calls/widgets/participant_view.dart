import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import '../../../core/constants/app_colors.dart';
import 'audio_indicator.dart';
import 'video_view.dart';

class ParticipantView extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final VideoTrack? videoTrack;
  final bool isMuted;
  final bool isSpeaking;
  final bool mirror;
  final bool showNameTag;

  const ParticipantView({
    super.key,
    required this.name,
    this.avatarUrl,
    this.videoTrack,
    this.isMuted = false,
    this.isSpeaking = false,
    this.mirror = false,
    this.showNameTag = true,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'A';
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0E2619),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSpeaking
              ? const Color(0xFF22C55E)
              : Colors.white.withValues(alpha: 0.14),
          width: isSpeaking ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (videoTrack != null)
            CallVideoView(track: videoTrack!, mirror: mirror)
          else
            Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.2),
                  radius: 1.0,
                  colors: [
                    Color(0xFF17452B),
                    Color(0xFF0B2115),
                    Color(0xFF07130C),
                  ],
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 78,
                      height: 78,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [
                            AppColors.primaryGreen,
                            AppColors.primaryGreenDark,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      alignment: Alignment.center,
                      child: (avatarUrl != null && avatarUrl!.isNotEmpty)
                          ? CachedNetworkImage(
                              imageUrl: avatarUrl!,
                              fit: BoxFit.cover,
                              width: 78,
                              height: 78,
                              errorWidget: (_, __, ___) => Text(
                                initial,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : Text(
                              initial,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                    if (!showNameTag) ...[
                      const SizedBox(height: 12),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (showNameTag)
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AudioIndicator(
                    isMuted: isMuted,
                    isSpeaking: isSpeaking,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
