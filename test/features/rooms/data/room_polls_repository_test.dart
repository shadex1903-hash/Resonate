import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/rooms/data/repositories/room_polls_repository.dart';
import 'package:resonate/features/rooms/model/poll.dart';
import 'package:resonate/features/rooms/model/poll_vote.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late RoomPollsRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = RoomPollsRepository(firestore: firestore);
  });

  Poll makePoll({String id = 'p1', String roomId = 'r1'}) => Poll(
    pollId: id,
    roomId: roomId,
    question: 'Favorite color?',
    options: const ['red', 'blue'],
    createdBy: 'owner',
  );

  PollVote makeVote({
    String id = 'v1',
    String pollId = 'p1',
    String roomId = 'r1',
    String uid = 'u1',
    int optionIndex = 0,
  }) => PollVote(
    voteId: id,
    pollId: pollId,
    roomId: roomId,
    uid: uid,
    optionIndex: optionIndex,
  );

  test('creates and loads polls for the selected room', () async {
    await repo.createPoll(makePoll());
    await repo.createPoll(makePoll(id: 'p2', roomId: 'other'));

    final polls = await repo.loadPolls('r1');
    expect(polls, hasLength(1));
    expect(polls.single.pollId, 'p1');
    expect(polls.single.options, ['red', 'blue']);
  });

  test('closes a poll', () async {
    await repo.createPoll(makePoll());
    await repo.closePoll('p1');
    final polls = await repo.loadPolls('r1');
    expect(polls.single.isClosed, isTrue);
  });

  test('casts and changes votes; supports room and poll lookups', () async {
    await repo.castVote(makeVote());
    await repo.castVote(makeVote(id: 'v2', uid: 'u2', optionIndex: 1));
    expect(await repo.loadVotes('r1'), hasLength(2));
    expect(await repo.loadVotesForPoll('p1'), hasLength(2));

    await repo.changeVote(makeVote(optionIndex: 1));
    final votes = await repo.loadVotesForPoll('p1');
    expect(votes.firstWhere((v) => v.voteId == 'v1').optionIndex, 1);
  });

  test('loads voter profiles in chunks and handles empty ids', () async {
    await firestore.collection('users').doc('u1').set({
      'name': 'One',
      'profileImageUrl': 'https://example.com/one.png',
    });
    await firestore.collection('users').doc('u2').set({'username': 'Two'});

    expect(await repo.loadVoterProfiles({}), isEmpty);
    final profiles = await repo.loadVoterProfiles({'u1', 'u2'});
    expect(profiles, hasLength(2));
    expect(profiles.firstWhere((p) => p.uid == 'u1').name, 'One');
    expect(
      profiles.firstWhere((p) => p.uid == 'u1').avatarUrl,
      'https://example.com/one.png',
    );
    expect(profiles.firstWhere((p) => p.uid == 'u2').name, 'Two');
  });

  test('poll stream emits create and update events', () async {
    final events = <({Poll poll, String action})>[];
    final sub = repo.pollStream('r1').listen(events.add);
    await Future<void>.delayed(Duration.zero);
    await repo.createPoll(makePoll());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await repo.closePoll('p1');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();

    expect(events.map((e) => e.action), containsAll(['create', 'update']));
  });

  test('vote stream emits created votes', () async {
    final events = <({PollVote vote, String action})>[];
    final sub = repo.voteStream('r1').listen(events.add);
    await Future<void>.delayed(Duration.zero);
    await repo.castVote(makeVote());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();

    expect(events, hasLength(1));
    expect(events.single.vote.voteId, 'v1');
    expect(events.single.action, 'create');
  });
}
