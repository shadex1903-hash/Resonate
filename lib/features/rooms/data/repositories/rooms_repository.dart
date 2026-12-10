import 'dart:async';
import 'dart:math' as math;
import 'package:resonate/features/rooms/data/alpha_api_client.dart';

import 'package:appwrite/appwrite.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/live_audio/data/livekit_join.dart';
import 'package:resonate/features/rooms/model/appwrite_room.dart';
import 'package:resonate/features/rooms/model/participant.dart';
import 'package:resonate/features/rooms/model/user_report_model.dart';
import 'package:resonate/core/services/execute_function.dart';
import 'package:resonate/core/services/room_join_service.dart';
import 'package:resonate/utils/constants.dart';
import 'package:resonate/utils/enums/room_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/rooms_repository.g.dart';

@Riverpod(keepAlive: true)
RoomsRepository roomsRepository(Ref ref) => RoomsRepository(
  firestore: ref.watch(firestoreProvider),
  firebaseFunctions: ref.watch(firebaseFunctionsProvider),
  roomJoin: ref.watch(roomJoinServiceProvider),
  alphaApi: AlphaApiClient(auth: ref.watch(firebaseAuthProvider)),
);

class RoomsRepository {
  RoomsRepository({
    FirebaseFirestore? firestore,
    Functions? functions,
    FirebaseFunctions? firebaseFunctions,
    required RoomJoinService roomJoin,
    AlphaApiClient? alphaApi,
    TablesDB? tables,
    Realtime? realtime,
    FlutterSecureStorage? secureStorage,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions,
       _firebaseFunctions = firebaseFunctions,
       _roomJoin = roomJoin,
       _alphaApi = alphaApi,
       _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final FirebaseFirestore _firestore;
  final Functions? _functions;
  final FirebaseFunctions? _firebaseFunctions;
  final RoomJoinService _roomJoin;
  final AlphaApiClient? _alphaApi;
  final FlutterSecureStorage _secureStorage;

  static const _pageSize = 100;
  static const _avatarCount = 3;

  CollectionReference<Map<String, dynamic>> get _rooms =>
      _firestore.collection('rooms');

  Future<List<AppwriteRoom>> loadRooms(String userUid) async {
    final result = await _rooms
        .orderBy('createdAt', descending: true)
        .limit(_pageSize)
        .get();
    final rooms = <AppwriteRoom>[];
    for (final doc in result.docs) {
      if (doc.data()['status'] != 'live') continue;
      final room = await _buildRoom(doc, userUid);
      if (room != null && !room.reportedUsers.contains(userUid)) rooms.add(room);
    }
    return rooms;
  }

  Future<AppwriteRoom?> getRoomById(String roomId, String userUid) async {
    final doc = await _rooms.doc(roomId).get();
    if (!doc.exists) return null;
    final room = await _buildRoom(doc, userUid);
    if (room == null || room.reportedUsers.contains(userUid)) return null;
    return room;
  }

  Future<AppwriteRoom?> _buildRoom(
    DocumentSnapshot<Map<String, dynamic>> doc,
    String userUid,
  ) async {
    final data = doc.data();
    if (data == null) return null;
    final participantDocs = await doc.reference
        .collection('participants')
        .limit(_avatarCount)
        .get();
    final avatars = <String>[];
    for (final participant in participantDocs.docs) {
      final profile = await _firestore.collection('users').doc(participant.id).get();
      final user = profile.data();
      final url = user?['profileImageUrl'] ?? user?['photoUrl'];
      if (url is String && url.isNotEmpty) avatars.add(url);
    }
    return AppwriteRoom(
      id: doc.id,
      name: data['name'] as String? ?? 'Untitled',
      description: data['description'] as String? ?? '',
      totalParticipants: (data['participantCount'] as num?)?.toInt() ?? 0,
      tags: List<String>.from(data['tags'] as List? ?? const []),
      memberAvatarUrls: avatars,
      state: RoomState.live,
      isUserAdmin: data['ownerUid'] == userUid,
      reportedUsers: List<String>.from(data['reportedUsers'] as List? ?? const []),
    );
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> roomStream() => _rooms.snapshots();

  Future<({String roomId, String myDocId, String liveKitUri, String roomToken})>
  createRoom({
    required String name,
    required String description,
    required List<String> tags,
    required String adminUid,
    int? requestedCapacity,
    String roomType = 'standard',
    String category = 'Sohbet',
    bool videoChat = false,
    String roomColor = '6B35F5',
  }) async {
    // Temporary trusted LiveKit issuer. Firestore is the source of truth for
    // room metadata and participants; token issuance stays server-side.
    final capacity = requestedCapacity ?? (3 + math.Random().nextInt(2));
    final Map<String, dynamic> response;
    if (_alphaApi?.isConfigured == true) {
      response = await _alphaApi!.createRoom(
        name: name,
        description: description,
        tags: tags,
        capacity: capacity,
        roomType: roomType,
        category: category,
        videoChat: videoChat,
        roomColor: roomColor,
      );
    } else if (_firebaseFunctions != null) {
      final result = await _firebaseFunctions
          .httpsCallable('createLiveKitRoom')
          .call(<String, dynamic>{
            'name': name,
            'description': description,
            'tags': tags,
            'capacity': capacity,
            'roomType': roomType,
            'category': category,
            'videoChat': videoChat,
            'roomColor': roomColor,
          });
      response = Map<String, dynamic>.from(result.data as Map);
    } else {
      // Legacy fallback is retained only for existing test doubles / staged
      // migration. Production provider always supplies Firebase Functions.
      final legacyFunctions = _functions;
      if (legacyFunctions == null) {
        throw StateError('Firebase Functions is not configured.');
      }
      response = await legacyFunctions.execute(
        functionId: createRoomServiceId,
        body: {
          'name': name,
          'description': description,
          'adminUid': adminUid,
          'tags': tags,
          'capacity': capacity,
          'roomType': roomType,
          'category': category,
          'videoChat': videoChat,
          'roomColor': roomColor,
        },
      );
    }
    final roomId = response['livekit_room']['name'] as String;
    final join = liveKitJoinFromResponse(response);
    await _secureStorage.write(key: 'createdRoomAdminToken', value: join.roomToken);
    await _secureStorage.write(key: 'createdRoomLivekitUrl', value: join.liveKitUri);

    // The Firebase callable creates the room and owner membership atomically.
    // Keep the Firestore client-side fallback only for legacy test setups.
    if (_firebaseFunctions == null) {
      final roomRef = _rooms.doc(roomId);
      final participantRef = roomRef.collection('participants').doc(adminUid);
      await _firestore.runTransaction((transaction) async {
        final existing = await transaction.get(roomRef);
        if (existing.exists) throw StateError('Oda kimliği zaten kullanılıyor.');
        transaction.set(roomRef, {
          'name': name,
          'description': description,
          'ownerUid': adminUid,
          'capacity': capacity,
          'participantCount': 1,
          'isPrivate': false,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'status': 'live',
          'tags': tags,
          'reportedUsers': <String>[],
        });
        transaction.set(participantRef, {
          'uid': adminUid,
          'isAdmin': true,
          'isModerator': true,
          'isSpeaker': true,
          'isMicOn': false,
          'hasRequestedToBeSpeaker': false,
          'joinedAt': FieldValue.serverTimestamp(),
        });
      });
    }

    return (
      roomId: roomId,
      myDocId: adminUid,
      liveKitUri: join.liveKitUri,
      roomToken: join.roomToken,
    );
  }

  Future<({String myDocId, String liveKitUri, String roomToken})> joinRoom({
    required String roomId,
    required String userId,
    required bool isAdmin,
  }) async {
    final Map<String, dynamic> response;
    if (_alphaApi?.isConfigured == true) {
      response = await _alphaApi!.joinRoom(roomId);
    } else if (_firebaseFunctions != null) {
      final result = await _firebaseFunctions
          .httpsCallable('joinLiveKitRoom')
          .call(<String, dynamic>{'roomId': roomId});
      response = Map<String, dynamic>.from(result.data as Map);
    } else {
      response = await _roomJoin.joinRoom(roomId, userId);
    }
    final join = liveKitJoinFromResponse(response);
    final myDocId = response['myDocId'] as String? ??
        await _addParticipant(roomId: roomId, uid: userId, isAdmin: isAdmin);
    return (myDocId: myDocId, liveKitUri: join.liveKitUri, roomToken: join.roomToken);
  }

  Future<String> _addParticipant({
    required String roomId,
    required String uid,
    required bool isAdmin,
  }) async {
    final roomRef = _rooms.doc(roomId);
    final participantRef = roomRef.collection('participants').doc(uid);
    await _firestore.runTransaction((transaction) async {
      final room = await transaction.get(roomRef);
      if (!room.exists) throw StateError('Oda bulunamadı.');
      final participant = await transaction.get(participantRef);
      if (participant.exists) return;
      final data = room.data()!;
      final count = (data['participantCount'] as num?)?.toInt() ?? 0;
      final capacity = (data['capacity'] as num?)?.toInt() ?? 4;
      if (count >= capacity) throw StateError('Oda dolu.');
      transaction.set(participantRef, {
        'uid': uid,
        'isAdmin': isAdmin,
        'isModerator': isAdmin,
        'isSpeaker': isAdmin,
        'isMicOn': false,
        'hasRequestedToBeSpeaker': false,
        'joinedAt': FieldValue.serverTimestamp(),
      });
      transaction.update(roomRef, {
        'participantCount': count + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return uid;
  }

  Future<bool> leaveRoom({required String roomId, required String userId}) async {
    final roomRef = _rooms.doc(roomId);
    final participantRef = roomRef.collection('participants').doc(userId);
    await _firestore.runTransaction((transaction) async {
      final room = await transaction.get(roomRef);
      final participant = await transaction.get(participantRef);
      if (!room.exists || !participant.exists) return;
      final count = (room.data()?['participantCount'] as num?)?.toInt() ?? 1;
      transaction.delete(participantRef);
      final roomData = room.data() ?? const <String, dynamic>{};
      final isPermanentAlpha = roomData['roomType'] == 'alpha' ||
          roomData['isSystemRoom'] == true;
      transaction.update(roomRef, {
        'participantCount': isPermanentAlpha
            ? (count - 1).clamp(0, 100)
            : (count > 1 ? count - 1 : 1),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return true;
  }

  Future<void> deleteRoom({required String roomId}) async {
    if (_firebaseFunctions != null) {
      await _firebaseFunctions
          .httpsCallable('deleteLiveKitRoom')
          .call(<String, dynamic>{'roomId': roomId});
    } else {
      final token = await _secureStorage.read(key: 'createdRoomAdminToken');
      if (token != null) {
        try {
          final legacyFunctions = _functions;
          if (legacyFunctions == null) {
            throw StateError('Firebase Functions is not configured.');
          }
          await legacyFunctions.execute(
            functionId: deleteRoomServiceId,
            body: {'appwriteRoomDocId': roomId, 'token': token},
          );
        } catch (_) {
          // Firestore cleanup remains mandatory if LiveKit cleanup is unavailable.
        }
      }
      final roomRef = _rooms.doc(roomId);
      final participants = await roomRef.collection('participants').get();
      final batch = _firestore.batch();
      for (final participant in participants.docs) {
        batch.delete(participant.reference);
      }
      batch.delete(roomRef);
      await batch.commit();
    }
    await _secureStorage.delete(key: 'createdRoomAdminToken');
    await _secureStorage.delete(key: 'createdRoomLivekitUrl');
  }

  Future<List<Participant>> loadParticipants(String roomId) async {
    final result = await _rooms.doc(roomId).collection('participants').get();
    final participants = <Participant>[];
    for (final doc in result.docs) {
      final profile = await _firestore.collection('users').doc(doc.id).get();
      if (profile.exists) participants.add(_participantFrom(doc.data(), profile.data()!));
    }
    return participants;
  }

  Future<Participant> buildParticipantFromData(Map<String, dynamic> data) async {
    final uid = data['uid'] as String;
    final profile = await _firestore.collection('users').doc(uid).get();
    if (!profile.exists) throw StateError('Katılımcı profili bulunamadı: $uid');
    return _participantFrom(data, profile.data()!);
  }

  Participant _participantFrom(Map<String, dynamic> data, Map<String, dynamic> user) =>
      Participant(
        uid: data['uid'] as String,
        email: user['email'] as String? ?? '',
        name: user['displayName'] as String? ?? user['name'] as String? ?? 'Unknown',
        dpUrl: user['profileImageUrl'] as String? ?? user['photoUrl'] as String? ?? '',
        isAdmin: data['isAdmin'] as bool? ?? false,
        isMicOn: data['isMicOn'] as bool? ?? false,
        isModerator: data['isModerator'] as bool? ?? false,
        isSpeaker: data['isSpeaker'] as bool? ?? false,
        hasRequestedToBeSpeaker: data['hasRequestedToBeSpeaker'] as bool? ?? false,
      );

  Future<bool> isParticipantRoomMuted({
    required String roomId,
    required String uid,
  }) async {
    final snapshot = await _rooms.doc(roomId).collection('participants').doc(uid).get();
    return snapshot.data()?['isRoomMuted'] == true;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> participantStream(String roomId) =>
      _rooms.doc(roomId).collection('participants').snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> userProfileStream() =>
      _firestore.collection('users').snapshots();

  Future<String?> getParticipantDocId({
    required String roomId,
    required String participantUid,
  }) async {
    final doc = await _rooms.doc(roomId).collection('participants').doc(participantUid).get();
    return doc.exists ? doc.id : null;
  }

  Future<void> updateParticipantDoc({
    required String roomId,
    required String docId,
    required Map<String, dynamic> data,
  }) => _rooms.doc(roomId).collection('participants').doc(docId).update(data);

  Future<void> reportParticipant({
    required String roomId,
    required String participantUid,
    required List<String> currentReported,
  }) async {
    await _rooms.doc(roomId).update({
      'reportedUsers': FieldValue.arrayUnion([participantUid]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> submitUserReport(UserReportModel report) async {
    await _firestore.collection('userReports').add({
      ...report.toJson(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> moderateParticipant({
    required String roomId,
    required String targetUid,
    required String action,
  }) async {
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required for secure room moderation.');
    }
    await functions.httpsCallable('moderateRoomParticipant').call({
      'roomId': roomId,
      'targetUid': targetUid,
      'action': action,
    });
  }

  Future<void> updateRoomCapacity({
    required String roomId,
    required int capacity,
  }) async {
    if (capacity < 2 || capacity > 12) {
      throw ArgumentError.value(capacity, 'capacity', 'Must be between 2 and 12.');
    }
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.updateRoomCapacity(roomId: roomId, capacity: capacity);
      return;
    }
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required to change room capacity.');
    }
    await functions.httpsCallable('updateRoomCapacity').call({
      'roomId': roomId,
      'capacity': capacity,
    });
  }

  Future<Map<String, dynamic>> toggleRoomParticipantLike({
    required String roomId,
    required String targetUid,
  }) async {
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required for room likes.');
    }
    final result = await functions.httpsCallable('toggleRoomParticipantLike').call({
      'roomId': roomId,
      'targetUid': targetUid,
    });
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> claimRoomControl({required String roomId}) async {
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required to claim room control.');
    }
    await functions.httpsCallable('claimRoomControl').call({'roomId': roomId});
  }

  Future<void> setRoomParticipantMute({
    required String roomId,
    required String targetUid,
    required bool muted,
  }) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.setParticipantMute(roomId: roomId, targetUid: targetUid, muted: muted);
      return;
    }
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required to manage room microphones.');
    }
    await functions.httpsCallable('setRoomParticipantMute').call({
      'roomId': roomId,
      'targetUid': targetUid,
      'muted': muted,
    });
  }

  Future<void> updatePrivateRoomSettings({
    required String roomId,
    required String name,
    required String description,
    required String roomColor,
    required bool videoChat,
  }) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.updatePrivateRoomSettings(
        roomId: roomId, name: name, description: description,
        roomColor: roomColor, videoChat: videoChat,
      );
      return;
    }
    final functions = _firebaseFunctions;
    if (functions == null) throw StateError('Firebase Functions is required to edit a private room.');
    await functions.httpsCallable('updatePrivateRoomSettings').call({
      'roomId': roomId, 'name': name, 'description': description,
      'roomColor': roomColor, 'videoChat': videoChat,
    });
  }

  Future<void> setRoomParticipantCameraPermission({
    required String roomId,
    required String targetUid,
    required bool allowed,
  }) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.setCameraPermission(
        roomId: roomId,
        targetUid: targetUid,
        allowed: allowed,
      );
      return;
    }
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required to manage room camera permissions.');
    }
    await functions.httpsCallable('setRoomParticipantCameraPermission').call({
      'roomId': roomId,
      'targetUid': targetUid,
      'allowed': allowed,
    });
  }

  Future<Map<String, dynamic>> boostPrivateRoom({required String roomId}) async {
    if (_alphaApi?.isConfigured == true) {
      return _alphaApi!.boostPrivateRoom(roomId);
    }
    final functions = _firebaseFunctions;
    if (functions == null) throw StateError('Firebase Functions is required to boost a private room.');
    final result = await functions.httpsCallable('boostPrivateRoom').call({'roomId': roomId});
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> setRoomLock({required String roomId, required bool locked}) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.setRoomLock(roomId: roomId, locked: locked);
      return;
    }
    final functions = _firebaseFunctions;
    if (functions == null) {
      throw StateError('Firebase Functions is required to change room lock.');
    }
    await functions.httpsCallable('setRoomLock').call({
      'roomId': roomId,
      'locked': locked,
    });
  }

  Future<void> moderateParticipant({
    required String roomId,
    required String targetUid,
    required String action,
  }) async {
    if (_alphaApi?.isConfigured == true) {
      await _alphaApi!.moderateParticipant(roomId: roomId, targetUid: targetUid, action: action);
      return;
    }
    final functions = _firebaseFunctions;
    if (functions == null) throw StateError('Room moderation backend is not configured.');
    await functions.httpsCallable('moderateRoomParticipant').call({
      'roomId': roomId, 'targetUid': targetUid, 'action': action,
    });
  }

  Future<void> kickParticipant(String docId, {String? roomId}) async {
    if (roomId == null || roomId.isEmpty) {
      throw ArgumentError('roomId is required for a participant removal.');
    }
    await moderateParticipant(roomId: roomId, targetUid: docId, action: 'kick');
  }
}
