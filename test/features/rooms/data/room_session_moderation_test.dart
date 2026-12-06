import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/room_session.dart';
import 'package:resonate/features/rooms/model/participant.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';
import '../rooms_test_helpers.dart';
import 'fake_moderation_functions.dart';

const _roomId = 'room-1';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;
  late FakeRoomModerationFunctions moderationFunctions;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    moderationFunctions = FakeRoomModerationFunctions(firestore);
    await firestore.collection('rooms').doc(_roomId).set({
      'name': 'Room',
      'description': '',
      'ownerUid': 'me',
      'capacity': 4,
      'participantCount': 2,
      'isPrivate': false,
      'createdAt': DateTime.now(),
      'updatedAt': DateTime.now(),
      'status': 'live',
      'tags': <String>[],
      'reportedUsers': <String>[],
    });
    for (final uid in ['me', 'guest']) {
      await firestore.collection('users').doc(uid).set({
        'uid': uid,
        'email': '$uid@example.com',
        'displayName': uid,
        'profileImageUrl': '',
      });
      await firestore
          .collection('rooms')
          .doc(_roomId)
          .collection('participants')
          .doc(uid)
          .set({
            'uid': uid,
            'isAdmin': uid == 'me',
            'isModerator': uid == 'me',
            'isSpeaker': uid == 'me',
            'isMicOn': false,
            'hasRequestedToBeSpeaker': false,
          });
    }
  });

  Future<ProviderContainer> open() async {
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: functions,
      firestore: firestore,
      firebaseFunctions: moderationFunctions,
    );
    final room = fakeAppwriteRoom(id: _roomId, myDocId: 'me');
    container.listen(roomSessionProvider(room), (_, _) {});
    await container.read(roomSessionProvider(room).future);
    return container;
  }

  Future<void> flush() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('mic and raised hand state are written to the Firestore participant', () async {
    final container = await open();
    final room = fakeAppwriteRoom(id: _roomId, myDocId: 'me');
    final notifier = container.read(roomSessionProvider(room).notifier);

    await notifier.turnOnMic(room);
    await notifier.raiseHand(room);

    final me = (await firestore
            .collection('rooms')
            .doc(_roomId)
            .collection('participants')
            .doc('me')
            .get())
        .data()!;
    expect(me['isMicOn'], true);
    expect(me['hasRequestedToBeSpeaker'], true);
  });

  test('owner changes participant role through the trusted callable', () async {
    final container = await open();
    final room = fakeAppwriteRoom(id: _roomId, myDocId: 'me');
    final guest = container
        .read(roomSessionProvider(room))
        .value!
        .participants
        .firstWhere((participant) => participant.uid == 'guest');

    await container
        .read(roomSessionProvider(room).notifier)
        .setRole(room, guest, ParticipantRole.moderator);
    await flush();

    final updated = (await firestore
            .collection('rooms')
            .doc(_roomId)
            .collection('participants')
            .doc('guest')
            .get())
        .data()!;
    expect(updated['isModerator'], true);
    expect(updated['isSpeaker'], true);
    expect(moderationFunctions.calls, hasLength(1));
    final call = moderationFunctions.calls.single;
    expect(call.name, 'moderateRoomParticipant');
    // Compare the callable payload field-by-field. The matcher can otherwise
    // compare the nested map wrapper by identity and report a false mismatch.
    expect(call.data['roomId'], _roomId);
    expect(call.data['targetUid'], 'guest');
    expect(call.data['action'], 'moderator');
    expect(call.data.keys.toSet(), {
      'roomId',
      'targetUid',
      'action',
    });
  });

  test('kicking a participant uses the trusted callable and removes membership', () async {
    final container = await open();
    final room = fakeAppwriteRoom(id: _roomId, myDocId: 'me');
    final guest = Participant(
      uid: 'guest',
      email: 'guest@example.com',
      name: 'guest',
      dpUrl: '',
      isAdmin: false,
      isMicOn: false,
      isModerator: false,
      isSpeaker: false,
      hasRequestedToBeSpeaker: false,
    );

    await container
        .read(roomSessionProvider(room).notifier)
        .kickOutParticipant(room, guest);
    await flush();

    expect(
      (await firestore
              .collection('rooms')
              .doc(_roomId)
              .collection('participants')
              .doc('guest')
              .get())
          .exists,
      false,
    );
    expect(
      (await firestore.collection('rooms').doc(_roomId).get())
          .data()?['participantCount'],
      1,
    );
    expect(moderationFunctions.calls.single.name, 'moderateRoomParticipant');
    expect(moderationFunctions.calls.single.data, {
      'roomId': _roomId,
      'targetUid': 'guest',
      'action': 'kick',
    });
  });
}
