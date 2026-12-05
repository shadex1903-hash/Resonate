import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/room_chat.dart';
import 'package:resonate/features/rooms/model/room_message.dart';

import '../../../helpers/test_root_container.dart';

RoomMessage _message({
  String id = 'm1',
  String creatorId = 'me',
  String content = 'hello',
  bool isEdited = false,
  bool isDeleted = false,
}) => RoomMessage(
  roomId: 'room-1',
  messageId: id,
  creatorId: creatorId,
  creatorUsername: 'member',
  creatorName: 'Member',
  creatorImgUrl: '',
  hasValidTag: false,
  index: 0,
  isEdited: isEdited,
  content: content,
  creationDateTime: DateTime.utc(2026, 1, 1),
  isDeleted: isDeleted,
);

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<dynamic> openChat() async {
    final initial = _message();
    await firestore
        .collection('rooms')
        .doc('room-1')
        .collection('messages')
        .doc(initial.messageId)
        .set(initial.toJsonForUpload());
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      firestore: firestore,
    );
    final key = roomChatMessagesProvider('room-1', 'Room 1', false);
    container.listen(key, (_, _) {});
    await container.read(key.future);
    return container;
  }

  Future<Map<String, dynamic>> readMessage() async =>
      (await firestore
              .collection('rooms')
              .doc('room-1')
              .collection('messages')
              .doc('m1')
              .get())
          .data()!;

  group('Room chat edits with Firestore', () {
    test('writes the new content and marks the message edited', () async {
      final container = await openChat();

      await container
          .read(roomChatMessagesProvider('room-1', 'Room 1', false).notifier)
          .editMessage(messageId: 'm1', newContent: 'fixed typo');

      final data = await readMessage();
      expect(data['content'], 'fixed typo');
      expect(data['isEdited'], isTrue);
    });

    test('does not edit a message that is no longer in the loaded thread', () async {
      final container = await openChat();

      await container
          .read(roomChatMessagesProvider('room-1', 'Room 1', false).notifier)
          .editMessage(messageId: 'missing', newContent: 'ignored');

      expect((await readMessage())['content'], 'hello');
    });

    test('soft-deletes a message while preserving its row', () async {
      final container = await openChat();

      await container
          .read(roomChatMessagesProvider('room-1', 'Room 1', false).notifier)
          .deleteMessage('m1');

      final data = await readMessage();
      expect(data['content'], isEmpty);
      expect(data['isDeleted'], isTrue);
    });

    test('does not delete a message that is not in the loaded thread', () async {
      final container = await openChat();

      await container
          .read(roomChatMessagesProvider('room-1', 'Room 1', false).notifier)
          .deleteMessage('missing');

      expect((await readMessage())['isDeleted'], isFalse);
    });

    test('realtime edits update the visible message in place', () async {
      final container = await openChat();
      final key = roomChatMessagesProvider('room-1', 'Room 1', false);

      await firestore
          .collection('rooms')
          .doc('room-1')
          .collection('messages')
          .doc('m1')
          .update({'content': 'changed elsewhere', 'isEdited': true});
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final messages = container.read(key).value!;
      expect(messages, hasLength(1));
      expect(messages.single.content, 'changed elsewhere');
      expect(messages.single.isEdited, isTrue);
    });
  });
}
