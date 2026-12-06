import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/shell/view/pages/home_screen.dart';

import '../../rooms/rooms_test_helpers.dart';

class _NoopFirebaseFunctions extends Fake implements FirebaseFunctions {}

void main() {
  Future<void> pumpRooms(WidgetTester tester) async {
    await pumpTestApp(
      tester,
      const HomeScreen(initialTab: 1),
      overrides: [
        requireUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
        currentUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
        firestoreProvider.overrideWithValue(FakeFirebaseFirestore()),
        firebaseFunctionsProvider.overrideWithValue(_NoopFirebaseFunctions()),
      ],
    );
    await tester.pumpAndSettle();
  }

  testAppWidget('the Rooms tab offers one-tap quick room creation', (tester) async {
    await pumpRooms(tester);

    expect(find.text('Odalar'), findsOneWidget);
    expect(find.text('Hızlı Oda Kur'), findsOneWidget);
  });
}
