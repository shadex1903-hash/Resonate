import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/rooms/model/poll.dart';
import 'package:resonate/features/rooms/model/poll_vote.dart';
import 'package:resonate/features/rooms/model/voter_profile.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/room_polls_repository.g.dart';

@Riverpod(keepAlive: true)
RoomPollsRepository roomPollsRepository(Ref ref) =>
    RoomPollsRepository(firestore: ref.watch(firestoreProvider));

class RoomPollsRepository {
  RoomPollsRepository({required FirebaseFirestore firestore})
      : _firestore = firestore;

  final FirebaseFirestore _firestore;
  static const _pageSize = 100;

  CollectionReference<Map<String, dynamic>> get _polls =>
      _firestore.collection('roomPolls');
  CollectionReference<Map<String, dynamic>> get _votes =>
      _firestore.collection('roomPollVotes');
  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Future<List<Poll>> loadPolls(String roomId) async {
    final result = await _polls
        .where('roomId', isEqualTo: roomId)
        .orderBy('createdAt')
        .limit(_pageSize)
        .get();
    return result.docs
        .map((doc) => Poll.fromJson({...doc.data(), r'$id': doc.id}))
        .toList();
  }

  Future<List<PollVote>> loadVotes(String roomId) =>
      _loadVotesWhere(_votes.where('roomId', isEqualTo: roomId));

  Future<List<PollVote>> loadVotesForPoll(String pollId) =>
      _loadVotesWhere(_votes.where('pollId', isEqualTo: pollId));

  Future<List<PollVote>> _loadVotesWhere(
    Query<Map<String, dynamic>> query,
  ) async {
    final votes = <PollVote>[];
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      var page = query.orderBy(FieldPath.documentId).limit(_pageSize);
      if (cursor != null) page = page.startAfterDocument(cursor);
      final result = await page.get();
      votes.addAll(result.docs.map(
        (doc) => PollVote.fromJson({...doc.data(), r'$id': doc.id}),
      ));
      if (result.docs.length < _pageSize) break;
      cursor = result.docs.last;
    }
    return votes;
  }

  Future<List<VoterProfile>> loadVoterProfiles(Set<String> uids) async {
    if (uids.isEmpty) return const [];
    final ids = uids.toList();
    final profiles = <VoterProfile>[];
    for (var i = 0; i < ids.length; i += 30) {
      final end = i + 30 > ids.length ? ids.length : i + 30;
      final chunk = ids.sublist(i, end);
      final result = await _users.where(FieldPath.documentId, whereIn: chunk).get();
      profiles.addAll(result.docs.map((doc) {
        final data = doc.data();
        return VoterProfile(
          uid: doc.id,
          name: (data['name'] as String?) ??
              (data['username'] as String?) ??
              '',
          avatarUrl: data['profileImageUrl'] as String? ??
              data['photoUrl'] as String?,
        );
      }));
    }
    return profiles;
  }

  Future<void> createPoll(Poll poll) async {
    await _polls.doc(poll.pollId).set({
      ...poll.toJsonForUpload(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> closePoll(String pollId) async {
    await _polls.doc(pollId).update({'isClosed': true});
  }

  Future<void> castVote(PollVote vote) async {
    await _votes.doc(vote.voteId).set(vote.toJsonForUpload());
  }

  Future<void> changeVote(PollVote vote) async {
    await _votes.doc(vote.voteId).update({'optionIndex': vote.optionIndex});
  }

  Stream<({Poll poll, String action})> pollStream(String roomId) =>
      _polls.where('roomId', isEqualTo: roomId).snapshots().expand(
        (snapshot) => snapshot.docChanges.map((change) => (
          poll: Poll.fromJson({
            ...change.doc.data()!,
            r'$id': change.doc.id,
          }),
          action: switch (change.type) {
            DocumentChangeType.added => 'create',
            DocumentChangeType.modified => 'update',
            DocumentChangeType.removed => 'delete',
          },
        )),
      );

  Stream<({PollVote vote, String action})> voteStream(String roomId) =>
      _votes.where('roomId', isEqualTo: roomId).snapshots().expand(
        (snapshot) => snapshot.docChanges.map((change) => (
          vote: PollVote.fromJson({
            ...change.doc.data()!,
            r'$id': change.doc.id,
          }),
          action: switch (change.type) {
            DocumentChangeType.added => 'create',
            DocumentChangeType.modified => 'update',
            DocumentChangeType.removed => 'delete',
          },
        )),
      );
}
