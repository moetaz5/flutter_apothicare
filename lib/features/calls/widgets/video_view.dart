import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

class CallVideoView extends StatelessWidget {
  final VideoTrack track;
  final bool mirror;
  final VideoViewFit fit;

  const CallVideoView({
    super.key,
    required this.track,
    this.mirror = false,
    this.fit = VideoViewFit.cover,
  });

  @override
  Widget build(BuildContext context) {
    return VideoTrackRenderer(
      track,
      fit: fit,
      mirrorMode: mirror ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off,
    );
  }
}
