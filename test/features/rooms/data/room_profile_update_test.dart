import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/room_session.dart';
import 'package:resonate/features/rooms/model/participant.dart';

import '../../../helpers/test_root_container.dart';
import '../rooms_test_helpers.dart';

const _roomId = 'room-1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => Directory.systemTemp.path,
      );
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<void> seedUser(String uid, String name) async {
    await firestore.collection('users').doc(uid).set({
      'uid': uid,
      'email': '$uid@test.com',
      'displayName': name,
      'profileImageUrl': 'https://img/$uid-old.png',
    });
  }

  Future<ProviderContainer> open() async {
    await firestore.collection('rooms').doc(_roomId).set({
      'name': 'Room',
      'ownerUid': 'host',
      'capacity': 4,
      'participantCount': 2,
      'status': 'live',
    });
    await seedUser('me', 'Me');
    await seedUser('u1', 'Original');
    for (final uid in ['me', 'u1']) {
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

    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      firestore: firestore,
    );
    final room = fakeAppwriteRoom(id: _roomId, isUserAdmin: false);
    container.listen(roomSessionProvider(room), (_, _) {});
    await container.read(roomSessionProvider(room).future);
    return container;
  }

  Participant participant(ProviderContainer container, String uid) {
    final room = fakeAppwriteRoom(id: _roomId, isUserAdmin: false);
    return container
        .read(roomSessionProvider(room))
        .value!
        .participants
        .firstWhere((p) => p.uid == uid);
  }

  test('a rename reaches the room without a rejoin', () async {
    final container = await open();

    await firestore.collection('users').doc('u1').update({
      'displayName': 'Renamed',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(participant(container, 'u1').name, 'Renamed');
  });

  test('a new avatar reaches the room', () async {
    final container = await open();

    await firestore.collection('users').doc('u1').update({
      'profileImageUrl': 'https://img/u1-new.png',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(participant(container, 'u1').dpUrl, 'https://img/u1-new.png');
  });

  test('a cleared avatar empties the url rather than keeping the old one', () async {
    final container = await open();

    await firestore.collection('users').doc('u1').update({
      'profileImageUrl': '',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(participant(container, 'u1').dpUrl, isEmpty);
  });

  test('my own rename updates me, not just the participant list', () async {
    final container = await open();
    final room = fakeAppwriteRoom(id: _roomId, isUserAdmin: false);

    await firestore.collection('users').doc('me').update({
      'displayName': 'My New Name',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(container.read(roomSessionProvider(room)).value!.me.name, 'My New Name');
    expect(participant(container, 'me').name, 'My New Name');
  });

  test('a stranger editing their profile leaves the room untouched', () async {
    final container = await open();
    await seedUser('stranger', 'Stranger');

    await firestore.collection('users').doc('stranger').update({
      'displayName': 'Irrelevant',
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(participant(container, 'u1').name, 'Original');
    expect(participant(container, 'me').name, 'Me');
  });

  test('a payload without profile fields changes nothing', () async {
    final container = await open();

    await firestore.collection('users').doc('u1').update({
      'updatedAt': DateTime.utc(2026, 1, 1),
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(participant(container, 'u1').name, 'Original');
    expect(participant(container, 'u1').dpUrl, 'https://img/u1-old.png');
  });
}
