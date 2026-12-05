import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/friends/model/friend_call_model.dart';
import 'package:resonate/utils/enums/friend_call_status.dart';
import 'package:resonate/utils/enums/activity_status.dart';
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
    required FirebaseFunctions functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  CollectionReference<Map<String, dynamic>> get _calls =>
      _firestore.collection('friendCalls');

  Future<FriendCallModel> createCall({
    required String recieverUid,
  }) async {
    final response = await _functions.httpsCallable('createFriendCall').call({
      'recieverUid': recieverUid,
    });
    final payload = Map<String, dynamic>.from(response.data as Map);
    final callData = Map<String, dynamic>.from(payload['call'] as Map);
    return FriendCallModel.fromJson({
      r'\$id': payload['callId'],
      ...callData,
    });
  }

  // The notification sender remains server-side; no service credentials are
  // embedded in the Android client.
  Future<ActivityStatus?> sendCallNotification({
    required FriendCallModel call,
  }) async {
    final response = await _functions.httpsCallable('sendFriendCallNotification').call({
      'receiverUid': call.recieverUid,
      'callId': call.docId,
    });
    final payload = Map<String, dynamic>.from(response.data as Map);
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
    final response = await _functions.httpsCallable('joinLiveKitRoom').call({'roomId': roomId});
    final payload = Map<String, dynamic>.from(response.data as Map);
    return (
      liveKitUri: payload['livekit_socket_url'] as String,
      roomToken: payload['access_token'] as String,
    );
  }
}
