import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/model/auth_failure.dart';

void main() {
  group('Firebase authentication failures', () {
    test('typed failures remain distinct', () {
      expect(const AuthFailure.invalidCredentials(), isA<AuthFailure>());
      expect(const AuthFailure.userAlreadyExists(), isA<AuthFailure>());
      expect(const AuthFailure.passwordTooShort(), isA<AuthFailure>());
      expect(const AuthFailure.network(), isA<AuthFailure>());
    });

    test('unknown failures retain their message', () {
      const failure = AuthFailure.unknown('Firebase sign-in failed');
      expect(failure, isA<AuthFailureUnknown>());
      expect((failure as AuthFailureUnknown).message, 'Firebase sign-in failed');
    });
  });
}
