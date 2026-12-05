import 'dart:async';
import 'package:resonate/utils/dev_log.dart';

import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/live_audio/data/services/livekit_controller.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';
import 'package:resonate/features/stories/data/repositories/recorded_chapters_repository.dart';
import 'package:resonate/features/stories/data/services/whisper_transcription_service.dart';
import 'package:resonate/features/stories/model/live_chapter_attendees_model.dart';
import 'package:resonate/routes/app_router.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:resonate/features/stories/model/live_chapter_model.dart';
import 'package:resonate/features/stories/model/live_chapter_state.dart';
import 'package:resonate/features/settings/data/whisper_model_setting.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/live_chapter_coordinator.g.dart';

// Data-layer coordinator for a live audio-chapter session
@Riverpod(keepAlive: true)
class LiveChapter extends _$LiveChapter {
  StreamSubscription<List<Map<String, dynamic>>>? _attendeesSub;

  @override
  LiveChapterState build() {
    ref.onDispose(() => _attendeesSub?.cancel());
    return const LiveChapterState();
  }

  bool get isAdmin {
    final model = state.model;
    if (model == null) return false;
    return model.authorUid == ref.read(requireUserProvider).uid;
  }

  bool checkUserIsAdmin(String uid) => state.model?.authorUid == uid;

  Future<void> startLiveChapter({
    required String chapterTitle,
    required String chapterDescription,
    required String storyId,
    required String storyName,
    String? roomId,
  }) async {
    if (roomId != null && roomId.isEmpty) {
      throw ArgumentError.value(roomId, 'roomId');
    }
    final user = ref.read(requireUserProvider);
    final repo = ref.read(firebaseSocialRepositoryProvider);
    final room = await repo.createLiveKitRoom(
      name: chapterTitle,
      description: chapterDescription,
      capacity: 100,
    );
    final livekitRoomId = (room['livekit_room'] as Map)['name'] as String;
    final join = (
      liveKitUri: room['livekit_socket_url'] as String,
      roomToken: room['access_token'] as String,
    );
    final model = LiveChapterModel(
      livekitRoomId: livekitRoomId,
      authorUid: user.uid,
      authorProfileImageUrl: user.profileImageUrl ?? '',
      authorName: user.displayName,
      chapterTitle: chapterTitle,
      chapterDescription: chapterDescription,
      storyId: storyId,
      attendees: LiveChapterAttendeesModel(
        liveChapterId: livekitRoomId,
        users: [
          LiveChapterAttendee(
            id: user.uid,
            name: user.displayName,
            profileImageUrl: user.profileImageUrl,
          ),
        ],
        userIds: [user.uid],
      ),
      id: livekitRoomId,
    );

    try {
      await repo.createLiveChapter(
        livekitRoomId: livekitRoomId,
        storyId: storyId,
        chapterTitle: chapterTitle,
        chapterDescription: chapterDescription,
      );
      final connected = await ref
          .read(liveKitControllerProvider.notifier)
          .connect(
            liveKitUri: join.liveKitUri,
            roomToken: join.roomToken,
            isLiveChapter: true,
          );
      if (!connected) throw StateError('Unable to connect to the live chapter room');
    } catch (_) {
      try { await repo.endLiveChapter(livekitRoomId); } catch (_) {}
      try { await repo.deleteLiveKitRoom(livekitRoomId); } catch (_) {}
      rethrow;
    }

    state = state.copyWith(model: model);
    _listenForAttendees(livekitRoomId);
  }

  Future<void> joinLiveChapter(String roomId, LiveChapterModel data) async {
    final repo = ref.read(firebaseSocialRepositoryProvider);
    final user = ref.read(requireUserProvider);
    final attendees = data.attendees ?? LiveChapterAttendeesModel(
      liveChapterId: roomId, users: const [], userIds: const [],
    );
    final existingIds = attendees.users.map((e) => e.id).toSet();
    final updatedUsers = existingIds.contains(user.uid) ? attendees.users : [
      ...attendees.users,
      LiveChapterAttendee(id: user.uid, name: user.displayName, profileImageUrl: user.profileImageUrl),
    ];
    final joinedModel = data.copyWith(attendees: attendees.copyWith(
      users: updatedUsers,
      userIds: updatedUsers.map((e) => e.id).toList(),
    ));
    state = state.copyWith(model: joinedModel);
    final join = await repo.joinLiveKitRoom(roomId);
    try {
      await repo.joinLiveChapter(roomId);
    } catch (_) {
      try { await repo.leaveLiveChapter(roomId); } catch (_) {}
      rethrow;
    }
    final connected = await ref
        .read(liveKitControllerProvider.notifier)
        .connect(
          liveKitUri: join['livekit_socket_url'] as String,
          roomToken: join['access_token'] as String,
          isLiveChapter: true,
        );
    if (!connected) {
      await repo.leaveLiveChapter(roomId);
      throw StateError('Unable to connect to the live chapter room');
    }
    // Preserve the attendee we added above; replacing this with the stale
    // incoming model would immediately drop the joining user from state.
    state = state.copyWith(model: joinedModel);
    _listenForAttendees(roomId);
  }

