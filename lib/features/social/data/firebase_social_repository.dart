import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/stories/model/story.dart';
import 'package:resonate/features/stories/model/chapter.dart';

final firebaseSocialRepositoryProvider = Provider<FirebaseSocialRepository>((ref) {
  return FirebaseSocialRepository(
    firestore: ref.watch(firestoreProvider),
    functions: ref.watch(firebaseFunctionsProvider),
    storage: ref.watch(firebaseStorageProvider),
    auth: ref.watch(firebaseAuthProvider),
  );
});

/// Firebase-first API for user content, live chapters, notifications, gifts
/// and Plus entitlements. Sensitive state is changed only by callable Functions.
class FirebaseSocialRepository {
  FirebaseSocialRepository({
    required FirebaseFirestore firestore,
    required FirebaseFunctions functions,
    required FirebaseStorage storage,
    required FirebaseAuth auth,
  }) : _db = firestore, _functions = functions, _storage = storage, _auth = auth;

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  String get _uid {
    final value = _auth.currentUser?.uid;
    if (value == null) throw StateError('Firebase oturumu bulunamadı.');
    return value;
  }

  HttpsCallable _call(String name) => _functions.httpsCallable(name);

  Stream<List<Story>> watchStories({String? category, int limit = 30}) {
    Query<Map<String, dynamic>> query = _db.collection('stories')
        .orderBy('createdAt', descending: true).limit(limit.clamp(1, 100));
    if (category != null) {
      query = _db.collection('stories').where('category', isEqualTo: category)
          .orderBy('createdAt', descending: true).limit(limit.clamp(1, 100));
    }
    return query.snapshots().map((snapshot) => [
      for (final doc in snapshot.docs)
        if (doc.data()['createdAt'] is Timestamp)
          Story.fromMap(
            doc.data(),
            id: doc.id,
            createdAt: (doc.data()['createdAt'] as Timestamp).toDate().toIso8601String(),
            currentUid: _uid,
          ),
    ]);
  }

  Stream<List<Map<String, dynamic>>> watchStoryChapters(String storyId) {
    return _db.collection('stories').doc(storyId).collection('chapters')
        .orderBy('order').snapshots().map((snapshot) => [
      for (final doc in snapshot.docs) {'id': doc.id, ...doc.data()},
    ]);
  }

  Stream<List<Map<String, dynamic>>> watchLiveChapters({String? storyId}) {
    Query<Map<String, dynamic>> query = _db.collection('liveChapters')
        .where('status', isEqualTo: 'live');
    if (storyId != null) query = query.where('storyId', isEqualTo: storyId);
    return query.orderBy('createdAt', descending: true).snapshots().map(
      (snapshot) => [for (final doc in snapshot.docs) {'id': doc.id, ...doc.data()}],
    );
  }

  Stream<List<Map<String, dynamic>>> watchNotifications() {
    return _db.collection('users').doc(_uid).collection('notifications')
        .orderBy('createdAt', descending: true).limit(100).snapshots().map(
      (snapshot) => [for (final doc in snapshot.docs) {'id': doc.id, ...doc.data()}],
    );
  }

  Future<void> markNotificationRead(String notificationId) async {
    await _db.collection('users').doc(_uid).collection('notifications')
        .doc(notificationId).update({'read': true});
  }

  Future<String> _uploadStoryAsset(String storyId, String localPath, String kind) async {
    final file = File(localPath);
    if (!await file.exists()) throw StateError('Yüklenecek dosya bulunamadı: ' + localPath);
    final extension = localPath.split('.').last.toLowerCase();
    final path = 'stories/' + _uid + '/' + storyId + '/' + kind + '.' + extension;
    final contentType = kind.contains('audio')
        ? (extension == 'mp3' ? 'audio/mpeg' : 'audio/' + extension)
        : (extension == 'png' ? 'image/png' : 'image/jpeg');
    final task = await _storage.ref(path).putFile(file, SettableMetadata(contentType: contentType));
    return task.ref.getDownloadURL();
  }

