import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';

/// Keeps the LiveKit SDK renderer behind the shared media widget boundary.
class LiveKitVideoRenderer extends StatelessWidget {
  const LiveKitVideoRenderer({super.key, required this.track, this.fit = VideoViewFit.cover});

  final Object track;
  final VideoViewFit fit;

  @override
  Widget build(BuildContext context) => VideoTrackRenderer(
    track as VideoTrack,
    fit: fit,
  );
}
