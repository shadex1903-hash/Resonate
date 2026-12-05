import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/friends/data/repositories/friends_repository.dart';
import 'package:resonate/utils/enums/friend_request_status.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;
  late FriendsRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    repo = FriendsRepository(firestore: firestore, functions: functions);
  });

  test('sends a friend request and loads it for both participants', () async {
    final sender = fakeAuthUser(uid: 'sender', userName: 'sendername');
    final request = await repo.sendFriendRequest(
      sender: sender,
      recieverId: 'receiver',
      recieverProfileImageUrl: 'https://example.com/r.png',
      recieverUsername: 'receivername',
      recieverName: 'Receiver',
      recieverRating: 4,
    );

    final senderLists = await repo.loadFriends('sender');
    final receiverLists = await repo.loadFriends('receiver');
    expect(senderLists.requests.single.docId, request.docId);
    expect(receiverLists.requests.single.recieverId, 'receiver');
  });

  test('accepts a request and moves it to the friends collection result', () async {
    final request = await repo.sendFriendRequest(
      sender: fakeAuthUser(uid: 'sender', userName: 'sendername'),
      recieverId: 'receiver',
      recieverProfileImageUrl: '',
      recieverUsername: 'receivername',
      recieverName: 'Receiver',
      recieverRating: 4,
    );

    final accepted = await repo.acceptFriendRequest(request);
    final receiverLists = await repo.loadFriends('receiver');

    expect(accepted.requestStatus, FriendRequestStatus.accepted);
    expect(receiverLists.friends.single.docId, request.docId);
    expect(receiverLists.requests, isEmpty);
  });

  test('friend stream emits Firestore query snapshots', () async {
    final counts = <int>[];
    final sub = repo.friendsStream('receiver').listen((snapshot) {
      counts.add(snapshot.docs.length);
    });
    await repo.sendFriendRequest(
      sender: fakeAuthUser(uid: 'sender'),
      recieverId: 'receiver',
      recieverProfileImageUrl: '',
      recieverUsername: 'receiver',
      recieverName: 'Receiver',
      recieverRating: 0,
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();
    expect(counts, contains(1));
  });
}
