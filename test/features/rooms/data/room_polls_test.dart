import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/rooms/data/room_polls.dart';
import 'package:resonate/features/rooms/model/poll.dart';
import 'package:resonate/features/rooms/model/poll_vote.dart';

import '../../../helpers/test_root_container.dart';

const _roomId = 'room-1';

Future<void> _seedPoll(
  FakeFirebaseFirestore firestore, {
  String id = 'p1',
  bool closed = false,
}) => firestore.collection('roomPolls').doc(id).set({
  'roomId': _roomId,
  'question': 'Question?',
  'options': ['A', 'B'],
  'createdBy': 'me',
  'isClosed': closed,
  'createdAt': DateTime.utc(2026, 1, 1),
});

Future<void> _seedVote(
  FakeFirebaseFirestore firestore, {
  String id = 'v1',
  String uid = 'other',
  int option = 0,
}) => firestore.collection('roomPollVotes').doc(id).set({
  'pollId': 'p1',
  'roomId': _roomId,
  'uid': uid,
  'optionIndex': option,
});

void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() {
    firestore = FakeFirebaseFirestore();
  });

  Future<dynamic> open({FakeActivityRecorder? recorder}) =>
      installTestRootContainer(
        authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
        firestore: firestore,
        activityRecorder: recorder,
      );

  Future<void> buildPolls(dynamic container) async {
    container.listen(roomPollsProvider(_roomId), (_, _) {});
    await container.read(roomPollsProvider(_roomId).future);
  }

  group('RoomPollsNotifier with Firestore', () {
    test('loads polls and votes from their Firebase collections', () async {
      await _seedPoll(firestore);
      await _seedPoll(firestore, id: 'p2', closed: true);
      await _seedVote(firestore);

      final container = await open();
      await buildPolls(container);

      final state = container.read(roomPollsProvider(_roomId)).value!;
      expect(state.polls, hasLength(2));
      expect(state.pollById('p1')!.question, 'Question?');
      expect(state.pollById('p2')!.isClosed, isTrue);
      expect(state.votes, hasLength(1));
      expect(state.votes.single.uid, 'other');
    });

    test('realtime poll changes update the notifier state', () async {
      await _seedPoll(firestore);
      final container = await open();
      await buildPolls(container);

      await firestore.collection('roomPolls').doc('p1').update({
        'isClosed': true,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        container.read(roomPollsProvider(_roomId)).value!.pollById('p1')!.isClosed,
        isTrue,
      );
    });

    test('a first vote is written to Firestore and counted once', () async {
      await _seedPoll(firestore);
      final recorder = FakeActivityRecorder();
      final container = await open(recorder: recorder);
      await buildPolls(container);

      final ok = await container
          .read(roomPollsProvider(_roomId).notifier)
          .vote(pollId: 'p1', optionIndex: 1);

      expect(ok, isTrue);
      final votes = await firestore.collection('roomPollVotes').get();
      expect(votes.docs, hasLength(1));
      expect(votes.docs.single.data()['uid'], 'me');
      expect(votes.docs.single.data()['optionIndex'], 1);
      expect(recorder.interactions, [1]);
    });

    test('changing an existing vote updates the same Firestore row', () async {
      await _seedPoll(firestore);
      await _seedVote(firestore, uid: 'me', option: 0);
      final container = await open();
      await buildPolls(container);

      final ok = await container
          .read(roomPollsProvider(_roomId).notifier)
          .vote(pollId: 'p1', optionIndex: 1);

      expect(ok, isTrue);
      final votes = await firestore.collection('roomPollVotes').get();
      expect(votes.docs, hasLength(1));
      expect(votes.docs.single.id, 'v1');
      expect(votes.docs.single.data()['optionIndex'], 1);
    });

    test('closed polls reject votes', () async {
      await _seedPoll(firestore, closed: true);
      final container = await open();
      await buildPolls(container);

      final ok = await container
          .read(roomPollsProvider(_roomId).notifier)
          .vote(pollId: 'p1', optionIndex: 0);

      expect(ok, isFalse);
      expect((await firestore.collection('roomPollVotes').get()).docs, isEmpty);
    });

    test('closes a poll in Firestore', () async {
      await _seedPoll(firestore);
      final container = await open();
      await buildPolls(container);

      final ok = await container
          .read(roomPollsProvider(_roomId).notifier)
          .closePoll('p1');

      expect(ok, isTrue);
      expect(
        (await firestore.collection('roomPolls').doc('p1').get())
            .data()!['isClosed'],
        isTrue,
      );
    });

    test('missing poll cannot be closed', () async {
      final container = await open();
      await buildPolls(container);

      expect(
        await container.read(roomPollsProvider(_roomId).notifier).closePoll('missing'),
        isFalse,
      );
    });
  });
}
