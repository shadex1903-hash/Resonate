import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/viewmodel/create_room_notifier.dart';

import '../../../helpers/test_root_container.dart';

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  group('CreateRoomNotifier with Firebase', () {
    test('createScheduledRoom writes the upcoming room to Firestore', () async {
      final container = await installTestRootContainer(
        authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
        firestore: firestore,
      );

      final ok = await container
          .read(createRoomProvider.notifier)
          .createScheduledRoom(
            name: 'Later',
            description: 'desc',
            tags: const ['music', 'chat'],
            scheduledDateTime: '2026-12-31T10:00:00Z',
          );

      expect(ok, isTrue);
      final rooms = await firestore.collection('upcomingRooms').get();
      expect(rooms.docs, hasLength(1));
      expect(rooms.docs.single.data()['creatorUid'], 'me');
      expect(rooms.docs.single.data()['name'], 'Later');
      expect(rooms.docs.single.data()['tags'], ['music', 'chat']);
      expect(container.read(createRoomProvider), isFalse);
    });

    test('isValidTag accepts alphanumeric and rejects symbols', () {
      expect('flutter'.isValidTag, isTrue);
      expect('flutter_dev'.isValidTag, isTrue);
      expect('flutter dev'.isValidTag, isFalse);
      expect(''.isValidTag, isFalse);
      expect(('a' * 31).isValidTag, isFalse);
    });
  });
}
