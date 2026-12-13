import 'dart:async';
import 'package:resonate/utils/dev_log.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/data/repositories/friends_repository.dart';
import 'package:resonate/features/friends/model/friends_model.dart';
import 'package:resonate/features/friends/model/friends_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/friends.g.dart';

// Data-layer cache of the user's friends + incoming requests
@Riverpod(keepAlive: true)
class FriendsNotifier extends _$FriendsNotifier {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _friendsSub;

  final Set<String> _requestsInFlight = <String>{};
  final Set<String> _relationshipMutationsInFlight = <String>{};
  bool _pendingRealtimeRefresh = false;

  @override
  Future<FriendsState> build() async {
    ref.onDispose(_cancelSub);
    final uid = ref.watch(currentUserProvider)?.uid;
    if (uid == null) return const FriendsState();

    final repo = ref.watch(friendsRepositoryProvider);
    // Attach the listener before the initial read. Otherwise a friend request
    // created between loadFriends() and listen() is permanently missed until
    // the next unrelated change.
    await _cancelSub();
    _pendingRealtimeRefresh = false;
    _friendsSub = repo.friendsStream(uid).listen((_) {
      if (state.value == null) {
        _pendingRealtimeRefresh = true;
      } else {
        unawaited(_refreshQuietly());
      }
    });

    var lists = await repo.loadFriends(uid);
    if (_pendingRealtimeRefresh && ref.mounted) {
      _pendingRealtimeRefresh = false;
      lists = await repo.loadFriends(uid);
    }

    return FriendsState(friends: lists.friends, friendRequests: lists.requests);
  }

  Future<void> sendFriendRequest({
    required String recieverId,
    required String recieverProfileImageUrl,
    required String recieverUsername,
    required String recieverName,
    required double recieverRating,
  }) async {
    if (!_requestsInFlight.add(recieverId)) return;
    try {
      if (state.value?.relationWith(recieverId) != null) return;

      final model = await ref.read(friendsRepositoryProvider).sendFriendRequest(
        sender: ref.read(requireUserProvider),
        recieverId: recieverId,
        recieverProfileImageUrl: recieverProfileImageUrl,
        recieverUsername: recieverUsername,
        recieverName: recieverName,
        recieverRating: recieverRating,
      );

      final current = state.value;
      if (current == null || !ref.mounted) return;
      state = AsyncData(
        current.copyWith(friendRequests: [...current.friendRequests, model]),
      );
    } finally {
      _requestsInFlight.remove(recieverId);
    }
  }

  Future<void> acceptFriendRequest(FriendsModel friendModel) async {
    final mutationKey = 'accept:${friendModel.docId}';
    if (!_relationshipMutationsInFlight.add(mutationKey)) return;
    try {
      final updated = await ref
          .read(friendsRepositoryProvider)
          .acceptFriendRequest(friendModel);

      final current = state.value;
      if (current == null || !ref.mounted) return;
      final friends = [
        for (final friend in current.friends)
          if (friend.docId != updated.docId) friend,
        updated,
      ];
      state = AsyncData(
        current.copyWith(
          friends: friends,
          friendRequests: current.friendRequests
              .where((request) => request.docId != friendModel.docId)
              .toList(),
        ),
      );
    } finally {
      _relationshipMutationsInFlight.remove(mutationKey);
    }
  }

  Future<void> declineFriendRequest(FriendsModel friendModel) async {
    final mutationKey = 'decline:${friendModel.docId}';
    if (!_relationshipMutationsInFlight.add(mutationKey)) return;
    try {
      await ref.read(friendsRepositoryProvider).deleteFriendRow(friendModel.docId);

      final current = state.value;
      if (current == null || !ref.mounted) return;
      state = AsyncData(
        current.copyWith(
          friendRequests: current.friendRequests
              .where((request) => request.docId != friendModel.docId)
              .toList(),
        ),
      );
    } finally {
      _relationshipMutationsInFlight.remove(mutationKey);
    }
  }

  Future<void> removeFriend(FriendsModel friendModel) async {
    final mutationKey = 'remove:${friendModel.docId}';
    if (!_relationshipMutationsInFlight.add(mutationKey)) return;
    try {
      await ref.read(friendsRepositoryProvider).deleteFriendRow(friendModel.docId);

      final current = state.value;
      if (current == null || !ref.mounted) return;
      state = AsyncData(
        current.copyWith(
          friends: current.friends
              .where((friend) => friend.docId != friendModel.docId)
              .toList(),
          friendRequests: current.friendRequests
              .where((request) => request.docId != friendModel.docId)
              .toList(),
        ),
      );
    } finally {
      _relationshipMutationsInFlight.remove(mutationKey);
    }
  }

  // Realtime sync
  Future<void> _refreshQuietly() async {
    try {
      final uid = ref.read(requireUserProvider).uid;
      final lists = await ref.read(friendsRepositoryProvider).loadFriends(uid);
      if (!ref.mounted) return;
      state = AsyncData(
        FriendsState(friends: lists.friends, friendRequests: lists.requests),
      );
    } catch (e) {
      log('Friends realtime refresh failed: $e');
    }
  }

  // Nulls the field before the async cancel
  Future<void> _cancelSub() async {
    final sub = _friendsSub;
    _friendsSub = null;
    await sub?.cancel();
  }
}
