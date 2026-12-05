import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

/// Test double for the trusted moderation callable. It deliberately simulates
/// the server-side effects instead of allowing the repository to write role
/// or membership changes directly from the client.
class FakeRoomModerationFunctions extends Fake implements FirebaseFunctions {
  FakeRoomModerationFunctions(this.firestore);

  final FakeFirebaseFirestore firestore;
  final calls = <({String name, Map<String, dynamic> data})>[];

  @override
  HttpsCallable httpsCallable(
    String name, {
    HttpsCallableOptions? options,
  }) => _FakeModerationCallable(this, name);
}

class _FakeModerationCallable extends Fake implements HttpsCallable {
  _FakeModerationCallable(this.parent, this.name);

  final FakeRoomModerationFunctions parent;
  final String name;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    final data = Map<String, dynamic>.from(parameters as Map);
    parent.calls.add((name: name, data: data));

    if (name != 'moderateRoomParticipant') {
      throw StateError('Unexpected callable in moderation test: $name');
    }

    final roomId = data['roomId'] as String;
    final targetUid = data['targetUid'] as String;
    final action = data['action'] as String;
    final room = parent.firestore.collection('rooms').doc(roomId);
    final participant = room.collection('participants').doc(targetUid);

    if (action == 'kick') {
      final existing = await participant.get();
      if (existing.exists) {
        await room.collection('kickedUsers').doc(targetUid).set({'uid': targetUid});
        await participant.delete();
        await room.update({
          'participantCount': FieldValue.increment(-1),
        });
      }
    } else {
      await participant.update({
        'isModerator': action == 'moderator',
        'isSpeaker': action == 'moderator' || action == 'speaker',
        'isMicOn': false,
        'hasRequestedToBeSpeaker': false,
      });
    }

    return _FakeCallableResult<T>(null as T);
  }
}

class _FakeCallableResult<T> extends Fake implements HttpsCallableResult<T> {
  _FakeCallableResult(this.data);

  @override
  final T data;
}
