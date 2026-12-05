import 'dart:async';
import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/appwrite_providers.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/model/auth_user.dart';
import 'package:resonate/features/friends/model/friends_model.dart';
import 'package:resonate/features/shell/model/notification.dart';
import 'package:resonate/utils/constants.dart';
import 'package:resonate/utils/dev_log.dart';
import 'package:resonate/utils/enums/friend_request_status.dart';
import 'package:resonate/utils/enums/notification_type.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/friends_repository.g.dart';

@Riverpod(keepAlive: true)
FriendsRepository friendsRepository(Ref ref) => FriendsRepository(
  firestore: ref.watch(firestoreProvider),
  functions: ref.watch(appwriteFunctionsProvider),
);

class FriendsRepository {
  FriendsRepository({
    FirebaseFirestore? firestore,
    required Functions functions,
    TablesDB? tables,
    Realtime? realtime,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions;

  final FirebaseFirestore _firestore;
  final Functions _functions;

  CollectionReference<Map<String, dynamic>> get _requests =>
      _firestore.collection('friendRequests');

  Future<void> _notify({
    required String targetUid,
    required String title,
    required String body,
    required NotificationType type,
    required String initiatorUsername,
    required String initiatorProfileImgUrl,
    required String subject,
  }) async {
    try {
      await _functions.createExecution(
        functionId: sendSocialNotificationFunctionID,
        body: json.encode({
          'targetUid': targetUid,
          'payload': {'title': title, 'body': body},
          'data': NotificationModel(
            notificationType: type,
            initiatorUsername: initiatorUsername,
            initiatorProfileImgUrl: initiatorProfileImgUrl,
            subject: subject,
            isTagInUpcomingRoom: false,
          ).toJson(),
        }),
      );
    } catch (e) {
      log('Failed to send friend notification: $e');
    }
  }

  Future<({List<FriendsModel> friends, List<FriendsModel> requests})>
  loadFriends(String uid) async {
    final result = await _requests.where('users', arrayContains: uid).get();
    final friends = <FriendsModel>[];
    final requests = <FriendsModel>[];
    for (final doc in result.docs) {
      try {
        final model = FriendsModel.fromJson({'\$id': doc.id, ...doc.data()});
        if (model.requestStatus == FriendRequestStatus.accepted) {
          friends.add(model);
        } else {
          requests.add(model);
        }
      } catch (e) {
        log('Skipping malformed friend request ${doc.id}: $e');
      }
    }
    return (friends: friends, requests: requests);
  }

  Future<FriendsModel> sendFriendRequest({
    required AuthUser sender,
    required String recieverId,
    required String recieverProfileImageUrl,
    required String recieverUsername,
    required String recieverName,
    required double recieverRating,
  }) async {
    if (sender.uid == recieverId) {
      throw ArgumentError('Kendine arkadaşlık isteği gönderemezsin.');
    }
    final ids = [sender.uid, recieverId]..sort();
    final docId = '${ids[0]}_${ids[1]}';
    final reference = _requests.doc(docId);
    final friendModel = FriendsModel(
      senderId: sender.uid,
      recieverId: recieverId,
      senderProfileImgUrl: sender.profileImageUrl ?? '',
      recieverProfileImgUrl: recieverProfileImageUrl,
      senderUsername: sender.userName ?? '',
      recieverUsername: recieverUsername,
      senderName: sender.displayName,
      recieverName: recieverName,
      requestStatus: FriendRequestStatus.sent,
      requestSentByUserId: sender.uid,
      docId: docId,
      users: [sender.uid, recieverId],
      senderRating: sender.ratingCount == 0 ? 0 : sender.ratingTotal / sender.ratingCount,
      recieverRating: recieverRating,
    );

    Map<String, dynamic>? existingData;
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      if (existing.exists) {
        existingData = existing.data();
        return;
      }
      transaction.set(reference, {
        ...friendModel.toJson(),
        'fromUid': sender.uid,
        'toUid': recieverId,
        'status': 'sent',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    if (existingData != null) {
      return FriendsModel.fromJson({'\$id': docId, ...existingData!});
    }

    await _notify(
      targetUid: recieverId,
      title: 'New friend request',
      body: '${sender.userName ?? sender.displayName} sent you a friend request',
      type: NotificationType.friendRequest,
      initiatorUsername: sender.userName ?? '',
      initiatorProfileImgUrl: sender.profileImageUrl ?? '',
      subject: sender.displayName,
    );
    return friendModel;
  }

  Future<FriendsModel> acceptFriendRequest(FriendsModel friendModel) async {
    final updated = friendModel.copyWith(
      requestStatus: FriendRequestStatus.accepted,
      users: [friendModel.senderId, friendModel.recieverId],
    );
    await _requests.doc(friendModel.docId).update({
      'requestStatus': 'accepted',
      'status': 'accepted',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final accepterIsReciever =
        friendModel.requestSentByUserId == friendModel.senderId;
    await _notify(
      targetUid: friendModel.requestSentByUserId,
      title: 'Friend request accepted',
      body:
          '${accepterIsReciever ? friendModel.recieverUsername : friendModel.senderUsername} accepted your friend request',
      type: NotificationType.friendAccepted,
      initiatorUsername: accepterIsReciever
          ? friendModel.recieverUsername
          : friendModel.senderUsername,
      initiatorProfileImgUrl: accepterIsReciever
          ? friendModel.recieverProfileImgUrl
          : friendModel.senderProfileImgUrl,
      subject: accepterIsReciever ? friendModel.recieverName : friendModel.senderName,
    );
    return updated;
  }

  Future<void> deleteFriendRow(String docId) => _requests.doc(docId).delete();

  Stream<QuerySnapshot<Map<String, dynamic>>> friendsStream(String uid) =>
      _requests.where('users', arrayContains: uid).snapshots();
}
