import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/auth/model/auth_user.dart';

void main() {
  group('AuthState', () {
    final user = AuthUser(
      uid: 'u1',
      email: 'alpha@example.com',
      displayName: 'ALPHA User',
      isEmailVerified: true,
      isProfileComplete: true,
    );

    test('unauthenticated state has no session user', () {
      const state = AuthState.unauthenticated();
      expect(state.hasSession, isFalse);
      expect(state.userOrNull, isNull);
    });

    test('onboarding state exposes the signed-in user', () {
      final state = AuthState.needsOnboarding(user);
      expect(state.hasSession, isTrue);
      expect(state.userOrNull?.uid, 'u1');
    });

    test('authenticated state exposes the signed-in user', () {
      final state = AuthState.authenticated(user);
      expect(state.hasSession, isTrue);
      expect(state.userOrNull, user);
    });

    test('blocked state preserves the user for the blocked screen', () {
      final state = AuthState.blocked(user);
      expect(state.hasSession, isTrue);
      expect(state.userOrNull?.uid, 'u1');
    });
  });
}
