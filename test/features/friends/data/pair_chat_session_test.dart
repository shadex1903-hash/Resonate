import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/friends/data/pair_chat_session.dart';

import '../../../helpers/test_root_container.dart';
import '../../../helpers/test_root_container.mocks.dart';

void main() {
  test('PairChat stores language and anonymous mode as local state', () async {
    final container = await installTestRootContainer(
      authState: AuthState.authenticated(fakeAuthUser(uid: 'me')),
      functions: MockFunctions(),
      firestore: FakeFirebaseFirestore(),
    );

    final notifier = container.read(pairChatProvider.notifier);
    notifier.setAnonymous(false);
    notifier.setLanguage('tr');

    expect(container.read(pairChatProvider).isAnonymous, false);
    expect(container.read(pairChatProvider).languageIso, 'tr');
  });
}
