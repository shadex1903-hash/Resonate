import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/interests/data/repositories/interests_repository.dart';
import 'package:resonate/features/interests/model/interest.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late InterestsRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = InterestsRepository(firestore: firestore);
  });

  group('loadInterests', () {
    test('maps stored wire values and ignores unknown values', () async {
      await firestore.collection('users').doc('u1').set({
        'interests': ['music', 'ai', 'unknown'],
      });

      expect(await repo.loadInterests('u1'), [Interest.music, Interest.ai]);
    });

    test('reads an unwritten field as no interests', () async {
      await firestore.collection('users').doc('u1').set({'username': 'u1'});
      expect(await repo.loadInterests('u1'), isEmpty);
    });
  });

  test('setInterests writes wire values without replacing profile fields', () async {
    await firestore.collection('users').doc('u1').set({'username': 'person'});
    await repo.setInterests(
      uid: 'u1',
      interests: [Interest.fitness, Interest.anime],
    );

    final data = (await firestore.collection('users').doc('u1').get()).data()!;
    expect(data['interests'], ['fitness', 'anime']);
    expect(data['username'], 'person');
    expect(data['updatedAt'], isNotNull);
  });

  group('usersWithInterests', () {
    test('does not query for an empty selection', () async {
      expect(await repo.usersWithInterests(const {}), isEmpty);
    });

    test('matches selected interests and excludes the caller', () async {
      await firestore.collection('users').doc('me').set({
        'username': 'me',
        'interests': ['music'],
      });
      await firestore.collection('users').doc('u2').set({
        'name': 'Person u2',
        'username': 'u2',
        'profileImageUrl': 'https://example.com/u2.jpg',
        'interests': ['music', 'gaming'],
        'ratingTotal': 8.0,
        'ratingCount': 2,
      });
      final users = await repo.usersWithInterests(
        {Interest.music, Interest.ai},
        excludeUid: 'me',
      );

      expect(users, hasLength(1));
      expect(users.single.uid, 'u2');
      expect(users.single.userName, 'u2');
      expect(users.single.interests, ['music', 'gaming']);
      expect(users.single.userRating, 4.0);
    });

    test('honours the requested result limit', () async {
      for (var i = 0; i < 4; i++) {
        await firestore.collection('users').doc('u$i').set({
          'name': 'Person $i',
          'username': 'u$i',
          'interests': ['music'],
          'ratingTotal': 0.0,
          'ratingCount': 0,
        });
      }

      final users = await repo.usersWithInterests(
        {Interest.music},
        limit: 2,
      );
      expect(users, hasLength(2));
    });
  });
}
