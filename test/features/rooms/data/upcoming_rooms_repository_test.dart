import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/rooms/data/repositories/upcoming_rooms_repository.dart';

import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;
  late UpcomingRoomsRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    repo = UpcomingRoomsRepository(firestore: firestore, functions: functions);
  });

  Future<void> seedRoom(String id, {String creatorUid = 'host'}) async {
    await firestore.collection('upcomingRooms').doc(id).set({
      'name': 'Upcoming $id',
      'scheduledDateTime': DateTime.utc(2027, 1, 1).toIso8601String(),
      'tags': ['music'],
      'description': 'Description',
      'creatorUid': creatorUid,
      'isTime': false,
      'createdAt': DateTime.now(),
      'updatedAt': DateTime.now(),
    });
  }

  test('loads scheduled rooms and subscriber state from Firestore', () async {
    await seedRoom('u1');
    await firestore
        .collection('upcomingRooms')
        .doc('u1')
        .collection('subscribers')
        .doc('me')
        .set({'userID': 'me', 'userProfileUrl': 'https://example.com/me.png'});

    final rooms = await repo.loadUpcoming(
      userUid: 'me',
      hiddenRoomIds: const {},
    );

    expect(rooms, hasLength(1));
    expect(rooms.single.id, 'u1');
    expect(rooms.single.hasUserSubscribed, true);
    expect(rooms.single.totalSubscriberCount, 1);
  });

  test('creates a scheduled room in Firestore', () async {
    await repo.createUpcomingRoom(
      name: 'New room',
      description: 'Soon',
      tags: ['music'],
      scheduledDateTime: DateTime.utc(2027, 2, 1).toIso8601String(),
      creatorUid: 'me',
    );

    final rooms = await firestore.collection('upcomingRooms').get();
    expect(rooms.docs, hasLength(1));
    expect(rooms.docs.single.data()['creatorUid'], 'me');
  });

  test('subscribes and unsubscribes using the user uid as document id', () async {
    await seedRoom('u1');
    await repo.addSubscriber(
      upcomingRoomId: 'u1',
      userUid: 'me',
      profileImageUrl: 'https://example.com/me.png',
    );
    expect(
      (await firestore
              .collection('upcomingRooms')
              .doc('u1')
              .collection('subscribers')
              .doc('me')
              .get())
          .exists,
      true,
    );

    await repo.removeSubscriber(upcomingRoomId: 'u1', userUid: 'me');
    expect(
      (await firestore
              .collection('upcomingRooms')
              .doc('u1')
              .collection('subscribers')
              .doc('me')
              .get())
          .exists,
      false,
    );
  });

  test('deletes a scheduled room and all subscriber documents', () async {
    await seedRoom('u1');
    await firestore
        .collection('upcomingRooms')
        .doc('u1')
        .collection('subscribers')
        .doc('me')
        .set({'userID': 'me'});

    await repo.deleteUpcomingRoom('u1');

    expect((await firestore.collection('upcomingRooms').doc('u1').get()).exists, false);
    expect(
      (await firestore
              .collection('upcomingRooms')
              .doc('u1')
              .collection('subscribers')
              .get())
          .docs,
      isEmpty,
    );
  });
}
