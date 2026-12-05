import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/core/services/room_join_service.dart';
import 'package:resonate/features/friends/data/repositories/pair_chat_repository.dart';

import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;
  late PairChatRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    repo = PairChatRepository(
      firestore: firestore,
      roomJoin: RoomJoinService(functions: functions),
    );
  });

  test('creates, updates, lists and deletes pair requests in Firestore', () async {
    final id = await repo.createPairRequest(data: {
      'uid': 'me',
      'isAnonymous': false,
      'isRandom': false,
      'userName': 'me',
    });
    await repo.createPairRequest(data: {
      'uid': 'other',
      'isAnonymous': false,
      'isRandom': false,
      'userName': 'other',
    });

    final users = await repo.listOnlineUsers(excludeUid: 'me');
    expect(users, hasLength(1));
    expect(users.single.uid, 'other');

    await repo.convertRequestToRandom(id);
    final updated = await firestore.collection('pairRequests').doc(id).get();
    expect(updated.data()?['isRandom'], true);

    await repo.deletePairRequest(id);
    expect((await firestore.collection('pairRequests').doc(id).get()).exists, false);
  });

  test('active pair changes are streamed and deletable by document id', () async {
    final snapshots = <int>[];
    final sub = repo.activePairsStream('me').listen((snapshot) {
      snapshots.add(snapshot.docs.length);
    });
    await repo.createActivePair(
      uid1: 'me',
      uid2: 'other',
      userName1: 'me',
      userName2: 'other',
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final pair = (await firestore.collection('activePairs').get()).docs.single;
    await repo.deleteActivePair(pair.id);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();

    expect(snapshots, contains(1));
    expect(snapshots.last, 0);
  });
}
