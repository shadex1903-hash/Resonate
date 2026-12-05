import 'dart:convert';
import 'package:appwrite/appwrite.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/appwrite_providers.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/live_audio/data/livekit_join.dart';
import 'package:resonate/features/friends/model/friend_call_model.dart';
import 'package:resonate/features/friends/model/friends_failure.dart';
import 'package:resonate/core/services/execute_function.dart';
import 'package:resonate/core/services/room_join_service.dart';
import 'package:resonate/utils/constants.dart';
import 'package:resonate/utils/enums/friend_call_status.dart';
import 'package:resonate/utils/enums/activity_status.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/friend_call_repository.g.dart';

@Riverpod(keepAlive: true)
FriendCallRepository friendCallRepository(Ref ref) => FriendCallRepository(
  firestore: ref.watch(firestoreProvider),
  functions: ref.watch(appwriteFunctionsProvider),
  roomJoin: ref.watch(roomJoinServiceProvider),
);

class FriendCallRepository {
  FriendCallRepository({
    FirebaseFirestore? firestore,
    required Functions functions,
    required RoomJoinService roomJoin,
    TablesDB? tables,
    Realtime? realtime,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions,
       _roomJoin = roomJoin;

  final FirebaseFirestore _firestore;
  final Functions _functions;
  final RoomJoinService _roomJoin;

  CollectionReference<Map<String, dynamic>> get _calls =>
      _firestore.collection('friendCalls');

  Future<FriendCallModel> createCall({
    required String callerName,
    required String recieverName,
    required String callerUsername,
    required String recieverUsername,
    required String callerUid,
    required String recieverUid,
    required String callerProfileImageUrl,
    required String recieverProfileImageUrl,
    required String livekitRoomId,
  }) async {
    final reference = _calls.doc();
    final call = FriendCallModel(
      callerName: callerName,
      recieverName: recieverName,
      callerUsername: callerUsername,
      recieverUsername: recieverUsername,
      callerUid: callerUid,
      recieverUid: recieverUid,
      callerProfileImageUrl: callerProfileImageUrl,
      recieverProfileImageUrl: recieverProfileImageUrl,
      livekitRoomId: livekitRoomId,
      callStatus: FriendCallStatus.waiting,
      docId: reference.id,
    );
    await reference.set({
      ...call.toJson(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return call;
  }

  // The notification sender remains server-side; no service credentials are
  // embedded in the Android client.
  Future<ActivityStatus?> sendCallNotification({
    required FriendCallModel call,
  }) async {
    final response = await _functions.execute(
      functionId: startFriendCallFunctionID,
      body: {
        'recieverUid': call.recieverUid,
        'data': {
          'caller_name': call.callerName,
          'caller_username': call.callerUsername,
          'caller_profile_image_url': call.callerProfileImageUrl,
          'caller_uid': call.callerUid,
          'call_id': call.docId,
          'type': 'incoming_call',
          'extra': jsonEncode(call.toJson()),
          'livekit_room_id': call.livekitRoomId,
        },
      },
    );
    if (response['blocked'] == true) {
      return ActivityStatus.fromWire(response['reason'] as String?) ??
          ActivityStatus.dnd;
    }
    return null;
  }

  Future<FriendCallModel> getCall(String callId) async {
    final snapshot = await _calls.doc(callId).get();
    final data = snapshot.data();
    if (data == null) throw StateError('Call not found.');
    return FriendCallModel.fromJson({'\$id': snapshot.id, ...data});
  }

  Future<FriendCallModel> setCallStatus(
    FriendCallModel call,
    FriendCallStatus status,
  ) async {
    final updated = call.copyWith(callStatus: status);
    await _calls.doc(updated.docId).update({
      'callStatus': status.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return updated;
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> callStream(String callDocId) =>
      _calls.doc(callDocId).snapshots();

  Future<({String liveKitUri, String roomToken})> callJoinInfo({
    required String roomId,
    required String userId,
  }) async {
    final response = await _roomJoin.joinRoom(roomId, userId);
    return liveKitJoinFromResponse(response);
  }
}
