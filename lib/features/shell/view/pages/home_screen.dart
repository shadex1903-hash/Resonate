import 'package:flutter/material.dart';
import 'package:resonate/features/rooms/view/pages/alpha_hub_screen.dart';

bool isLiveSelected = true;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  Widget build(BuildContext context) => AlphaHubScreen(initialTab: initialTab);
}
