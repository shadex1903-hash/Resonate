import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/friends/data/friend_call_coordinator.dart';
import 'package:resonate/utils/enums/friend_request_status.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  test('server-side call block does not create a Firestore call', () async {
    final firestore = FakeFirebaseFirestore();
    final functions = MockFunctions();
    final response = MockExecution();
    when(response.responseStatusCode).thenReturn(200);
    when(response.responseBody).thenReturn('{"blocked":true,"reason":"dnd"}');
    when(functions.createExecution(
      functionId: anyNamed('functionId'),
      body: anyNamed('body'),
    )).thenAnswer((_) async => response);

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

    await expectLater(
      container.read(friendCallCoordinatorProvider.notifier).startCall(friend),
      throwsA(anything),
    );
    final calls = await firestore.collection('friendCalls').get();
    expect(calls.docs, hasLength(1));
    expect(calls.docs.single.data()['callStatus'], 'declined');
  });
}
