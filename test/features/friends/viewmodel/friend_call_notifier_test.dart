import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/friends/data/friend_call_coordinator.dart';
import 'package:resonate/features/friends/data/repositories/friend_call_repository.dart';
import 'package:resonate/utils/enums/friend_call_status.dart';
import 'package:resonate/utils/enums/friend_request_status.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;

  MockExecution execution(String body) {
    final value = MockExecution();
    when(value.responseStatusCode).thenReturn(200);
    when(value.responseBody).thenReturn(body);
    return value;
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
    when(functions.createExecution(
      functionId: anyNamed('functionId'),
      body: anyNamed('body'),
    )).thenAnswer((_) async => execution('{"blocked":false}'));
  });

  test('starting a call writes the call state to Firestore', () async {
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: functions,
      firestore: firestore,
      callKit: FakeCallKitService(),
    );
    final friend = fakeFriendsModel(
      senderId: 'me',
      recieverId: 'friend',
      requestStatus: FriendRequestStatus.accepted,
    );

    await container.read(friendCallCoordinatorProvider.notifier).startCall(friend);

    final state = container.read(friendCallCoordinatorProvider);
    expect(state.activeCall?.callStatus, FriendCallStatus.waiting);
    final calls = await firestore.collection('friendCalls').get();
    expect(calls.docs, hasLength(1));
    expect(calls.docs.single.data()['callerUid'], 'me');
    expect(calls.docs.single.data()['recieverUid'], 'friend');
  });

  test('a changed call status arrives through the Firestore listener', () async {
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: functions,
      firestore: firestore,
      callKit: FakeCallKitService(),
    );
    final friend = fakeFriendsModel(
      senderId: 'me',
      recieverId: 'friend',
      requestStatus: FriendRequestStatus.accepted,
    );
    await container.read(friendCallCoordinatorProvider.notifier).startCall(friend);
    final call = container.read(friendCallCoordinatorProvider).activeCall!;

    await container
        .read(friendCallRepositoryProvider)
        .setCallStatus(call, FriendCallStatus.declined);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(
      container.read(friendCallCoordinatorProvider).activeCall?.callStatus,
      FriendCallStatus.declined,
    );
  });
}
