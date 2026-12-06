import 'package:appwrite/appwrite.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:resonate/core/services/room_join_service.dart';
import 'package:resonate/features/live_audio/data/livekit_join.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/appwrite_providers.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/shared/model/resonate_user.dart';
import 'package:resonate/utils/constants.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/pair_chat_repository.g.dart';

@Riverpod(keepAlive: true)
PairChatRepository pairChatRepository(Ref ref) => PairChatRepository(
  firestore: ref.watch(firestoreProvider),
  functions: ref.watch(firebaseFunctionsProvider),
  tables: ref.watch(appwriteTablesProvider),
);

class PairChatRepository {
  PairChatRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    RoomJoinService? roomJoin,
    TablesDB? tables,
    Realtime? realtime,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions,
       _roomJoin = roomJoin,
       _legacyTables = tables;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _functions;
  final RoomJoinService? _roomJoin;
  // Rating writes remain on the existing trusted backend until a server-side
  // Firebase rating endpoint is deployed; matchmaking state is Firestore.
  final TablesDB? _legacyTables;

  static String activePairsChannel() => 'firestore.activePairs';

  CollectionReference<Map<String, dynamic>> get _requests =>
      _firestore.collection('pairRequests');
  CollectionReference<Map<String, dynamic>> get _activePairs =>
      _firestore.collection('activePairs');

  Future<String> createPairRequest({required Map<String, dynamic> data}) async {
    final uid = data['uid'];
    if (uid is! String || uid.isEmpty) {
      throw ArgumentError('Pair request requires an authenticated uid.');
    }
    final request = await _requests.add({
      ...data,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'status': 'waiting',
    });
    return request.id;
  }

  Future<void> convertRequestToRandom(String requestDocId) =>
      _requests.doc(requestDocId).update({
        'isRandom': true,
        'status': 'waiting',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> deletePairRequest(String requestDocId) =>
      _requests.doc(requestDocId).delete();

  Future<List<ResonateUser>> listOnlineUsers({required String excludeUid}) async {
    final result = await _requests
        .where('isAnonymous', isEqualTo: false)
        .limit(100)
        .get();
    final users = <ResonateUser>[];
    for (final doc in result.docs) {
      if (doc.data()['uid'] == excludeUid ||
          doc.data()['status'] == 'matched' ||
          doc.data()['status'] == 'cancelled' ||
          doc.data()['isRandom'] == true) continue;
      try {
        users.add(ResonateUser.fromJson({...doc.data(), 'docId': doc.id}));
      } catch (_) {
        // Skip rows that have missing/malformed profile fields.
      }
    }
    return users;
  }

  Future<void> createActivePair({
    required String uid1,
    required String uid2,
    String? userName1,
    String? userName2,
    String? requestDocId1,
    String? requestDocId2,
  }) async {
    if (uid1 == uid2) throw ArgumentError('Cannot pair a user with themselves.');
    await _activePairs.add({
      'uid1': uid1,
      'uid2': uid2,
      'userName1': userName1,
      'userName2': userName2,
      'userDocId1': requestDocId1,
      'userDocId2': requestDocId2,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteActivePair(String activePairDocId) async {
    await _activePairs.doc(activePairDocId).delete();
  }

  Future<void> updateUserRating({
    required String uid,
    required double ratingTotal,
    required int ratingCount,
  }) async {
    final tables = _legacyTables;
    if (tables == null) {
      throw StateError('Rating updates require the trusted rating backend.');
    }
    await tables.updateRow(
      databaseId: databaseId,
      tableId: usersTableID,
      rowId: uid,
      data: <String, dynamic>{
        'ratingTotal': ratingTotal,
        'ratingCount': ratingCount,
      },
    );
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> activePairsStream([String? uid]) {
    if (uid == null) return _activePairs.snapshots();
    return _activePairs
        .where(
          Filter.or(
            Filter('uid1', isEqualTo: uid),
            Filter('uid2', isEqualTo: uid),
          ),
        )
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> pairRequestsStream() =>
      _requests.snapshots();

  Future<({String liveKitUri, String roomToken})> pairJoinInfo({
    required String roomId,
    required String userId,
  }) async {
    final functions = _functions;
    if (functions != null) {
      final response = await functions.httpsCallable('joinPairLiveKitRoom').call({'pairId': roomId});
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
