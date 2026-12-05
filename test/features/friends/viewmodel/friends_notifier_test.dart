import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/friends/data/friends.dart';
import 'package:resonate/features/friends/model/friends_model.dart';
import 'package:resonate/utils/enums/friend_request_status.dart';

import '../../../helpers/test_root_container.dart';

Map<String, dynamic> _wire(FriendsModel model) => {
  ...model.toJson(),
  'users': [model.senderId, model.recieverId],
  'fromUid': model.senderId,
  'toUid': model.recieverId,
  'status': model.requestStatus.name,
};

Future<void> _seed(
  FakeFirebaseFirestore firestore,
  FriendsModel model,
) async {
  await firestore.collection('friendRequests').doc(model.docId).set(_wire(model));
}

void main() {
  late FakeFirebaseFirestore firestore;

  final accepted = fakeFriendsModel(
    docId: 'accepted',
    senderId: 'me',
    recieverId: 'friend-1',
    requestStatus: FriendRequestStatus.accepted,
  );
  final incoming = fakeFriendsModel(
    docId: 'incoming',
    senderId: 'friend-2',
    recieverId: 'me',
    requestStatus: FriendRequestStatus.sent,
  );

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<dynamic> open() => installTestRootContainer(
    authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
    firestore: firestore,
  );

  group('FriendsNotifier backed by Firestore', () {
    test('loads accepted and pending rows into separate lists', () async {
      await _seed(firestore, accepted);
      await _seed(firestore, incoming);
      final container = await open();

      final state = await container.read(friendsProvider.future);

      expect(state.friends.map((row) => row.docId), ['accepted']);
      expect(state.friendRequests.map((row) => row.docId), ['incoming']);
    });

    test('skips malformed Firestore rows without losing valid friends', () async {
      await _seed(firestore, accepted);
      await firestore.collection('friendRequests').doc('broken').set({
        'users': ['me', 'broken'],
        'senderId': 'broken',
      });
      final container = await open();

      final state = await container.read(friendsProvider.future);

      expect(state.friends, hasLength(1));
      expect(state.friends.single.docId, 'accepted');
      expect(state.friendRequests, isEmpty);
    });

    test('creates a friend request once and reflects it locally', () async {
      final container = await open();
      await container.read(friendsProvider.future);
      final notifier = container.read(friendsProvider.notifier);

      Future<void> send() => notifier.sendFriendRequest(
        recieverId: 'friend-9',
        recieverProfileImageUrl: 'https://example.com/f9.jpg',
        recieverUsername: 'friend9',
        recieverName: 'Friend Nine',
        recieverRating: 4.2,
      );
      await Future.wait([send(), send()]);

      final rows = await firestore.collection('friendRequests').get();
      expect(rows.docs, hasLength(1));
      expect(rows.docs.single.data()['fromUid'], 'me');
      expect(rows.docs.single.data()['toUid'], 'friend-9');
      expect(
        container.read(friendsProvider).value!.friendRequests,
        hasLength(1),
      );
    });

    test('accepts an incoming request and removes it from pending', () async {
      await _seed(firestore, incoming);
      final container = await open();
      await container.read(friendsProvider.future);

      await container
          .read(friendsProvider.notifier)
          .acceptFriendRequest(incoming);

      final data = (await firestore
          .collection('friendRequests')
          .doc('incoming')
          .get()).data()!;
      expect(data['status'], 'accepted');
      final state = container.read(friendsProvider).value!;
      expect(state.friends, hasLength(1));
      expect(state.friendRequests, isEmpty);
    });

    test('declines and removes a friend from Firestore', () async {
      await _seed(firestore, accepted);
      await _seed(firestore, incoming);
      final container = await open();
      await container.read(friendsProvider.future);

      await container
          .read(friendsProvider.notifier)
          .declineFriendRequest(incoming);
      await container
          .read(friendsProvider.notifier)
          .removeFriend(accepted);

      expect(
        (await firestore.collection('friendRequests').get()).docs,
        isEmpty,
      );
      final state = container.read(friendsProvider).value!;
      expect(state.friends, isEmpty);
      expect(state.friendRequests, isEmpty);
    });

    test('realtime Firestore changes refresh the friend lists', () async {
      await _seed(firestore, accepted);
      final container = await open();
      await container.read(friendsProvider.future);

      await _seed(firestore, incoming);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final state = container.read(friendsProvider).value!;
      expect(state.friendRequests, hasLength(1));
      expect(state.friendRequests.single.docId, 'incoming');
    });
  });
}