  Future<String> createStory({
    required String title,
    required String description,
    required String category,
    required String coverPath,
    required List<Chapter> chapters,
    List<String> tags = const [],
  }) async {
    final localId = DateTime.now().microsecondsSinceEpoch.toString();
    final coverUrl = await _uploadStoryAsset(localId, coverPath, 'cover');
    final chapterPayload = <Map<String, dynamic>>[];
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final cover = chapter.coverImageUrl.startsWith('http')
          ? chapter.coverImageUrl
          : await _uploadStoryAsset(localId, chapter.coverImageUrl, 'chapter_' + i.toString() + '_cover');
      final audio = chapter.audioFileUrl.startsWith('http')
          ? chapter.audioFileUrl
          : await _uploadStoryAsset(localId, chapter.audioFileUrl, 'chapter_' + i.toString() + '_audio');
      chapterPayload.add({
        'id': chapter.chapterId, 'title': chapter.title,
        'description': chapter.description, 'coverImageUrl': cover,
        'audioFileUrl': audio, 'lyrics': chapter.lyrics,
        'playDuration': chapter.playDuration,
        'tintColor': chapter.tintColor.value.toRadixString(16),
      });
    }
    final result = await _call('createFirebaseStory').call({
      'title': title, 'description': description, 'category': category,
      'coverImageUrl': coverUrl, 'chapters': chapterPayload, 'tags': tags,
    });
    return (result.data as Map)['storyId'] as String;
  }

  Future<void> likeStory(String storyId) async { await _call('likeFirebaseStory').call({'storyId': storyId}); }
  Future<void> unlikeStory(String storyId) async { await _call('unlikeFirebaseStory').call({'storyId': storyId}); }
  Future<void> deleteStory(String storyId) async { await _call('deleteFirebaseStory').call({'storyId': storyId}); }

  Future<Map<String, dynamic>> createLiveKitRoom({
    required String name, String description = '', int capacity = 4,
  }) async {
    final result = await _call('createLiveKitRoom').call({
      'name': name, 'description': description, 'capacity': capacity,
    });
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> joinLiveKitRoom(String roomId) async {
    final result = await _call('joinLiveKitRoom').call({'roomId': roomId});
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> deleteLiveKitRoom(String roomId) async {
    await _call('deleteLiveKitRoom').call({'roomId': roomId});
  }

  Stream<List<Map<String, dynamic>>> watchLiveChapterAttendees(String roomId) {
    return _db.collection('liveChapters').doc(roomId).collection('attendees')
        .snapshots().map((snapshot) => [
      for (final doc in snapshot.docs) {'id': doc.id, ...doc.data()},
    ]);
  }

  Future<String> createLiveChapter({
    required String livekitRoomId, required String storyId,
    required String chapterTitle, String chapterDescription = '',
  }) async {
    final result = await _call('createLiveChapterRecord').call({
      'livekitRoomId': livekitRoomId, 'storyId': storyId,
      'chapterTitle': chapterTitle, 'chapterDescription': chapterDescription,
    });
    return (result.data as Map)['id'] as String;
  }

  Future<void> joinLiveChapter(String roomId) async { await _call('joinLiveChapterRecord').call({'roomId': roomId}); }
  Future<void> leaveLiveChapter(String roomId) async { await _call('leaveLiveChapterRecord').call({'roomId': roomId}); }
  Future<void> endLiveChapter(String roomId) async { await _call('endLiveChapterRecord').call({'roomId': roomId}); }

  Future<List<Map<String, dynamic>>> fetchGiftCatalogue() async {
    final result = await _call('listGiftCatalogue').call();
    final data = Map<String, dynamic>.from(result.data as Map);
    return (data['gifts'] as List<dynamic>? ?? const [])
        .map((gift) => Map<String, dynamic>.from(gift as Map))
        .toList();
  }

  Future<Map<String, dynamic>> purchaseCurrencyPack({
    required String productId, required String purchaseToken,
  }) async {
    final result = await _call('purchaseCurrencyPack').call({
      'productId': productId, 'purchaseToken': purchaseToken,
    });
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> sendGift({
    required String receiverUid, required String giftId, String? roomId,
  }) async {
    final result = await _call('sendGift').call({
      'receiverUid': receiverUid, 'giftId': giftId,
      if (roomId != null) 'roomId': roomId,
    });
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> consumeDailyAction(String action) async {
    final result = await _call('grantDailyAction').call({'action': action});
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> verifyPlusPurchase({
    required String productId, required String purchaseToken,
  }) async {
    final result = await _call('verifyPlusPurchase').call({
      'productId': productId, 'purchaseToken': purchaseToken,
    });
    return Map<String, dynamic>.from(result.data as Map);
  }

  Stream<Map<String, dynamic>?> watchMyEntitlements() {
    return _db.collection('users').doc(_uid).snapshots().map((snapshot) {
      final data = snapshot.data();
      if (data == null) return null;
      final expiry = data['plusExpiresAt'] as Timestamp?;
      return {
        'plusActive': data['plusActive'] == true &&
            (expiry?.toDate().isAfter(DateTime.now()) ?? false),
        'plusExpiresAt': expiry,
        'goldBalance': data['goldBalance'] ?? 0,
        'crystalBalance': data['crystalBalance'] ?? 0,
        'dailyUsage': data['dailyUsage'] ?? const <String, dynamic>{},
      };
    });
  }
}
