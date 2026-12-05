import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/core/services/room_join_service.dart';
import 'package:resonate/features/friends/data/repositories/friend_call_repository.dart';
import 'package:resonate/utils/enums/friend_call_status.dart';

import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;
  late FriendCallRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    repo = FriendCallRepository(
      firestore: firestore,
      functions: functions,
      roomJoin: RoomJoinService(functions: functions),
    );
  });

  test('creates, reads and updates a Firestore call record', () async {
    final call = await repo.createCall(
      callerName: 'Caller',
      recieverName: 'Receiver',
      callerUsername: 'caller',
      recieverUsername: 'receiver',
      callerUid: 'u1',
      recieverUid: 'u2',
      callerProfileImageUrl: '',
      recieverProfileImageUrl: '',
      livekitRoomId: 'live-room',
    );

    expect((await repo.getCall(call.docId)).callStatus, FriendCallStatus.waiting);
    final connected = await repo.setCallStatus(call, FriendCallStatus.connected);
    expect(connected.callStatus, FriendCallStatus.connected);
    expect((await repo.getCall(call.docId)).callStatus, FriendCallStatus.connected);
  });

  test('call stream emits Firestore document changes', () async {
    final call = await repo.createCall(
      callerName: 'Caller',
      recieverName: 'Receiver',
      callerUsername: 'caller',
      recieverUsername: 'receiver',
      callerUid: 'u1',
      recieverUid: 'u2',
      callerProfileImageUrl: '',
      recieverProfileImageUrl: '',
      livekitRoomId: 'live-room',
    );
    final emitted = <String?>[];
    final sub = repo.callStream(call.docId).listen((snapshot) {
      emitted.add(snapshot.data()?['callStatus'] as String?);
    });

    await repo.setCallStatus(call, FriendCallStatus.connected);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();

    expect(emitted, contains('connected'));
  });
}
