import 'package:resonate/utils/dev_log.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/friends/view/pages/friends_page.dart';
import 'package:resonate/features/profile/view/pages/profile_page.dart';
import 'package:resonate/features/rooms/view/pages/create_room_page.dart';
import 'package:resonate/features/rooms/view/pages/room_page.dart';
import 'package:resonate/features/settings/data/call_reliability.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';
import 'package:resonate/features/shell/viewmodel/tabview_notifier.dart';
import 'package:resonate/features/stories/view/pages/explore_page.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:resonate/utils/utils.dart';

const String _callReliabilityAskedKey = 'callReliabilityAsked';

class TabViewScreen extends ConsumerStatefulWidget {
  const TabViewScreen({super.key});

  @override
  ConsumerState<TabViewScreen> createState() => _TabViewScreenState();
}

class _TabViewScreenState extends ConsumerState<TabViewScreen> {
  bool _isRoomCreating = false;
  int _selectedBottomTab = 0;

  @override
  void initState() {
    super.initState();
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

  Future<void> _openPage(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() => _selectedBottomTab = 0);
  }

  Future<void> _selectTab(int index) async {
    if (index == 2) {
      setState(() => _selectedBottomTab = index);
      await _openPage(const PairChatHubPage());
      return;
    }
    if (index == 4) {
      setState(() => _selectedBottomTab = index);
      await _openPage(const FriendsPage());
      return;
    }
    if (index == 5) {
      setState(() => _selectedBottomTab = index);
      await _openPage(ProfilePage());
      return;
    }
    setState(() => _selectedBottomTab = index);
    ref.read(tabViewProvider.notifier).setIndex(0);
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
      setState(() => _selectedBottomTab = 0);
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
    final internalIndex = ref.watch(tabViewProvider);
    final selected = internalIndex == 2 ? 0 : _selectedBottomTab;
    return PopScope(
      canPop: selected == 0 && internalIndex != 2,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        ref.read(tabViewProvider.notifier).setIndex(0);
        setState(() => _selectedBottomTab = 0);
      },
      child: Scaffold(
        body: internalIndex == 2
            ? CreateRoomPage()
            : switch (_selectedBottomTab) {
                0 => const HomeScreen(initialTab: 0),
                1 => const ExplorePage(),
                3 => const HomeScreen(initialTab: 1),
                _ => const HomeScreen(initialTab: 0),
              },
        floatingActionButton: internalIndex == 2
            ? FloatingActionButton(
                onPressed: _isRoomCreating ? null : () => _onDonePressed(context),
                child: _isRoomCreating
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
              )
            : _selectedBottomTab == 1
                ? FloatingActionButton(
                    onPressed: () => context.push(RoutePaths.createStoryScreen),
                    child: const Icon(Icons.add),
                  )
                : (_selectedBottomTab == 0 || _selectedBottomTab == 3)
                ? SpeedDial(
                    icon: Icons.add,
                    activeIcon: Icons.close,
                    children: [
                      SpeedDialChild(
                        child: const Icon(Icons.multitrack_audio),
                        label: 'Sesli oda oluştur',
                        onTap: _createStandardRoom,
                      ),
                      SpeedDialChild(
                        child: const Icon(Icons.auto_stories),
                        label: 'Hikâye oluştur',
                        onTap: () => context.push(RoutePaths.createStoryScreen),
                      ),
                    ],
                  )
                : null,
        bottomNavigationBar: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: selected,
          onTap: _selectTab,
          backgroundColor: const Color(0xFFF2EDE8),
          selectedItemColor: const Color(0xFF18BBD8),
          unselectedItemColor: const Color(0xFF666666),
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.groups_rounded), label: 'Gruplar'),
            BottomNavigationBarItem(icon: Icon(Icons.menu_rounded), label: 'Kanallar'),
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
