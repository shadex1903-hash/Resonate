import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/utils/dev_log.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/features/rooms/model/appwrite_room.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/live_rooms.g.dart';

// Firestore-backed cache of live rooms.
@Riverpod(keepAlive: true)
class LiveRooms extends _$LiveRooms {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _roomSub;

  @override
  Future<List<AppwriteRoom>> build() async {
    final userUid = ref.read(requireUserProvider).uid;
    _subscribe(userUid);
    return ref.watch(roomsRepositoryProvider).loadRooms(userUid);
  }

  void _subscribe(String userUid) {
    final repo = ref.read(roomsRepositoryProvider);
    _roomSub = repo.roomStream().listen((snapshot) async {
      for (final change in snapshot.docChanges) {
        try {
          final roomId = change.doc.id;
          if (change.type == DocumentChangeType.removed) {
            removeLocally(roomId);
            continue;
          }
          final payload = change.doc.data() ?? <String, dynamic>{};
          final reported = List<String>.from(
            payload['reportedUsers'] as List? ?? const [],
          );
          if (reported.contains(userUid)) {
            removeLocally(roomId);
            continue;
          }
          final rooms = state.value;
          if (rooms == null) continue;
          final index = rooms.indexWhere((room) => room.id == roomId);
          if (index >= 0) {
            _replace(index, _patched(rooms[index], payload));
            continue;
          }
          final room = await repo.getRoomById(roomId, userUid);
          if (room == null || !ref.mounted) continue;
          addLocally(room);
        } catch (e) {
          log('live rooms listener error: $e');
        }
      }
    });
    ref.onDispose(() {
      _roomSub?.cancel();
      _roomSub = null;
    });
  }

  AppwriteRoom _patched(AppwriteRoom room, Map<String, dynamic> payload) =>
      room.copyWith(
        name: payload['name'] as String? ?? room.name,
        description: payload['description'] as String? ?? room.description,
        totalParticipants:
            (payload['participantCount'] as num?)?.toInt() ??
            room.totalParticipants,
        tags: payload['tags'] is List
            ? List<String>.from(payload['tags'] as List)
            : room.tags,
      );

  void _replace(int index, AppwriteRoom room) {
    final rooms = state.value;
    if (rooms == null || index < 0 || index >= rooms.length) return;
    state = AsyncData([
      for (var i = 0; i < rooms.length; i++)
        if (i == index) room else rooms[i],
    ]);
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async {
      final userUid = ref.read(requireUserProvider).uid;
      return ref.read(roomsRepositoryProvider).loadRooms(userUid);
    });
  }

  void addLocally(AppwriteRoom room) {
    final rooms = state.value;
    if (rooms == null || rooms.any((existing) => existing.id == room.id)) return;
    state = AsyncData([room, ...rooms]);
  }

  void removeLocally(String roomId) {
    final rooms = state.value;
    if (rooms == null) return;
    state = AsyncData([for (final room in rooms) if (room.id != roomId) room]);
  }
}
