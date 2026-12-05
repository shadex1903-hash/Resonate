import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/room_session.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';
import '../rooms_test_helpers.dart';

const _roomId = 'room-1';

Future<void> seedParticipants(FakeFirebaseFirestore firestore, int count) async {
  await firestore.collection('rooms').doc(_roomId).set({
    'name': 'Room',
    'description': '',
    'ownerUid': 'me',
    'capacity': 4,
    'participantCount': count,
    'isPrivate': false,
    'createdAt': DateTime.now(),
    'updatedAt': DateTime.now(),
    'status': 'live',
    'tags': <String>[],
    'reportedUsers': <String>[],
  });
  for (var i = 0; i < count; i++) {
    final uid = 'u$i';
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
          'isAdmin': false,
          'isModerator': false,
          'isSpeaker': false,
          'isMicOn': false,
          'hasRequestedToBeSpeaker': false,
        });
  }
}

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
  });

  Future<ProviderContainer> open({
    required FakeActivityRecorder recorder,
    required bool isAdmin,
    required int count,
  }) async {
    await seedParticipants(firestore, count);
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: functions,
      firestore: firestore,
      activityRecorder: recorder,
    );
    final room = fakeAppwriteRoom(id: _roomId, isUserAdmin: isAdmin);
    container.listen(roomSessionProvider(room), (_, _) {});
    await container.read(roomSessionProvider(room).future);
    return container;
  }

  test('host asks for room credit after the threshold is reached', () async {
    final recorder = FakeActivityRecorder();
    await open(recorder: recorder, isAdmin: true, count: 6);
    expect(recorder.roomCredits, [_roomId]);
  });

  test('host below the threshold does not ask for credit', () async {
    final recorder = FakeActivityRecorder();
    await open(recorder: recorder, isAdmin: true, count: 5);
    expect(recorder.roomCredits, isEmpty);
  });

  test('listener does not ask for credit even in a large room', () async {
    final recorder = FakeActivityRecorder();
    await open(recorder: recorder, isAdmin: false, count: 10);
    expect(recorder.roomCredits, isEmpty);
  });
}
