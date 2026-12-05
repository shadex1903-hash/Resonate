import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/activity_status/data/repositories/activity_status_repository.dart';
import 'package:resonate/utils/enums/activity_status.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late ActivityStatusRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = ActivityStatusRepository(firestore: firestore);
  });

  test('loads one user status from the Firebase profile', () async {
    await firestore.collection('users').doc('u1').set({
      'activityStatus': 'dnd',
    });

    expect(await repo.loadStatus('u1'), ActivityStatus.dnd);
    expect(await repo.loadStatus('missing'), isNull);
  });

  test('loads statuses in batches for the requested user ids', () async {
    for (final entry in {
      'u1': 'online',
      'u2': 'dnd',
      'u3': 'invisible',
    }.entries) {
      await firestore.collection('users').doc(entry.key).set({
        'activityStatus': entry.value,
      });
    }

    final statuses = await repo.loadStatuses({'u1', 'u2', 'u3', 'missing'});

    expect(statuses, {
      'u1': ActivityStatus.online,
      'u2': ActivityStatus.dnd,
      'u3': ActivityStatus.invisible,
    });
  });

  test('writes status to the Firebase user profile', () async {
    await firestore.collection('users').doc('me').set({'uid': 'me'});

    await repo.setStatus(uid: 'me', status: ActivityStatus.offline);

    expect(
      (await firestore.collection('users').doc('me').get())
          .data()?['activityStatus'],
      'offline',
    );
  });

  test('streams status changes from Firestore user documents', () async {
    await firestore.collection('users').doc('friend').set({
      'activityStatus': 'online',
    });
    final seen = <({String uid, ActivityStatus status})>[];
    final initialSnapshot = Completer<void>();
    final changedStatus = Completer<void>();
    final sub = repo.activityStatusStream().listen((event) {
      seen.add(event);
      if (event.uid == 'friend' && event.status == ActivityStatus.online &&
          !initialSnapshot.isCompleted) {
        initialSnapshot.complete();
      }
      if (event.uid == 'friend' && event.status == ActivityStatus.dnd &&
          !changedStatus.isCompleted) {
        changedStatus.complete();
      }
    });

    // Wait until the initial Firestore snapshot has been delivered before
    // mutating the document, so the test cannot race stream subscription.
    await initialSnapshot.future.timeout(const Duration(seconds: 5));
    await firestore.collection('users').doc('friend').update({
      'activityStatus': 'dnd',
    });
    await changedStatus.future.timeout(const Duration(seconds: 5));
    await sub.cancel();

    expect(
      seen.any((event) =>
          event.uid == 'friend' && event.status == ActivityStatus.dnd),
      isTrue,
    );
  });
}
