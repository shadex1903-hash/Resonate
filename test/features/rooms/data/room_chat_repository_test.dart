import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/rooms/data/repositories/room_chat_repository.dart';
import 'package:resonate/features/rooms/model/reply_to.dart';
import 'package:resonate/features/rooms/model/room_message.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late RoomChatRepository repo;

  RoomMessage message({
    String id = 'm1',
    String content = 'Hello',
    int index = 1,
    bool isEdited = false,
    bool isDeleted = false,
    ReplyTo? replyTo,
  }) => RoomMessage(
    roomId: 'r1',
    messageId: id,
    creatorId: 'me',
    creatorUsername: 'me',
    creatorName: 'Member',
    creatorImgUrl: '',
    hasValidTag: false,
    index: index,
    isEdited: isEdited,
    content: content,
    creationDateTime: DateTime.utc(2026, 1, 1),
    isDeleted: isDeleted,
    replyTo: replyTo,
  );

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = RoomChatRepository(firestore: firestore);
  });

  test('sends and loads messages with embedded replies', () async {
    final reply = ReplyTo(
      messageId: 'parent',
      creatorUsername: 'other',
      creatorImgUrl: '',
      index: 0,
      content: 'Original',
    );
    await repo.sendMessage(message: message(), replyTo: reply);

    final loaded = await repo.loadMessages('r1');

    expect(loaded, hasLength(1));
    expect(loaded.single.messageId, 'm1');
    expect(loaded.single.replyTo?.content, 'Original');
  });

  test('edits and soft-deletes messages in Firestore', () async {
    await repo.sendMessage(message: message());

    await repo.editMessage(message(isEdited: true, content: 'Updated'));
    expect((await repo.loadMessages('r1')).single.content, 'Updated');

    await repo.deleteMessage(message(isDeleted: true, content: ''));
    final deleted = (await repo.loadMessages('r1')).single;
    expect(deleted.isDeleted, true);
    expect(deleted.content, '');
  });

  test('message stream emits new Firestore messages', () async {
    // Wait for the initial Firestore snapshot before writing. This avoids a
    // race where the fake Firestore stream has not attached its query listener
    // yet when the first write occurs.
    await repo.sendMessage(message: message(id: 'baseline'));
    final initialSnapshot = Completer<void>();
    final newMessage = Completer<RoomMessage>();
    final sub = repo.messageStream('r1').listen((event) {
      if (event.message.messageId == 'baseline' && !initialSnapshot.isCompleted) {
        initialSnapshot.complete();
      }
      if (event.message.messageId == 'm1' && !newMessage.isCompleted) {
        newMessage.complete(event.message);
      }
    });

    await initialSnapshot.future.timeout(const Duration(seconds: 5));
    await repo.sendMessage(message: message());
    final received = await newMessage.future.timeout(const Duration(seconds: 5));
    // FakeFirestore's query subscription cancellation can stall after its
    // final snapshot; do not hold the test suite open waiting for teardown.
    unawaited(sub.cancel());

    expect(received.messageId, 'm1');
    expect(received.content, 'Hello');
  });
}
