import 'package:flutter/material.dart';
import 'package:resonate/features/rooms/view/pages/alpha_hub_screen.dart';

bool isLiveSelected = true;

/// Main discovery surface: ALPHA and private group rooms, plus the separate
/// quick-room catalogue. Existing room joining remains handled by RoomLauncher.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const AlphaHubScreen();
}
