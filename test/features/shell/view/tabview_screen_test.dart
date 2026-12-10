import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/auth/data/repositories/auth_repository.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/profile/view/pages/profile_page.dart';
import 'package:resonate/features/rooms/data/live_rooms.dart';
import 'package:resonate/features/rooms/data/upcoming_rooms.dart';
import 'package:resonate/features/rooms/view/pages/create_room_page.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';
import 'package:resonate/features/shell/view/pages/tabview_screen.dart';
import 'package:resonate/features/shell/viewmodel/tabview_notifier.dart';
import 'package:resonate/features/stories/data/explore_stories.dart';
import 'package:resonate/features/stories/view/pages/short_video_feed_page.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:resonate/utils/ui_sizes.dart';

import '../../rooms/rooms_test_helpers.dart';
import '../../stories/view/stories_test_helpers.dart';

class StubTabView extends TabView {
  StubTabView(this.initial);
  final int initial;
  final List<int> setIndexCalls = [];

  @override
  int build() => initial;

  @override
  void setIndex(int index) {
    setIndexCalls.add(index);
    state = index;
  }
}

void main() {
  late StubTabView tabView;
  late FakeGetStorage storage;
  late GoRouter router;

  setUp(() {
    storage = FakeGetStorage();
    router = GoRouter(
      initialLocation: RoutePaths.tabview,
      routes: [
        GoRoute(path: RoutePaths.tabview, builder: (_, _) => const TabViewScreen()),
        GoRoute(path: RoutePaths.createStoryScreen, builder: (_, _) => const Scaffold(body: Text('create story'))),
        GoRoute(path: RoutePaths.emailVerification, builder: (_, _) => const Scaffold(body: Text('verify email'))),
      ],
    );
  });

  tearDown(() => router.dispose());

  Future<void> pumpTabView(
    WidgetTester tester, {
    int internalIndex = 0,
    int bottomTab = 0,
    bool emailVerified = true,
  }) async {
    tester.view.physicalSize = const Size(1200, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await storage.write('callReliabilityAsked', true);
    tabView = StubTabView(internalIndex);
    final container = ProviderContainer(
      overrides: [
        ...firebaseOverrides(),
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(
            AuthState.authenticated(fakeAuthUser(uid: 'me', profileImageUrl: null, profileImageID: null, isEmailVerified: emailVerified)),
          ),
        ),
        getStorageBoxProvider.overrideWithValue(storage),
        tabViewProvider.overrideWith(() => tabView),
        liveRoomsProvider.overrideWith(() => FakeLiveRooms()),
        upcomingRoomsProvider.overrideWith(FakeUpcomingRooms.new),
        exploreStoriesProvider.overrideWith(() => FakeExploreStories(Future.value(const []))),
        ...activityStatusOverrides(),
        ...achievementOverrides(),
      ],
    );
    addTearDown(container.dispose);
    await container.read(authSessionProvider.future);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en')],
          builder: (context, child) {
            UiSizes.init(context);
            return child!;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    const tabs = ['Gruplar', 'Videolar', 'Eşleşme', 'ALPHA Odalar', 'Mesajlar', 'Profil'];
    if (bottomTab != 0) {
      await tester.tap(find.text(tabs[bottomTab]).last);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('opens on the group room hub', (tester) async {
    await pumpTabView(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Grup Sohbet'), findsOneWidget);
    expect(find.text('ALPHA Odalar'), findsNWidgets(2));
  });

  testWidgets('the former Channels tab opens the vertical video feed', (tester) async {
    await pumpTabView(tester, bottomTab: 1);
    expect(find.byType(ShortVideoFeedPage), findsOneWidget);
    expect(find.text('Hikâyen'), findsOneWidget);
    expect(find.text('VİDEO'), findsOneWidget);
  });

  testWidgets('the own-story bubble opens photo and video story choices', (tester) async {
    await pumpTabView(tester, bottomTab: 1);
    await tester.tap(find.text('Hikâyen'));
    await tester.pumpAndSettle();
    expect(find.text('Fotoğraf hikâyesi'), findsOneWidget);
    expect(find.text('Video hikâyesi'), findsOneWidget);
  });

  testWidgets('the Rooms tab exposes the audio-room action', (tester) async {
    await pumpTabView(tester, bottomTab: 3);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('3 veya 4 kişilik hızlı oda oluştur'), findsOneWidget);
  });

  testWidgets('quick room action skips the manual room form', (tester) async {
    await pumpTabView(tester, bottomTab: 3);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 veya 4 kişilik hızlı oda oluştur'));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    expect(tabView.setIndexCalls, isNot(contains(2)));
    expect(find.byType(CreateRoomPage), findsNothing);
  });

  testWidgets('the call tab opens Pair Chat', (tester) async {
    await pumpTabView(tester, bottomTab: 2);
    expect(find.byType(PairChatHubPage), findsOneWidget);
  });

  testWidgets('the profile tab opens the profile page', (tester) async {
    await pumpTabView(tester, bottomTab: 5);
    expect(find.byType(ProfilePage), findsOneWidget);
  });

  testWidgets('the create tab refuses system back navigation', (tester) async {
    await pumpTabView(tester, internalIndex: 2);
    expect(find.byType(CreateRoomPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CreateRoomPage), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}
