import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart' hide Chapter;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart' hide Row;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';
import 'package:resonate/features/stories/model/story.dart';
import 'package:resonate/features/stories/model/chapter.dart';
import 'package:resonate/features/stories/model/story_detail_state.dart';
import 'package:resonate/features/stories/model/live_chapter_model.dart';
import 'package:resonate/features/stories/model/story_search_state.dart';
import 'package:resonate/shared/model/resonate_user.dart';

final firebaseSocialRepositoryProvider = Provider<FirebaseSocialRepository>((ref) {
  return FirebaseSocialRepository(
    firestore: ref.watch(firestoreProvider),
    functions: ref.watch(firebaseFunctionsProvider),
    storage: ref.watch(firebaseStorageProvider),
    auth: ref.watch(firebaseAuthProvider),
    alphaApi: AlphaApiClient(auth: ref.watch(firebaseAuthProvider)),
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
    AlphaApiClient? alphaApi,
  }) : _db = firestore, _functions = functions, _storage = storage, _auth = auth,
       _alphaApi = alphaApi ?? AlphaApiClient(auth: auth);

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;
  final AlphaApiClient _alphaApi;

  String get _uid {
    final value = _auth.currentUser?.uid;
    if (value == null) throw StateError('Firebase oturumu bulunamadı.');
    return value;
  }

  HttpsCallable _call(String name) => _functions.httpsCallable(name);

  Future<Chapter> buildChapterFromFiles({
    required String title, required String description,
    required String coverImgPath, required String audioFilePath,
    required String lyricsFilePath,
  }) async {
    final lyrics = lyricsFilePath.isEmpty ? '' : await File(lyricsFilePath).readAsString();
    return buildRecordedChapter(
      chapterId: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title, description: description,
      coverImgPath: coverImgPath, audioFilePath: audioFilePath, lyrics: lyrics,
    );
  }

  Future<Chapter> buildRecordedChapter({
    required String chapterId, required String title,
    required String description, required String coverImgPath,
    required String audioFilePath, required String lyrics,
  }) async {
    final metadata = readMetadata(File(audioFilePath));
    final duration = metadata.duration?.inMilliseconds ?? 0;
    final colorScheme = await ColorScheme.fromImageProvider(
      provider: FileImage(File(coverImgPath)),
    );
    return Chapter(
      chapterId: chapterId, title: title,
      coverImageUrl: coverImgPath, description: description,
      lyrics: lyrics, audioFileUrl: audioFilePath,
      playDuration: duration, tintColor: colorScheme.primary,
    );
  }


  Story _storyFromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc, {String? viewerUid}) {
    final createdAt = doc.data()['createdAt'];
    return Story.fromMap(
      doc.data(),
      id: doc.id,
      createdAt: (createdAt is Timestamp ? createdAt.toDate() : DateTime.now()).toIso8601String(),
      currentUid: viewerUid ?? _uid,
    );
  }

  /// Loads per-viewer like state in small concurrent batches. The previous
  /// serial N+1 reads made a 100-story profile take up to 100 network round trips.
  /// Batching keeps ordering stable while limiting bursts against Firestore.
  Future<List<Story>> _loadStoriesWithLikeState(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents, {
    required String likedByUid,
    String? viewerUid,
    bool onlyLiked = false,
  }) async {
    const batchSize = 10;
    final stories = <Story>[];
    for (var start = 0; start < documents.length; start += batchSize) {
      final end = (start + batchSize < documents.length)
          ? start + batchSize
          : documents.length;
      final batch = documents.sublist(start, end);
      final likes = await Future.wait(
        batch.map((doc) => doc.reference.collection('likes').doc(likedByUid).get()),
      );
      for (var index = 0; index < batch.length; index++) {
        final liked = likes[index].exists;
        if (onlyLiked && !liked) continue;
        stories.add(
          _storyFromDoc(batch[index], viewerUid: viewerUid)
              .copyWith(isLikedByCurrentUser: liked),
        );
      }
    }
    return stories;
  }

  Future<List<Story>> fetchRecommendedStories(String currentUid) async {
    final result = await _db.collection('stories')
        .orderBy('createdAt', descending: true).limit(10).get();
    return _loadStoriesWithLikeState(result.docs, likedByUid: currentUid, viewerUid: currentUid);
  }

  Future<List<Story>> fetchStoriesByCategory(String category, String currentUid) async {
    final result = await _db.collection('stories').where('category', isEqualTo: category)
        .orderBy('createdAt', descending: true).limit(30).get();
    return _loadStoriesWithLikeState(result.docs, likedByUid: currentUid, viewerUid: currentUid);
  }

  Future<List<Story>> fetchCreatedStories(String creatorUid, {String? viewerUid}) async {
    final result = await _db.collection('stories').where('creatorId', isEqualTo: creatorUid)
        .orderBy('createdAt', descending: true).limit(100).get();
    return _loadStoriesWithLikeState(
      result.docs,
      likedByUid: viewerUid ?? _uid,
      viewerUid: viewerUid,
    );
  }

  Future<List<Story>> fetchLikedStories(String uid, {String? viewerUid}) async {
    final result = await _db.collection('stories')
        .orderBy('createdAt', descending: true).limit(100).get();
    return _loadStoriesWithLikeState(
      result.docs,
      likedByUid: uid,
      viewerUid: viewerUid,
      onlyLiked: true,
    );
  }

  Future<List<Chapter>> fetchStoryChapters(String storyId) async {
    final snapshot = await _db.collection('stories').doc(storyId)
        .collection('chapters').orderBy('order').get();
    return snapshot.docs.map((doc) {
      final data = doc.data();
      final tint = data['tintColor'] as String? ?? 'ffcbc6c6';
      return Chapter(
        chapterId: doc.id,
        title: data['title'] as String? ?? '',
        coverImageUrl: data['coverImgUrl'] as String? ?? '',
        description: data['description'] as String? ?? '',
        lyrics: data['lyrics'] as String? ?? '',
        audioFileUrl: data['audioFileUrl'] as String? ?? '',
        playDuration: (data['playDuration'] as num?)?.toInt() ?? 0,
        tintColor: Color(int.parse('0x' + tint)),
      );
    }).toList();
  }

  Future<LiveChapterModel?> fetchLiveChapterForStory(String storyId) async {
    final snapshot = await _db.collection('liveChapters')
        .where('storyId', isEqualTo: storyId)
        .where('status', isEqualTo: 'live').limit(1).get();
    if (snapshot.docs.isEmpty) return null;
    return LiveChapterModel.fromJson({
      ...snapshot.docs.first.data(),
      r'$id': snapshot.docs.first.id,
    });
  }

  Future<void> deleteStoryChapter(String storyId, String chapterId) async {
    await _call('deleteFirebaseChapter').call({
      'storyId': storyId, 'chapterId': chapterId,
    });
  }

  Future<int> fetchLikesCount(String storyId) async {
    final doc = await _db.collection('stories').doc(storyId).get();
    return (doc.data()?['likes'] as num?)?.toInt() ?? 0;
  }

  Future<bool> checkIfStoryLikedByUser(String storyId, String uid) async {
    return (await _db.collection('stories').doc(storyId).collection('likes').doc(uid).get()).exists;
  }

  Future<StoryDetailState> loadStoryDetail(String storyId, String currentUid) async {
    final storyRef = _db.collection('stories').doc(storyId);
    final results = await Future.wait([
      storyRef.collection('chapters').orderBy('order').get(),
      storyRef.collection('likes').doc(currentUid).get(),
      storyRef.get(),
    ]);
    final chapterSnapshot = results[0] as QuerySnapshot<Map<String, dynamic>>;
    final likeSnapshot = results[1] as DocumentSnapshot<Map<String, dynamic>>;
    final storySnapshot = results[2] as DocumentSnapshot<Map<String, dynamic>>;
    final chapters = chapterSnapshot.docs.map((doc) {
      final data = doc.data();
      final tint = data['tintColor'] as String? ?? 'ffcbc6c6';
      return Chapter(
        chapterId: doc.id,
        title: data['title'] as String? ?? '',
        coverImageUrl: data['coverImgUrl'] as String? ?? '',
        description: data['description'] as String? ?? '',
        lyrics: data['lyrics'] as String? ?? '',
        audioFileUrl: data['audioFileUrl'] as String? ?? '',
        playDuration: (data['playDuration'] as num?)?.toInt() ?? 0,
        tintColor: Color(int.parse('0x' + tint)),
      );
    }).toList();
    final storyData = storySnapshot.data();
    final liveSnapshot = await _db.collection('liveChapters')
        .where('storyId', isEqualTo: storyId).where('status', isEqualTo: 'live').limit(1).get();
    LiveChapterModel? liveChapter;
    if (liveSnapshot.docs.isNotEmpty) {
      liveChapter = LiveChapterModel.fromJson({
        ...liveSnapshot.docs.first.data(),
        r'\$id': liveSnapshot.docs.first.id,
      });
    }
    return StoryDetailState(
      chapters: chapters,
      likesCount: (storyData?['likes'] as num?)?.toInt() ?? 0,
      isLikedByCurrentUser: likeSnapshot.exists,
      liveChapter: liveChapter,
    );
  }

  Future<StorySearchState> search(String query, String currentUid) async {
    final normalized = query.trim();
    if (normalized.isEmpty) return const StorySearchState();
    final end = normalized + '\uf8ff';
    final results = await Future.wait([
      _db.collection('stories').orderBy('title').startAt([normalized]).endAt([end]).limit(16).get(),
      _db.collection('users').orderBy('username').startAt([normalized.toLowerCase()]).endAt([normalized.toLowerCase() + '\uf8ff']).limit(16).get(),
    ]);
    final storyDocs = results[0];
    final userDocs = results[1];
    final stories = <Story>[];
    for (final doc in storyDocs.docs) {
      final liked = await doc.reference.collection('likes').doc(currentUid).get();
      stories.add(_storyFromDoc(doc, viewerUid: currentUid).copyWith(isLikedByCurrentUser: liked.exists));
    }
    return StorySearchState(
      stories: stories,
      users: userDocs.docs.where((d) => d.id != currentUid)
          .map((d) => ResonateUser.fromRow(d.data(), d.id)).toList(),
    );
  }

  Future<void> addChaptersToStory(List<Chapter> chapters, String storyId) async {
    final payload = <Map<String, dynamic>>[];
    for (var i = 0; i < chapters.length; i++) {
      final chapter = chapters[i];
      final cover = chapter.coverImageUrl.startsWith('http') ? chapter.coverImageUrl
          : await _uploadStoryAsset(storyId, chapter.coverImageUrl, 'extra_' + i.toString() + '_cover');
      final audio = chapter.audioFileUrl.startsWith('http') ? chapter.audioFileUrl
          : await _uploadStoryAsset(storyId, chapter.audioFileUrl, 'extra_' + i.toString() + '_audio');
      payload.add({
        'id': chapter.chapterId, 'title': chapter.title,
        'description': chapter.description, 'coverImageUrl': cover,
        'audioFileUrl': audio, 'lyrics': chapter.lyrics,
        'playDuration': chapter.playDuration,
        'tintColor': chapter.tintColor.value.toRadixString(16),
      });
    }
    await _call('addFirebaseChapters').call({'storyId': storyId, 'chapters': payload});
  }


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
    final coverUrl = coverPath.startsWith('https://')
        ? coverPath
        : await _uploadStoryAsset(localId, coverPath, 'cover');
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
      'storyId': localId, 'title': title, 'description': description, 'category': category,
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
    final chapter = _db.collection('liveChapters').doc(roomId);
    final attendees = chapter.collection('attendees');
    return Stream<List<Map<String, dynamic>>>.multi((controller) {
      final chapterSubscription = chapter.snapshots().listen((snapshot) {
        if (!snapshot.exists || snapshot.data()?['status'] == 'ended') {
          controller.add(const [{'_chapterEnded': true}]);
        }
      }, onError: controller.addError);
      final attendeesSubscription = attendees.snapshots().listen((snapshot) {
        controller.add([
          for (final doc in snapshot.docs) {'uid': doc.id, ...doc.data()},
        ]);
      }, onError: controller.addError);
      controller.onCancel = () async {
        await chapterSubscription.cancel();
        await attendeesSubscription.cancel();
      };
    });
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

  Future<Map<String, dynamic>> extendRoomParticipantTime({
    required String roomId, String? targetUid,
  }) async {
    if (_alphaApi.isConfigured) {
      return _alphaApi.extendRoomParticipantTime(roomId: roomId, targetUid: targetUid);
    }
    final result = await _call('extendRoomParticipantTime').call({
      'roomId': roomId,
      if (targetUid != null) 'targetUid': targetUid,
    });
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> consumeDailyAction(String action, {String? roomId}) async {
    if (_alphaApi.isConfigured) return _alphaApi.consumeDailyAction(action, roomId: roomId);
    final result = await _call('grantDailyAction').call({
      'action': action,
      if (roomId != null) 'roomId': roomId,
    });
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
