import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/room_chat.dart';
import 'package:resonate/features/rooms/model/room_message.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFunctions functions;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    functions = MockFunctions();
  });

  Future<dynamic> install() => installTestRootContainer(
    authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
    functions: functions,
    firestore: firestore,
  );

  test('build loads room messages from Firestore', () async {
    await firestore.collection('rooms').doc('room-1').collection('messages').doc('m1').set({
      'roomId': 'room-1',
      'messageId': 'm1',
      'creatorId': 'other',
      'creatorUsername': 'other',
      'creatorName': 'Other',
      'creatorImgUrl': '',
      'hasValidTag': false,
      'index': 0,
      'isEdited': false,
      'content': 'hello',
      'creationDateTime': DateTime.now().toUtc().toIso8601String(),
      'isDeleted': false,
    });

    final container = await install();
    final messages = await container
        .read(roomChatMessagesProvider('room-1', 'Room 1', false).future);

    expect(messages, hasLength(1));
    expect(messages.single.messageId, 'm1');
  });

  test('sendMessage persists to Firestore and marks message sent', () async {
    final container = await install();
    final provider = roomChatMessagesProvider('room-1', 'Room 1', false);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);

    final sent = await container.read(provider.notifier).sendMessage(content: 'Hi');

    expect(sent, true);
    final messages = container.read(provider).value!;
    expect(messages, hasLength(1));
    expect(messages.single.content, 'Hi');
    expect(messages.single.status, RoomMessageStatus.sent);

    final stored = await firestore
        .collection('rooms')
        .doc('room-1')
        .collection('messages')
        .get();
    expect(stored.docs, hasLength(1));
    expect(stored.docs.single.data()['content'], 'Hi');
  });

  test('Firestore message stream does not duplicate optimistic sends', () async {
    final container = await install();
    final provider = roomChatMessagesProvider('room-1', 'Room 1', false);
    container.listen(provider, (_, _) {});
    await container.read(provider.future);

    await container.read(provider.notifier).sendMessage(content: 'Hi');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final messages = container.read(provider).value!;
    expect(messages, hasLength(1));
    expect(messages.single.content, 'Hi');
  });
}