  void _listenForAttendees(String roomId) {
    final repo = ref.read(firebaseSocialRepositoryProvider);
    _attendeesSub?.cancel();
    _attendeesSub = repo.watchLiveChapterAttendees(roomId).listen((rows) async {
      final model = state.model;
      if (model == null || !ref.mounted) return;
      if (rows.any((row) => row['_chapterEnded'] == true)) {
        // The host initiates its own teardown. A server-side ended marker
        // must only eject listeners, not race the host's transcription/archive.
        if (model.authorUid == ref.read(requireUserProvider).uid) return;
        await _attendeesSub?.cancel();
        _attendeesSub = null;
        await ref.read(liveKitControllerProvider.notifier).disconnect();
        if (!ref.mounted) return;
        state = const LiveChapterState();
        ref.read(routerProvider).go(RoutePaths.tabview);
        return;
      }
      final users = rows.map((row) {
        final id = row['uid'] ?? row['id'];
        if (id is! String || id.isEmpty) return null;
        return LiveChapterAttendee(
          id: id,
          name: row['name'] as String?,
          profileImageUrl: row['profileImageUrl'] as String?,
        );
      }).whereType<LiveChapterAttendee>().toList();
      final attendees = LiveChapterAttendeesModel(
        liveChapterId: roomId,
        users: users,
        userIds: users.map((e) => e.id).toList(),
      );
      state = state.copyWith(model: model.copyWith(attendees: attendees));
    }, onError: (Object error, StackTrace stack) {
      log('Firebase live chapter attendee stream failed: $error');
    });
  }

  Future<void> turnOnMic() async {
    if (!state.isMicOn) {
      final roomId = state.model?.id;
      if (roomId == null) throw StateError('Live Chapter room is not active.');
      await ref.read(firebaseSocialRepositoryProvider).consumeDailyAction('micEntries', roomId: roomId);
    }
    await ref.read(liveKitControllerProvider.notifier).setMicrophoneEnabled(true);
    state = state.copyWith(isMicOn: true);
  }

  Future<void> turnOffMic() async {
    await ref.read(liveKitControllerProvider.notifier).setMicrophoneEnabled(false);
    state = state.copyWith(isMicOn: false);
  }

  Future<void> setRecording(bool recording) =>
      ref.read(liveKitControllerProvider.notifier).setRecording(recording);

  Future<void> leaveRoom() async {
    final model = state.model;
    if (model == null) return;
    await _attendeesSub?.cancel();
    try {
      await ref.read(firebaseSocialRepositoryProvider).leaveLiveChapter(model.id);
    } finally {
      await ref.read(liveKitControllerProvider.notifier).disconnect();
      state = const LiveChapterState();
      ref.read(routerProvider).go(RoutePaths.tabview);
    }
  }

  Future<void> endLiveChapter() async {
    final model = state.model;
    if (model == null) return;
    final repo = ref.read(firebaseSocialRepositoryProvider);
    await ref.read(liveKitControllerProvider.notifier).setRecording(false);
    try { await repo.endLiveChapter(model.id); }
    catch (e) { log('endLiveChapter: Firebase record update failed: $e'); }
    try { await repo.deleteLiveKitRoom(model.livekitRoomId); }
    catch (e) { log('endLiveChapter: LiveKit room deletion failed: $e'); }
    await _attendeesSub?.cancel();
    try { await ref.read(liveKitControllerProvider.notifier).disconnect(); }
    catch (e) { log('endLiveChapter: disconnect failed: $e'); }
    state = state.copyWith(transcript: const AsyncValue.loading());
    unawaited(_transcribeAndArchive(model));
  }

  Future<void> _transcribeAndArchive(LiveChapterModel model) async {
    final transcript = await AsyncValue.guard(() async {
      final whisperModel = await ref.read(whisperModelSettingProvider.future);
      return ref
          .read(whisperTranscriptionServiceProvider(whisperModel))
          .transcribeChapter(model.livekitRoomId);
    });
    // Archived when failed, so a recording whose chapter was never published is still listed and deletable.
    try {
      await ref.read(recordedChaptersRepositoryProvider).save(
            id: model.livekitRoomId,
            title: model.chapterTitle,
            description: model.chapterDescription,
            transcript: transcript.value ?? '',
          );
    } catch (e) {
      log('endLiveChapter: archiving the recording failed: $e');
    }
    // A reset or a new chapter in the meantime owns the state now.
    if (!ref.mounted || state.model?.id != model.id) return;
    state = state.copyWith(transcript: transcript);
  }

  void reset() {
    _attendeesSub?.cancel();
    _attendeesSub = null;
    state = const LiveChapterState();
  }
}
