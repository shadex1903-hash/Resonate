import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/rooms/view/pages/alpha_hub_screen.dart';

/// Home room hub: Live maps to ALPHA system rooms, Upcoming maps to private rooms.
bool isLiveSelected = true;

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, this.initialTab = 0, this.initialGroupTab = 0});

  final int initialTab;
  final int initialGroupTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AlphaHubScreen(initialTab: initialTab, initialGroupTab: initialGroupTab);
  }
}
