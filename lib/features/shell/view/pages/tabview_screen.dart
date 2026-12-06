import 'package:resonate/utils/dev_log.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/friends/view/pages/friends_page.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/profile/view/pages/profile_page.dart';
import 'package:resonate/features/rooms/view/pages/create_room_page.dart';
import 'package:resonate/features/rooms/view/pages/room_page.dart';
import 'package:resonate/features/settings/data/call_reliability.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';
import 'package:resonate/features/shell/view/pages/alpha_dashboard_page.dart';
import 'package:resonate/features/shell/viewmodel/tabview_notifier.dart';
import 'package:resonate/features/stories/view/pages/short_video_feed_page.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';

const String _callReliabilityAskedKey = 'callReliabilityAsked';

class TabViewScreen extends ConsumerStatefulWidget {
  const TabViewScreen({super.key});

  @override
  ConsumerState<TabViewScreen> createState() => _TabViewScreenState();
}

class _TabViewScreenState extends ConsumerState<TabViewScreen> {
  bool _isRoomCreating = false;
  bool _showCreateRoom = false;
  int _selectedBottomTab = 0;
  int _roomsInitialTab = 0;

  @override
  void initState() {
    super.initState();
    // Keep the legacy route entry points (0=home, 1=explore, 2=create)
    // while the six-item bottom navigation owns its own selected tab.
    final initialIndex = ref.read(tabViewProvider);
    _selectedBottomTab = initialIndex == 1 ? 1 : 0;
    _showCreateRoom = initialIndex == 2;
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerCallReliability());
  }

  Future<void> _offerCallReliability() async {
    final box = ref.read(getStorageBoxProvider);
    if (box.read<bool>(_callReliabilityAskedKey) ?? false) return;
    final degraded = await ref.read(callDeliveryDegradedProvider.future);
    if (!degraded || !mounted) return;
    await box.write(_callReliabilityAskedKey, true);
    await ref.read(requestCallReliabilityProvider)();
  }

  void _selectTab(int index) {
    setState(() {
      _selectedBottomTab = index;
      _showCreateRoom = false;
    });
    // Preserve the selected tab in the notifier for observers and tests.
    ref.read(tabViewProvider.notifier).setIndex(index);
  }

  void _openRooms({required int groupTab}) {
    setState(() {
      _roomsInitialTab = groupTab;
      _selectedBottomTab = 3;
      _showCreateRoom = false;
    });
    ref.read(tabViewProvider.notifier).setIndex(3);
  }

  Future<void> _onDonePressed(BuildContext context) async {
    if (_isRoomCreating) return;
    setState(() => _isRoomCreating = true);
    try {
      final room = await createRoomFormKey.currentState?.submit();
      if (!context.mounted) return;
      if (room != null) await openRoomSheet(context, room);
      ref.read(tabViewProvider.notifier).setIndex(0);
      setState(() {
        _selectedBottomTab = 0;
        _showCreateRoom = false;
      });
    } catch (error) {
      log('Room creation error: $error');
      if (context.mounted) {
        customSnackbar(
          AppLocalizations.of(context)!.error,
          '${AppLocalizations.of(context)!.failedToCreateRoom}: $error',
          LogType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isRoomCreating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _showCreateRoom ? 0 : _selectedBottomTab;
    return PopScope(
      canPop: selected == 0 && !_showCreateRoom,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        ref.read(tabViewProvider.notifier).setIndex(0);
        setState(() {
          _selectedBottomTab = 0;
          _showCreateRoom = false;
        });
      },
      child: Scaffold(
        body: _showCreateRoom
            ? CreateRoomPage()
            : switch (_selectedBottomTab) {
                0 => AlphaDashboardPage(onOpenRooms: _openRooms),
                1 => const ShortVideoFeedPage(),
                2 => const PairChatHubPage(),
                3 => HomeScreen(initialTab: 0, initialGroupTab: _roomsInitialTab),
                4 => const FriendsPage(),
                5 => ProfilePage(),
                _ => const HomeScreen(initialTab: 0),
              },
        floatingActionButton: _showCreateRoom
            ? FloatingActionButton(
                onPressed: _isRoomCreating ? null : () => _onDonePressed(context),
                child: _isRoomCreating
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.done),
              )
            : null,
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF071326),
            border: Border(top: BorderSide(color: Colors.white.withOpacity(.08))),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, -6))],
          ),
          child: SafeArea(
            top: false,
            child: NavigationBar(
              height: 70,
              backgroundColor: const Color(0xFF071326),
              surfaceTintColor: Colors.transparent,
              indicatorColor: const Color(0xFF1A4967),
              selectedIndex: selected,
              onDestinationSelected: _selectTab,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: const [
                NavigationDestination(icon: Icon(Icons.groups_outlined), selectedIcon: Icon(Icons.groups_rounded), label: 'Gruplar'),
                NavigationDestination(icon: Icon(Icons.play_circle_outline_rounded), selectedIcon: Icon(Icons.play_circle_fill_rounded), label: 'Videolar'),
                NavigationDestination(icon: Icon(Icons.phone_iphone_outlined), selectedIcon: Icon(Icons.phone_iphone_rounded), label: 'Arama'),
                NavigationDestination(icon: Icon(Icons.graphic_eq_outlined), selectedIcon: Icon(Icons.graphic_eq_rounded), label: 'Odalar'),
                NavigationDestination(icon: Icon(Icons.mail_outline_rounded), selectedIcon: Icon(Icons.mail_rounded), label: 'Mesajlar'),
                NavigationDestination(icon: Icon(Icons.person_outline_rounded), selectedIcon: Icon(Icons.person_rounded), label: 'Profil'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
