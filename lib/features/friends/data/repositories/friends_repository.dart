import 'package:appwrite/appwrite.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/model/auth_user.dart';
import 'package:resonate/features/friends/model/friends_model.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';
import 'package:resonate/utils/enums/friend_request_status.dart';
import 'package:resonate/utils/dev_log.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/friends_repository.g.dart';

@Riverpod(keepAlive: true)
FriendsRepository friendsRepository(Ref ref) => FriendsRepository(
  firestore: ref.watch(firestoreProvider),
  firebaseFunctions: ref.watch(firebaseFunctionsProvider),
  alphaApi: AlphaApiClient(
    auth: const String.fromEnvironment('ALPHA_API_BASE_URL').isEmpty
        ? null
        : ref.watch(firebaseAuthProvider),
  ),
);

class FriendsRepository {
  FriendsRepository({
    FirebaseFirestore? firestore,
    Functions? functions,
    TablesDB? tables,
    Realtime? realtime,
    FirebaseFunctions? firebaseFunctions,
    AlphaApiClient? alphaApi,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _firebaseFunctions = firebaseFunctions,
       _alphaApi = alphaApi;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _firebaseFunctions;
  final AlphaApiClient? _alphaApi;

  CollectionReference<Map<String, dynamic>> get _requests =>
      _firestore.collection('friendRequests');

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

    final existingBeforeWrite = await reference.get();
    if (existingBeforeWrite.exists) {
      return FriendsModel.fromJson({'\$id': docId, ...existingBeforeWrite.data()!});
    }
    final alphaApi = _alphaApi;
    if (alphaApi?.isConfigured == true) {
      await alphaApi!.createFriendRequest(recieverId);
      final created = await reference.get();
      if (!created.exists) throw StateError('Cloudflare did not create the friend request.');
      return FriendsModel.fromJson({'\$id': docId, ...created.data()!});
    }
    final functions = _firebaseFunctions;
    if (functions != null) {
      await functions.httpsCallable('createFriendRequest').call({
        'receiverUid': recieverId,
      });
      final created = await reference.get();
      if (!created.exists) throw StateError('Firebase did not create the friend request.');
      return FriendsModel.fromJson({'\$id': docId, ...created.data()!});
    }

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

    return friendModel;
  }

  Future<FriendsModel> acceptFriendRequest(FriendsModel friendModel) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.acceptFriendRequest(friendModel.docId);
      return friendModel.copyWith(
        requestStatus: FriendRequestStatus.accepted,
        users: [friendModel.senderId, friendModel.recieverId],
      );
    }
    final functions = _firebaseFunctions;
    if (functions != null) {
      await functions.httpsCallable('acceptFriendRequest').call({'requestId': friendModel.docId});
      return friendModel.copyWith(
        requestStatus: FriendRequestStatus.accepted,
        users: [friendModel.senderId, friendModel.recieverId],
      );
    }
    final updated = friendModel.copyWith(
      requestStatus: FriendRequestStatus.accepted,
      users: [friendModel.senderId, friendModel.recieverId],
    );
    await _requests.doc(friendModel.docId).update({
      'requestStatus': 'accepted',
      'status': 'accepted',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return updated;
  }

  Future<void> deleteFriendRow(String docId) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.deleteFriendRequest(docId);
      return;
    }
    final functions = _firebaseFunctions;
    if (functions != null) {
      await functions.httpsCallable('deleteFriendRequest').call({'requestId': docId});
      return;
    }
    await _requests.doc(docId).delete();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> friendsStream(String uid) =>
      _requests.where('users', arrayContains: uid).snapshots();
}
