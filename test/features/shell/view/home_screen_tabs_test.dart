import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';

import '../../rooms/rooms_test_helpers.dart';

void main() {
  Future<void> pumpHub(WidgetTester tester, {int initialTab = 0}) async {
    await pumpTestApp(
      tester,
      HomeScreen(initialTab: initialTab),
      overrides: [
        requireUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
        currentUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
      ],
    );
    await tester.pumpAndSettle();
  }

  testAppWidget('opens on the ALPHA room hub by default', (tester) async {
    await pumpHub(tester);
    expect(find.text('ALPHA Odalar'), findsOneWidget);
  });

  testAppWidget('the private rooms destination opens the private room list', (tester) async {
    await pumpHub(tester, initialTab: 1);
    expect(find.text('Henüz aktif oda yok.'), findsOneWidget);
  });
}
