import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:resonate/features/auth/data/repositories/auth_repository.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/auth/model/auth_user.dart';

class _FakeAuthRepository extends Fake implements AuthRepository {
  final StreamController<AsyncValue<AuthState>> controller =
      StreamController<AsyncValue<AuthState>>.broadcast(sync: true);

  AuthState initialState = const AuthState.unauthenticated();

  @override
  Stream<AsyncValue<AuthState>> get sessionStateChanges => controller.stream;

  @override
  Future<AuthState> ensureSessionLoaded() async => initialState;

  @override
  void dispose() {
    controller.close();
  }
}

void main() {
  late _FakeAuthRepository repository;

  setUp(() {
    repository = _FakeAuthRepository();
  });

  tearDown(() => repository.dispose());

  test('auth session loads its initial state from the repository', () async {
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    final state = await container.read(authSessionProvider.future);

    expect(state, isA<AuthStateUnauthenticated>());
  });

  test('auth session follows repository session changes', () async {
    final container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    await container.read(authSessionProvider.future);
    final user = AuthUser(
      uid: 'u1',
      email: 'u1@example.com',
      displayName: 'Test User',
      userName: 'testuser',
      profileImageUrl: null,
      profileImageID: null,
      isProfileComplete: true,
      isEmailVerified: true,
      ratingTotal: 0,
      ratingCount: 0,
    );

    repository.controller.add(AsyncData(AuthState.authenticated(user)));

    expect(
      container.read(authSessionProvider).requireValue,
      isA<AuthStateAuthenticated>(),
    );
  });
}
