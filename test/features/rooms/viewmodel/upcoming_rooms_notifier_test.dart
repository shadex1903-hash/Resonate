import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/upcoming_rooms.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;

  Future<void> seedRoom(String id) async {
    await firestore.collection('upcomingRooms').doc(id).set({
      'name': 'Room $id',
      'scheduledDateTime': DateTime.utc(2027, 1, 1).toIso8601String(),
      'tags': <String>[],
      'description': '',
      'creatorUid': 'me',
      'isTime': false,
      'createdAt': DateTime.now(),
      'updatedAt': DateTime.now(),
    });
  }

  Future<dynamic> install({FakeGetStorage? storage}) => installTestRootContainer(
    authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
    functions: functions,
    firestore: firestore,
    getStorageBox: storage ?? FakeGetStorage(),
  );

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
  });

  test('loads upcoming rooms from Firestore', () async {
    await seedRoom('u1');
    await seedRoom('u2');
    final container = await install();

    final rooms = await container.read(upcomingRoomsProvider.future);

    expect(rooms.map((room) => room.id), ['u1', 'u2']);
  });

  test('subscribe and unsubscribe refresh the subscriber state', () async {
    await seedRoom('u1');
    final container = await install();
    await container.read(upcomingRoomsProvider.future);

    await container.read(upcomingRoomsProvider.notifier).subscribe('u1');
    expect(
      container.read(upcomingRoomsProvider).value!.single.hasUserSubscribed,
      true,
    );

    await container.read(upcomingRoomsProvider.notifier).unsubscribe('u1');
    expect(
      container.read(upcomingRoomsProvider).value!.single.hasUserSubscribed,
      false,
    );
  });

  test('delete removes scheduled room and hide only removes it locally', () async {
    await seedRoom('u1');
    await seedRoom('u2');
    final storage = FakeGetStorage();
    final container = await install(storage: storage);
    await container.read(upcomingRoomsProvider.future);

    await container.read(upcomingRoomsProvider.notifier).hideLocally('u1');
    expect(
      container.read(upcomingRoomsProvider).value!.map((room) => room.id),
      ['u2'],
    );
    expect(storage.read<List>('removed_upcoming_rooms'), ['u1']);

    await container.read(upcomingRoomsProvider.notifier).deleteUpcoming('u2');
    expect((await firestore.collection('upcomingRooms').doc('u2').get()).exists, false);
  });
}
