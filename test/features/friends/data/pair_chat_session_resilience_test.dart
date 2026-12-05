import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/friends/data/pair_chat_session.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  test('reset returns matchmaking state to its initial value', () async {
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: MockFunctions(),
      firestore: FakeFirebaseFirestore(),
    );
    final notifier = container.read(pairChatProvider.notifier);
    notifier.setAnonymous(false);
    notifier.setLanguage('tr');

    await notifier.reset();

    expect(container.read(pairChatProvider).isAnonymous, true);
    expect(container.read(pairChatProvider).languageIso, isNot('tr'));
    expect(container.read(pairChatProvider).requestDocId, isNull);
  });
}
