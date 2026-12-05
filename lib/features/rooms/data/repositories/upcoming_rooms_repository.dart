import 'package:appwrite/appwrite.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/rooms/model/appwrite_upcoming_room.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/upcoming_rooms_repository.g.dart';

@Riverpod(keepAlive: true)
UpcomingRoomsRepository upcomingRoomsRepository(Ref ref) =>
    UpcomingRoomsRepository(
      firestore: ref.watch(firestoreProvider),
    );

class UpcomingRoomsRepository {
  UpcomingRoomsRepository({
    FirebaseFirestore? firestore,
    TablesDB? tables,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _upcoming =>
      _firestore.collection('upcomingRooms');

  Future<List<AppwriteUpcomingRoom>> loadUpcoming({
    required String userUid,
    required Set<String> hiddenRoomIds,
  }) async {
    final list = await _upcoming.orderBy('scheduledDateTime').get();
    final rooms = <AppwriteUpcomingRoom>[];
    for (final doc in list.docs) {
      if (hiddenRoomIds.contains(doc.id)) continue;
      rooms.add(await _hydrateUpcomingRoom(doc, userUid));
    }
    return rooms;
  }

  Future<Set<String>> liveUpcomingRoomIds() async {
    final list = await _upcoming.get();
    return list.docs.map((doc) => doc.id).toSet();
  }

  Future<AppwriteUpcomingRoom> _hydrateUpcomingRoom(
    QueryDocumentSnapshot<Map<String, dynamic>> room,
    String userUid,
  ) async {
    final subscribers = await room.reference.collection('subscribers').get();
    final avatars = <String>[];
    var hasUserSubscribed = false;
    for (final subscriber in subscribers.docs) {
      final image = subscriber.data()['userProfileUrl'];
      if (image is String && image.isNotEmpty) avatars.add(image);
      if (subscriber.id == userUid) hasUserSubscribed = true;
    }
    final data = room.data();
    return AppwriteUpcomingRoom(
      id: room.id,
      name: data['name'] as String? ?? 'Unknown',
      isTime: data['isTime'] as bool? ?? false,
      scheduledDateTime: DateTime.parse(data['scheduledDateTime'] as String),
      description: data['description'] as String? ?? '',
      totalSubscriberCount: subscribers.docs.length,
      tags: List<String>.from(data['tags'] as List? ?? const []),
      subscribersAvatarUrls: avatars,
      userIsCreator: data['creatorUid'] == userUid,
      hasUserSubscribed: hasUserSubscribed,
    );
  }

  Future<void> createUpcomingRoom({
    required String name,
    required String description,
    required List<String> tags,
    required String scheduledDateTime,
    required String creatorUid,
  }) async {
    await _upcoming.add({
      'name': name,
      'scheduledDateTime': scheduledDateTime,
      'tags': tags,
      'description': description,
      'creatorUid': creatorUid,
      'isTime': false,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> addSubscriber({
    required String upcomingRoomId,
    required String userUid,
    required String profileImageUrl,
  }) async {
    final roomRef = _upcoming.doc(upcomingRoomId);
    final subscriberRef = roomRef.collection('subscribers').doc(userUid);
    await _firestore.runTransaction((transaction) async {
      final room = await transaction.get(roomRef);
      if (!room.exists) throw StateError('Planlanan oda bulunamadı.');
      final existing = await transaction.get(subscriberRef);
      if (existing.exists) return;
      transaction.set(subscriberRef, {
        'userID': userUid,
        'userProfileUrl': profileImageUrl,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeSubscriber({
    required String upcomingRoomId,
    required String userUid,
  }) async {
    await _upcoming
        .doc(upcomingRoomId)
        .collection('subscribers')
        .doc(userUid)
        .delete();
  }

  Future<void> deleteUpcomingRoom(String upcomingRoomId) async {
    final roomRef = _upcoming.doc(upcomingRoomId);
    final subscribers = await roomRef.collection('subscribers').get();
    final batch = _firestore.batch();
    for (final subscriber in subscribers.docs) {
      batch.delete(subscriber.reference);
    }
    batch.delete(roomRef);
    await batch.commit();
  }
}
