import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/live_rooms.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;

  Future<void> seedRoom(
    String id, {
    String name = 'Room',
    int count = 1,
    List<String> reportedUsers = const [],
  }) async {
    await firestore.collection('rooms').doc(id).set({
      'name': name,
      'description': '',
      'ownerUid': 'me',
      'capacity': 4,
      'participantCount': count,
      'isPrivate': false,
      'createdAt': Timestamp.now(),
      'updatedAt': Timestamp.now(),
      'status': 'live',
      'tags': <String>[],
      'reportedUsers': reportedUsers,
    });
  }

  Future<ProviderContainer> open() async {
    return installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: functions,
      firestore: firestore,
    );
  }

  Future<void> flush() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
  });

  test('loads Firestore rooms and excludes rooms reported by this user', () async {
    await seedRoom('r1', name: 'Visible');
    await seedRoom('r2', name: 'Hidden', reportedUsers: ['me']);
    final container = await open();

    final rooms = await container.read(liveRoomsProvider.future);

    expect(rooms.map((room) => room.id), ['r1']);
    expect(rooms.single.name, 'Visible');
  });

  test('refresh reads the latest Firestore room collection', () async {
    await seedRoom('r1');
    final container = await open();
    await container.read(liveRoomsProvider.future);

    await seedRoom('r2', name: 'Added');
    await container.read(liveRoomsProvider.notifier).refresh();

    expect(
      container.read(liveRoomsProvider).value!.map((room) => room.id),
      containsAll(['r1', 'r2']),
    );
  });

  test('Firestore snapshots add, update and remove rooms in real time', () async {
    await seedRoom('r1', name: 'Before', count: 1);
    final container = await open();
    await container.read(liveRoomsProvider.future);

    await seedRoom('r2', name: 'New');
    await flush();
    expect(
      container.read(liveRoomsProvider).value!.map((room) => room.id),
      containsAll(['r1', 'r2']),
    );

    await firestore.collection('rooms').doc('r1').update({
      'name': 'After',
      'participantCount': 3,
    });
    await flush();
    final updated = container.read(liveRoomsProvider).value!
        .firstWhere((room) => room.id == 'r1');
    expect(updated.name, 'After');
    expect(updated.totalParticipants, 3);

    await firestore.collection('rooms').doc('r2').delete();
    await flush();
    expect(
      container.read(liveRoomsProvider).value!.map((room) => room.id),
      ['r1'],
    );
  });

  test('a room newly reported by this user is removed from the list', () async {
    await seedRoom('r1');
    final container = await open();
    await container.read(liveRoomsProvider.future);

    await firestore.collection('rooms').doc('r1').update({
      'reportedUsers': ['me'],
    });
    await flush();

    expect(container.read(liveRoomsProvider).value, isEmpty);
  });
}
