import 'dart:convert';

import 'package:appwrite/appwrite.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:resonate/core/services/room_join_service.dart';
import 'package:resonate/features/live_audio/data/livekit_join.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/friends/model/friend_call_model.dart';
import 'package:resonate/utils/enums/friend_call_status.dart';
import 'package:resonate/utils/enums/activity_status.dart';
import 'package:resonate/utils/constants.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/friend_call_repository.g.dart';

@Riverpod(keepAlive: true)
FriendCallRepository friendCallRepository(Ref ref) => FriendCallRepository(
  firestore: ref.watch(firestoreProvider),
  functions: ref.watch(firebaseFunctionsProvider),
);

class FriendCallRepository {
  FriendCallRepository({
    FirebaseFirestore? firestore,
    Object? functions,
    RoomJoinService? roomJoin,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _firebaseFunctions = functions is FirebaseFunctions ? functions : null,
       _legacyFunctions = functions is Functions ? functions : null,
       _roomJoin = roomJoin;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _firebaseFunctions;
  final Functions? _legacyFunctions;
  final RoomJoinService? _roomJoin;

  CollectionReference<Map<String, dynamic>> get _calls =>
      _firestore.collection('friendCalls');

  Future<FriendCallModel> createCall({
    String? callerName,
    String? recieverName,
    String? callerUsername,
    String? recieverUsername,
    String? callerUid,
    required String recieverUid,
    String? callerProfileImageUrl,
    String? recieverProfileImageUrl,
    String? livekitRoomId,
  }) async {
    final functions = _firebaseFunctions;
    if (functions != null) {
      final response = await functions.httpsCallable('createFriendCall').call({
        'recieverUid': recieverUid,
      });
      final payload = Map<String, dynamic>.from(response.data as Map);
      return FriendCallModel.fromJson({
        r'$id': payload['callId'],
        ...Map<String, dynamic>.from(payload['call'] as Map),
      });
    }
    final reference = _calls.doc();
    final call = FriendCallModel(
      callerName: callerName ?? '',
      recieverName: recieverName ?? '',
      callerUsername: callerUsername ?? '',
      recieverUsername: recieverUsername ?? '',
      callerUid: callerUid ?? '',
      recieverUid: recieverUid,
      callerProfileImageUrl: callerProfileImageUrl ?? '',
      recieverProfileImageUrl: recieverProfileImageUrl ?? '',
      livekitRoomId: livekitRoomId ?? '',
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
    final functions = _firebaseFunctions;
    if (functions != null) {
      final response = await functions.httpsCallable('sendFriendCallNotification').call({
        'receiverUid': call.recieverUid,
        'callId': call.docId,
      });
      final payload = Map<String, dynamic>.from(response.data as Map);
      if (payload['blocked'] == true) {
        return ActivityStatus.fromWire(payload['reason'] as String? ?? 'dnd');
      }
      return null;
    }
    final legacy = _legacyFunctions;
    if (legacy == null) return null;
    final execution = await legacy.createExecution(
      functionId: startFriendCallFunctionID,
      body: jsonEncode({'receiverUid': call.recieverUid, 'callId': call.docId}),
    );
    if (execution.responseStatusCode != 200) {
      throw StateError('Friend call notification failed: ${execution.responseStatusCode}');
    }
    final payload = Map<String, dynamic>.from(jsonDecode(execution.responseBody) as Map);
    if (payload['blocked'] == true) {
      return ActivityStatus.fromWire(payload['reason'] as String?) ??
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
    final functions = _firebaseFunctions;
    if (functions != null) {
      final response = await functions.httpsCallable('joinLiveKitRoom').call({'roomId': roomId});
      final payload = Map<String, dynamic>.from(response.data as Map);
      return (
        liveKitUri: payload['livekit_socket_url'] as String,
        roomToken: payload['access_token'] as String,
      );
    }
    final legacy = _roomJoin;
    if (legacy == null) throw StateError('Firebase LiveKit service is not configured.');
    return liveKitJoinFromResponse(await legacy.joinRoom(roomId, userId));
  }
}
