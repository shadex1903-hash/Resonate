import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/interests/data/my_interests.dart';
import 'package:resonate/features/interests/model/interest.dart';

import '../../../helpers/test_root_container.dart';

void main() {
  late FakeFirebaseFirestore firestore;

  ProviderContainer makeContainer({bool signedIn = true}) {
    final container = ProviderContainer(
      overrides: [
        firestoreProvider.overrideWithValue(firestore),
        currentUserProvider.overrideWithValue(
          signedIn ? fakeAuthUser(uid: 'me') : null,
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    await firestore.collection('users').doc('me').set({
      'interests': ['music'],
    });
  });

  test('hydrates from the signed-in user document', () async {
    final container = makeContainer();
    expect(await container.read(myInterestsProvider.future), [Interest.music]);
  });

  test('is empty with no signed-in user and reads nothing', () async {
    final container = makeContainer(signedIn: false);
    expect(await container.read(myInterestsProvider.future), isEmpty);
  });

  test('a failed read is no interests, not an error state', () async {
    final container = makeContainer();
    await firestore.collection('users').doc('me').delete();
    expect(await container.read(myInterestsProvider.future), isEmpty);
    expect(container.read(myInterestsProvider).hasError, isFalse);
  });

  group('save', () {
    test('writes the selection and publishes it', () async {
      final container = makeContainer();
      await container.read(myInterestsProvider.future);
      final saved = await container
          .read(myInterestsProvider.notifier)
          .save([Interest.ai, Interest.books]);
      expect(saved, isTrue);
      expect(
        (await firestore.collection('users').doc('me').get())
            .data()?['interests'],
        ['ai', 'books'],
      );
      expect(container.read(myInterestsProvider).value, [
        Interest.ai,
        Interest.books,
      ]);
    });

    test('caps the write at the selectable maximum', () async {
      final container = makeContainer();
      await container.read(myInterestsProvider.future);
      await container
          .read(myInterestsProvider.notifier)
          .save(Interest.values.toList());
      final stored = (await firestore.collection('users').doc('me').get())
          .data()?['interests'] as List;
      expect(stored, hasLength(Interest.maxSelectable));
    });

    test('does nothing without a signed-in user', () async {
      final container = makeContainer(signedIn: false);
      await container.read(myInterestsProvider.future);
      expect(
        await container.read(myInterestsProvider.notifier).save([Interest.ai]),
        isFalse,
      );
      expect(await firestore.collection('users').doc('me').get().then((d) => d.data()?['interests']), ['music']);
    });
  });
}
