import 'package:resonate/utils/dev_log.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/view/pages/friends_page.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/profile/view/pages/profile_page.dart';
import 'package:resonate/features/rooms/view/pages/create_room_page.dart';
import 'package:resonate/features/rooms/view/pages/alpha_hub_screen.dart';
import 'package:resonate/features/rooms/view/pages/room_page.dart';
import 'package:resonate/features/settings/data/call_reliability.dart';
import 'package:resonate/features/settings/model/app_feature.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';
import 'package:resonate/features/shell/viewmodel/tabview_notifier.dart';
import 'package:resonate/features/stories/view/pages/explore_page.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';
import 'package:resonate/utils/utils.dart';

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

  Future<void> _createStandardRoom() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    if (!user.isEmailVerified) {
      AppUtils.showDialog(
        context: context,
        title: AppLocalizations.of(context)!.emailVerificationRequired,
        middleText: AppLocalizations.of(context)!.emailVerificationMessage,
        onFirstBtnPressed: () {
          final router = GoRouter.of(context);
          Navigator.of(context).pop();
          router.push(RoutePaths.emailVerification);
        },
        onSecondBtnPressed: () => Navigator.of(context).pop(),
        firstBtnText: AppLocalizations.of(context)!.verify,
      );
      return;
    }
    setState(() => _showCreateRoom = true);
    ref.read(tabViewProvider.notifier).setIndex(2);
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
    final pairChatEnabled = ref
            .read(getStorageBoxProvider)
            .read<bool>(AppFeature.pairChat.storageKey) ??
        true;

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
                0 => const HomeScreen(initialTab: 0),
                1 => const ExplorePage(),
                2 => const PairChatHubPage(),
                3 => const HomeScreen(initialTab: 1),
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
            : _selectedBottomTab == 1
                ? FloatingActionButton(
                    onPressed: () => context.push(RoutePaths.createStoryScreen),
                    child: const Icon(Icons.audiotrack_rounded),
                  )
                : _selectedBottomTab == 0
                    ? SpeedDial(
                        icon: Icons.add,
                        activeIcon: Icons.close,
                        children: [
                          SpeedDialChild(
                            child: const Icon(Icons.audiotrack_rounded),
                            label: AppLocalizations.of(context)!.audioRoom,
                            onTap: _createStandardRoom,
                          ),
                          if (pairChatEnabled)
                            SpeedDialChild(
                              child: const Icon(Icons.phone_iphone_rounded),
                              label: AppLocalizations.of(context)!.pairChat,
                              onTap: () => _selectTab(2),
                            ),
                        ],
                      )
                    : null,
        bottomNavigationBar: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: selected,
          onTap: _selectTab,
          backgroundColor: Theme.of(context).colorScheme.surface,
          selectedItemColor: Theme.of(context).colorScheme.primary,
          unselectedItemColor: Theme.of(context).colorScheme.onSurfaceVariant,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.groups_rounded), label: 'Gruplar'),
            BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Kanallar'),
            BottomNavigationBarItem(icon: Icon(Icons.phone_iphone_rounded), label: 'Arama'),
            BottomNavigationBarItem(icon: Icon(Icons.graphic_eq_rounded), label: 'Odalar'),
            BottomNavigationBarItem(icon: Icon(Icons.mail_rounded), label: 'Mesajlar'),
            BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profil'),
          ],
        ),
      ),
    );
  }
}
