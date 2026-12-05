import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/auth/data/repositories/auth_repository.dart';
import 'package:resonate/features/auth/viewmodel/forgot_password_notifier.dart';

class _FakeAuthRepository extends Fake implements AuthRepository {
  Object? failure;
  int calls = 0;

  @override
  Future<void> sendPasswordRecovery({
    required String email,
    required String redirectUrl,
  }) async {
    calls++;
    if (failure != null) throw failure!;
  }
}

void main() {
  late _FakeAuthRepository repository;

  setUp(() {
    repository = _FakeAuthRepository();
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('ForgotPassword', () {
    test('initial state is AsyncData(false)', () {
      final container = makeContainer();
      final state = container.read(forgotPasswordProvider);
      expect(state, isA<AsyncData<bool>>());
      expect(state.value, false);
    });

    test('Firebase password recovery success updates state', () async {
      final container = makeContainer();
      final ok = await container
          .read(forgotPasswordProvider.notifier)
          .sendRecoveryEmail(
            email: 'x@y.z',
            redirectUrl: 'https://app/reset',
          );

      expect(ok, isTrue);
      expect(container.read(forgotPasswordProvider).value, isTrue);
      expect(repository.calls, 1);
    });

    test('password recovery failure updates state to AsyncError', () async {
      repository.failure = StateError('offline');
      final container = makeContainer();
      final ok = await container
          .read(forgotPasswordProvider.notifier)
          .sendRecoveryEmail(email: 'x@y.z', redirectUrl: 'https://app/reset');

      expect(ok, isFalse);
      expect(container.read(forgotPasswordProvider).hasError, isTrue);
      expect(repository.calls, 1);
    });
  });
}
