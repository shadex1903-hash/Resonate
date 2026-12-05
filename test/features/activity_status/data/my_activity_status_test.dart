import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/widgets.dart' hide Row;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/core/providers/app_lifecycle_provider.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/auth/model/auth_user.dart';
import 'package:resonate/features/activity_status/data/my_activity_status.dart';
import 'package:resonate/features/live_audio/data/services/livekit_controller.dart';
import 'package:resonate/utils/enums/activity_status.dart';

import '../../../helpers/test_root_container.dart';

class FakeAppLifecycle extends AppLifecycle {
  FakeAppLifecycle([this.initial = AppLifecycleState.resumed]);

  final AppLifecycleState initial;

  @override
  AppLifecycleState build() => initial;

  void emit(AppLifecycleState next) => state = next;
}

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<String?> storedStatus() async =>
      (await firestore.collection('users').doc('me').get())
          .data()?['activityStatus'] as String?;

  ProviderContainer makeContainer({
    bool signedIn = true,
    AuthUser? user,
    AppLifecycleState lifecycle = AppLifecycleState.resumed,
  }) {
    final container = ProviderContainer(
      overrides: [
        firestoreProvider.overrideWithValue(firestore),
        currentUserProvider.overrideWithValue(
          signedIn ? (user ?? fakeAuthUser(uid: 'me')) : null,
        ),
        liveKitControllerProvider.overrideWith(FakeLiveKitController.new),
        appLifecycleProvider.overrideWith(() => FakeAppLifecycle(lifecycle)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(myActivityStatusProvider, (_, _) {}, fireImmediately: true);
    return container;
  }

  Future<void> flush() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  group('sign-in state', () {
    test('reports offline and writes nothing without a signed-in user', () async {
      final container = makeContainer(signedIn: false);
      expect(container.read(myActivityStatusProvider), ActivityStatus.offline);
      await flush();
      expect(await storedStatus(), isNull);
    });

    test('publishes online for a signed-in user', () async {
      final container = makeContainer();
      expect(container.read(myActivityStatusProvider), ActivityStatus.online);
      await flush();
      expect(await storedStatus(), 'online');
    });

    test('restores a deliberate dnd status from Firebase', () async {
      await firestore.collection('users').doc('me').set({
        'uid': 'me',
        'activityStatus': 'dnd',
      });
      final container = makeContainer();
      await flush();

      expect(container.read(myActivityStatusProvider), ActivityStatus.dnd);
      expect(await storedStatus(), 'dnd');
    });

    test('replaces stale in-room status with online after restart', () async {
      await firestore.collection('users').doc('me').set({
        'uid': 'me',
        'activityStatus': 'inroom',
      });
      final container = makeContainer();
      await flush();

      expect(container.read(myActivityStatusProvider), ActivityStatus.online);
      expect(await storedStatus(), 'online');
    });
  });

  test('user-selected status is written to Firebase', () async {
    final container = makeContainer();
    await flush();

    await container
        .read(myActivityStatusProvider.notifier)
        .setStatus(ActivityStatus.invisible);

    expect(container.read(myActivityStatusProvider), ActivityStatus.invisible);
    expect(await storedStatus(), 'invisible');
  });

  test('joining and leaving a room updates Firebase activity status', () async {
    final container = makeContainer();
    await flush();

    await container
        .read(liveKitControllerProvider.notifier)
        .connect(liveKitUri: 'uri', roomToken: 'token');
    await flush();
    expect(container.read(myActivityStatusProvider), ActivityStatus.inRoom);
    expect(await storedStatus(), 'inroom');

    await container.read(liveKitControllerProvider.notifier).disconnect();
    await flush();
    expect(container.read(myActivityStatusProvider), ActivityStatus.online);
    expect(await storedStatus(), 'online');
  });

  test('backgrounding an online user publishes offline', () async {
    final container = makeContainer();
    await flush();

    final lifecycle =
        container.read(appLifecycleProvider.notifier) as FakeAppLifecycle;
    lifecycle.emit(AppLifecycleState.paused);
    await flush();

    expect(container.read(myActivityStatusProvider), ActivityStatus.offline);
    expect(await storedStatus(), 'offline');
  });
}
