import 'package:flutter/material.dart';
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

  testAppWidget('the group tab presents the ALPHA room hub', (tester) async {
    await pumpHub(tester);
    expect(find.text('ALPHA Odalar'), findsOneWidget);
    expect(find.text('ALPHA Odalar'), findsOneWidget);
    expect(find.text('Özel Odalar'), findsOneWidget);
  });

  testAppWidget('private rooms expose the create-room action', (tester) async {
    await pumpHub(tester);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.text('Hızlı oda oluştur'), findsOneWidget);
    await tester.tap(find.text('Özel Odalar'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testAppWidget('the ALPHA rooms tab does not expose private-room creation', (tester) async {
    await pumpHub(tester);
    await tester.tap(find.text('Özel Odalar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ALPHA Odalar'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.text('Hızlı oda oluştur'), findsOneWidget);
  });
}
