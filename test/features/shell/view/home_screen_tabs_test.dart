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

  testAppWidget('opens on the group room hub by default', (tester) async {
    await pumpHub(tester);
    expect(find.text('Grup Sohbet'), findsOneWidget);
    expect(find.text('ALPHA Odalar'), findsOneWidget);
  });

  testAppWidget('the rooms destination opens the rooms view', (tester) async {
    await pumpHub(tester, initialTab: 1);
    expect(find.text('Odalar'), findsOneWidget);
    expect(find.text('ALPHA Odalar'), findsNothing);
  });
}
