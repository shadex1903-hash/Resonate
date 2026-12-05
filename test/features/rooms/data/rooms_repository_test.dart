import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/core/services/room_join_service.dart';

import '../../../helpers/test_root_container.mocks.dart';
import 'fake_moderation_functions.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;
  late FakeRoomModerationFunctions moderationFunctions;
  late RoomsRepository repo;

  Future<void> seedRoom(
    String id, {
    String ownerUid = 'owner',
    int count = 2,
    List<String> reportedUsers = const [],
  }) async {
    await firestore.collection('rooms').doc(id).set({
      'name': 'Room $id',
      'description': 'Description',
      'ownerUid': ownerUid,
      'capacity': 4,
      'participantCount': count,
      'isPrivate': false,
      'createdAt': DateTime.now(),
      'updatedAt': DateTime.now(),
      'status': 'live',
      'tags': ['chat'],
      'reportedUsers': reportedUsers,
    });
  }

  Future<void> seedUser(String uid, {String name = 'Member'}) async {
    await firestore.collection('users').doc(uid).set({
      'uid': uid,
      'email': '$uid@example.com',
      'displayName': name,
      'profileImageUrl': 'https://example.com/$uid.png',
    });
  }

  Future<void> seedParticipant(
    String roomId,
    String uid, {
    bool admin = false,
  }) async {
    await firestore
        .collection('rooms')
        .doc(roomId)
        .collection('participants')
        .doc(uid)
        .set({
          'uid': uid,
          'isAdmin': admin,
          'isModerator': admin,
          'isSpeaker': admin,
          'isMicOn': false,
          'hasRequestedToBeSpeaker': false,
        });
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    moderationFunctions = FakeRoomModerationFunctions(firestore);
    repo = RoomsRepository(
      firestore: firestore,
      functions: functions,
      firebaseFunctions: moderationFunctions,
      roomJoin: RoomJoinService(functions: functions),
    );
  });

  test('loads Firestore rooms and hides rooms reported by current user', () async {
    await seedRoom('visible');
    await seedRoom('hidden', reportedUsers: ['me']);

    final rooms = await repo.loadRooms('me');

    expect(rooms.map((room) => room.id), ['visible']);
    expect(rooms.single.isUserAdmin, false);
  });

  test('gets a room by document id and maps owner role', () async {
    await seedRoom('r1', ownerUid: 'me');

    final room = await repo.getRoomById('r1', 'me');

    expect(room, isNotNull);
    expect(room!.id, 'r1');
    expect(room.isUserAdmin, true);
    expect(room.totalParticipants, 2);
  });

  test('loads participants joined with Firebase user profiles', () async {
    await seedRoom('r1');
    await seedUser('me', name: 'Host');
    await seedUser('guest', name: 'Guest');
    await seedParticipant('r1', 'me', admin: true);
    await seedParticipant('r1', 'guest');

    final participants = await repo.loadParticipants('r1');

    expect(participants.map((p) => p.name), ['Host', 'Guest']);
    expect(participants.first.isAdmin, true);
    expect(participants.last.email, 'guest@example.com');
  });

  test('participant updates write to Firestore and removals use trusted moderation', () async {
    await seedRoom('r1');
    await seedUser('guest');
    await seedParticipant('r1', 'guest');

    await repo.updateParticipantDoc(
      roomId: 'r1',
      docId: 'guest',
      data: {'isSpeaker': true},
    );
    expect(
      (await firestore
              .collection('rooms')
              .doc('r1')
              .collection('participants')
              .doc('guest')
              .get())
          .data()?['isSpeaker'],
      true,
    );

    await repo.kickParticipant('guest', roomId: 'r1');
    expect(
      (await firestore
              .collection('rooms')
              .doc('r1')
              .collection('participants')
              .doc('guest')
              .get())
          .exists,
      false,
    );
    expect(
      (await firestore.collection('rooms').doc('r1').get())
          .data()?['participantCount'],
      1,
    );
    expect(
      (await firestore.collection('rooms').doc('r1').collection('kickedUsers').doc('guest').get()).exists,
      true,
    );
    expect((await firestore.collection('users').doc('guest').get()).exists, true);
    expect(moderationFunctions.calls.single.name, 'moderateRoomParticipant');
    expect(moderationFunctions.calls.single.data, {
      'roomId': 'r1',
      'targetUid': 'guest',
      'action': 'kick',
    });
  });

  test('leaving decrements membership and removes the participant', () async {
    await seedRoom('r1', count: 2);
    await seedParticipant('r1', 'guest');

    await repo.leaveRoom(roomId: 'r1', userId: 'guest');

    expect(
      (await firestore
              .collection('rooms')
              .doc('r1')
              .collection('participants')
              .doc('guest')
              .get())
          .exists,
      false,
    );
    expect(
      (await firestore.collection('rooms').doc('r1').get())
          .data()?['participantCount'],
      1,
    );
  });
}
