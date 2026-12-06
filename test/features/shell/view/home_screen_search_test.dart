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
  Future<void> pumpHome(WidgetTester tester) async {
    await pumpTestApp(
      tester,
      const HomeScreen(),
      overrides: [
        requireUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
        currentUserProvider.overrideWithValue(fakeAuthUser(uid: 'me')),
        firestoreProvider.overrideWithValue(FakeFirebaseFirestore()),
        firebaseFunctionsProvider.overrideWithValue(_NoopFirebaseFunctions()),
      ],
    );
    await tester.pumpAndSettle();
  }

  testAppWidget('Live is the ALPHA rooms page with the two mini games', (tester) async {
    await pumpHome(tester);

    expect(find.text('ALPHA Odalar'), findsOneWidget);
    expect(find.text('ALPHA Odalar'), findsOneWidget);
    expect(find.text('Özel Odalar'), findsOneWidget);
    expect(find.text('Şans Çarkı'), findsOneWidget);
    expect(find.text('Mayın Tarlası'), findsOneWidget);
  });

  testAppWidget('Upcoming opens the private room section', (tester) async {
    await pumpHome(tester);

    await tester.tap(find.text('Özel Odalar'));
    await tester.pumpAndSettle();

    expect(find.text('Özel Odalar'), findsOneWidget);
    expect(find.text('Özel Oda Oluştur'), findsOneWidget);
  });
}
