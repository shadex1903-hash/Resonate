import 'dart:math' as math;

import 'package:resonate/utils/dev_log.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/friends/view/pages/direct_messages_page.dart';
import 'package:resonate/features/profile/view/pages/profile_page.dart';
import 'package:resonate/features/rooms/data/room_launcher.dart';
import 'package:resonate/features/rooms/view/pages/create_room_page.dart';
import 'package:resonate/features/rooms/view/pages/room_page.dart';
import 'package:resonate/features/settings/data/call_reliability.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';
import 'package:resonate/features/shell/viewmodel/tabview_notifier.dart';
import 'package:resonate/features/stories/view/pages/short_video_feed_page.dart';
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

  void _selectTab(int index) {
    setState(() => _selectedBottomTab = index);
    ref.read(tabViewProvider.notifier).setIndex(0);
  }


  Future<void> _createQuickVoiceRoom() async {
    if (_isRoomCreating) return;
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

    setState(() => _isRoomCreating = true);
    try {
      final capacity = math.Random.secure().nextBool() ? 3 : 4;
      final room = await ref.read(roomLauncherProvider).createAndEnterLiveRoom(
        name: 'ALPHA Hızlı Sohbet',
        description: '$capacity kişilik rastgele sesli sohbet odası',
        tags: const ['Hızlı Sohbet', 'ALPHA'],
        requestedCapacity: capacity,
        roomType: 'standard',
        category: 'Hızlı Sohbet',
        roomColor: '8B43E8',
      );
      if (!mounted) return;
      await openRoomSheet(context, room);
    } catch (error) {
      if (mounted) {
        customSnackbar(
          'Hızlı oda oluşturulamadı',
          'Oda sunucusuna bağlanılamadı. Biraz sonra tekrar dene. ($error)',
          LogType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isRoomCreating = false);
    }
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
        backgroundColor: const Color(0xFF10091D),
        body: internalIndex == 2
            ? CreateRoomPage()
            : switch (_selectedBottomTab) {
                0 => const HomeScreen(initialTab: 0),
                1 => const ShortVideoFeedPage(),
                2 => const PairChatHubPage(),
                3 => const HomeScreen(initialTab: 1),
                4 => const DirectMessagesPage(),
                5 => ProfilePage(),
                _ => const HomeScreen(initialTab: 0),
              },
        floatingActionButton: internalIndex == 2
            ? FloatingActionButton(
                onPressed: _isRoomCreating ? null : () => _onDonePressed(context),
                child: _isRoomCreating
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check),
              )
            : (_selectedBottomTab == 3)
                ? SpeedDial(
                    icon: Icons.add,
                    activeIcon: Icons.close,
                    children: [
                      SpeedDialChild(
                        child: const Icon(Icons.multitrack_audio),
                        label: '3 veya 4 kişilik hızlı oda oluştur',
                        onTap: _createQuickVoiceRoom,
                      ),
                    ],
                  )
                : null,
        bottomNavigationBar: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          currentIndex: selected,
          onTap: _selectTab,
          backgroundColor: const Color(0xFF130B20),
          selectedItemColor: const Color(0xFFC18AFF),
          unselectedItemColor: const Color(0xFF9585A8),
          elevation: 0,
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w800),
          unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.groups_rounded), label: 'Gruplar'),
            BottomNavigationBarItem(icon: Icon(Icons.play_circle_outline_rounded), label: 'Videolar'),
            BottomNavigationBarItem(icon: Icon(Icons.favorite_rounded), label: 'Eşleşme'),
            BottomNavigationBarItem(icon: Icon(Icons.graphic_eq_rounded), label: 'ALPHA Odalar'),
            BottomNavigationBarItem(icon: Icon(Icons.forum_rounded), label: 'Mesajlar'),
            BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profil'),
          ],
        ),
      ),
    );
  }
}
