import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/data/friends.dart';
import 'package:resonate/features/friends/model/friends_state.dart';
import 'package:resonate/features/activity_status/data/user_activity_status.dart';
import 'package:resonate/utils/enums/activity_status.dart';

import '../../../helpers/test_root_container.dart';

class FakeFriends extends FriendsNotifier {
  FakeFriends(this.initial);

  final FriendsState initial;

  @override
  Future<FriendsState> build() async => initial;
}

void main() {
  late FakeFirebaseFirestore firestore;

  final friendsState = FriendsState(
    friends: [
      fakeFriendsModel(docId: 'friend-1', senderId: 'me', recieverId: 'them-1'),
      fakeFriendsModel(docId: 'friend-2', senderId: 'them-2', recieverId: 'me'),
    ],
    friendRequests: [
      fakeFriendsModel(docId: 'friend-3', senderId: 'them-3', recieverId: 'me'),
    ],
  );

  ProviderContainer makeContainer({FriendsState? friends}) {
    final container = ProviderContainer(
      overrides: [
        firestoreProvider.overrideWithValue(firestore),
        currentUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
        friendsProvider.overrideWith(
          () => FakeFriends(friends ?? friendsState),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<void> seedStatuses() async {
    for (final entry in {
      'them-1': 'online',
      'them-2': 'dnd',
      'them-3': 'invisible',
    }.entries) {
      await firestore.collection('users').doc(entry.key).set({
        'uid': entry.key,
        'activityStatus': entry.value,
      });
    }
  }

  Future<void> flush() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  test('is empty until the friends list resolves', () {
    final container = makeContainer(
      friends: FriendsState(friends: [], friendRequests: []),
    );
    expect(container.read(userActivityStatusProvider), isEmpty);
  });

  test('loads the status of friends and maps invisible to offline', () async {
    await seedStatuses();
    final container = makeContainer();
    await container.read(friendsProvider.future);
    container.read(userActivityStatusProvider);
    await flush();

    expect(container.read(userActivityStatusProvider), {
      'them-1': ActivityStatus.online,
      'them-2': ActivityStatus.dnd,
      'them-3': ActivityStatus.offline,
    });
  });

  test('applies live Firestore activity status updates for tracked friends', () async {
    await seedStatuses();
    final container = makeContainer();
    await container.read(friendsProvider.future);
    container.read(userActivityStatusProvider);
    await flush();

    await firestore.collection('users').doc('them-1').update({
      'activityStatus': 'inroom',
    });
    await flush();

    expect(
      container.read(userActivityStatusProvider)['them-1'],
      ActivityStatus.inRoom,
    );
  });

  test('maps a live invisible status to offline', () async {
    await seedStatuses();
    final container = makeContainer();
    await container.read(friendsProvider.future);
    container.read(userActivityStatusProvider);
    await flush();

    await firestore.collection('users').doc('them-1').update({
      'activityStatus': 'invisible',
    });
    await flush();

    expect(
      container.read(userActivityStatusProvider)['them-1'],
      ActivityStatus.offline,
    );
  });

  test('ignores updates for people who are not friends', () async {
    await seedStatuses();
    await firestore.collection('users').doc('stranger').set({
      'uid': 'stranger',
      'activityStatus': 'dnd',
    });
    final container = makeContainer();
    await container.read(friendsProvider.future);
    container.read(userActivityStatusProvider);
    await flush();

    await firestore.collection('users').doc('stranger').update({
      'activityStatus': 'online',
    });
    await flush();

    expect(
      container.read(userActivityStatusProvider).containsKey('stranger'),
      false,
    );
  });

  test('statusOf reads the current cache', () async {
    await seedStatuses();
    final container = makeContainer();
    await container.read(friendsProvider.future);
    container.read(userActivityStatusProvider);
    await flush();

    expect(
      container.read(userActivityStatusProvider.notifier).statusOf('them-2'),
      ActivityStatus.dnd,
    );
    expect(
      container.read(userActivityStatusProvider.notifier).statusOf('nobody'),
      isNull,
    );
  });
}
