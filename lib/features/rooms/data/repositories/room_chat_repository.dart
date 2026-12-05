import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:appwrite/appwrite.dart';
import 'package:resonate/core/providers/appwrite_providers.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/rooms/model/reply_to.dart';
import 'package:resonate/features/rooms/model/room_message.dart';
import 'package:resonate/utils/constants.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/room_chat_repository.g.dart';

@Riverpod(keepAlive: true)
RoomChatRepository roomChatRepository(Ref ref) => RoomChatRepository(
  firestore: ref.watch(firestoreProvider),
  functions: ref.watch(appwriteFunctionsProvider),
);

class RoomChatRepository {
  RoomChatRepository({
    FirebaseFirestore? firestore,
    Functions? functions,
    TablesDB? tables,
    Realtime? realtime,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions;

  final FirebaseFirestore _firestore;
  final Functions? _functions;
  static const _pageSize = 100;

  CollectionReference<Map<String, dynamic>> _messages(String roomId) =>
      _firestore.collection('rooms').doc(roomId).collection('messages');

  Future<List<RoomMessage>> loadMessages(String roomId) async {
    final result = await _messages(roomId)
        .orderBy('index', descending: true)
        .limit(_pageSize)
        .get();
    final messages = result.docs
        .map((doc) => RoomMessage.fromJson({...doc.data(), 'messageId': doc.id}))
        .toList();
    messages.sort((a, b) => a.index.compareTo(b.index));
    return messages;
  }

  Future<ReplyTo?> _fetchReplyTo(String messageId, {String? roomId}) async {
    if (roomId == null || roomId.isEmpty) return null;
    final doc = await _messages(roomId).doc(messageId).get();
    final data = doc.data();
    if (!doc.exists || data == null) return null;
    return ReplyTo(
      messageId: doc.id,
      creatorUsername: data['creatorUsername'] as String? ?? '',
      creatorImgUrl: data['creatorImgUrl'] as String? ?? '',
      index: (data['index'] as num?)?.toInt() ?? 0,
      content: data['content'] as String? ?? '',
    );
  }

  Future<ReplyTo?> fetchReplyTo(String messageId, {String? roomId}) =>
      _fetchReplyTo(messageId, roomId: roomId);

  Future<void> sendMessage({
    required RoomMessage message,
    ReplyTo? replyTo,
  }) async {
    final data = message.toJsonForUpload()
      ..remove('replyTo')
      ..['messageId'] = message.messageId
      ..['replyTo'] = replyTo?.toJson()
      ..['createdAt'] = FieldValue.serverTimestamp();
    await _messages(message.roomId).doc(message.messageId).set(data);
  }

  Future<void> editMessage(RoomMessage updated) async {
    await _messages(updated.roomId).doc(updated.messageId).update({
      'content': updated.content,
      'isEdited': updated.isEdited,
    });
  }

  Future<void> deleteMessage(RoomMessage softDeleted) async {
    await _messages(softDeleted.roomId).doc(softDeleted.messageId).update({
      'isDeleted': true,
      'content': softDeleted.content,
    });
  }

  Future<void> notifyUpcomingRoomSubscribers({
    required String upcomingRoomId,
    required String title,
    required String body,
  }) async {
    final functions = _functions;
    if (functions == null) {
      throw StateError('Notification service is not configured.');
    }
    await functions.createExecution(
      functionId: sendMessageNotificationFunctionID,
      body: json.encode({
        'roomId': upcomingRoomId,
        'payload': {'title': title, 'body': body},
      }),
    );
  }

  Stream<({RoomMessage message, String action})> messageStream(String roomId) async* {
    await for (final snapshot in _messages(roomId).snapshots()) {
      for (final change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.removed) continue;
        final action = change.type == DocumentChangeType.added ? 'create' : 'update';
        final data = <String, dynamic>{
          ...(change.doc.data() ?? const <String, dynamic>{}),
          'messageId': change.doc.id,
        };
        yield (message: RoomMessage.fromJson(data), action: action);
      }
    }
  }
}
