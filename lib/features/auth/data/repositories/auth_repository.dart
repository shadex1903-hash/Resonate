import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:firebase_core/firebase_core.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/model/auth_failure.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/auth/model/auth_user.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/auth_repository.g.dart';

@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) {
  final repo = AuthRepository(
    auth: ref.watch(firebaseAuthProvider),
    profiles: ref.watch(firebaseProfileRepositoryProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
}

@Riverpod(keepAlive: true)
class AuthSession extends _$AuthSession {
  @override
  Future<AuthState> build() {
    final repo = ref.watch(authRepositoryProvider);
    final sub = repo.sessionStateChanges.listen((next) => state = next);
    ref.onDispose(sub.cancel);
    return repo.ensureSessionLoaded();
  }
}

class AuthRepository {
  AuthRepository({
    required firebase.FirebaseAuth auth,
    required FirebaseProfileRepository profiles,
  }) : _auth = auth,
       _profiles = profiles {
    _authSubscription = _auth.authStateChanges().listen((_) {
      unawaited(refresh());
    });
  }

  final firebase.FirebaseAuth _auth;
  final FirebaseProfileRepository _profiles;
  late final StreamSubscription<firebase.User?> _authSubscription;

  final StreamController<AsyncValue<AuthState>> _sessionStateController =
      StreamController<AsyncValue<AuthState>>.broadcast(sync: true);
  AsyncValue<AuthState> _sessionState = const AsyncValue.loading();
  Future<AuthState>? _initialLoad;

  AsyncValue<AuthState> get sessionState => _sessionState;
  Stream<AsyncValue<AuthState>> get sessionStateChanges =>
      _sessionStateController.stream;

  void _setSessionState(AsyncValue<AuthState> next) {
    _sessionState = next;
    if (!_sessionStateController.isClosed) _sessionStateController.add(next);
  }

  Future<AuthState> ensureSessionLoaded() {
    if (_sessionState case AsyncData(:final value)) {
      return Future.value(value);
    }
    return _initialLoad ??= () async {
      final next = await loadCurrentUser();
      _setSessionState(AsyncData(next));
      return next;
    }();
  }

  Future<void> refresh() async {
    _setSessionState(const AsyncValue.loading());
    _setSessionState(await AsyncValue.guard(loadCurrentUser));
  }

  void dispose() {
    unawaited(_authSubscription.cancel());
    unawaited(_sessionStateController.close());
  }

  Future<AuthState> loadCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return const AuthState.unauthenticated();

    await _profiles.createProfileIfMissing(user: user);
    await _profiles.syncVerifiedEmail(user);
    final profile = await _profiles.getProfile(user.uid) ?? const {};
    final isComplete = profile['isProfileComplete'] == true;
    final authUser = AuthUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: (profile['displayName'] as String?) ??
          user.displayName ??
          '',
      isEmailVerified: user.emailVerified,
      isProfileComplete: isComplete,
      userName: profile['username'] as String?,
      profileImageUrl: profile['photoUrl'] as String? ?? user.photoURL,
      ratingTotal: (profile['ratingTotal'] as num?)?.toDouble() ?? 5.0,
      ratingCount: (profile['ratingCount'] as num?)?.toInt() ?? 1,
      reportsCount: (profile['reportsCount'] as num?)?.toInt() ?? 0,
    );

    if ((profile['isBlocked'] == true) || authUser.reportsCount > 5) {
      return AuthState.blocked(authUser);
    }
    if (!isComplete) return AuthState.needsOnboarding(authUser);
    return AuthState.authenticated(authUser);
  }

  Future<void> loginWithEmail({
    required String email,
    required String password,
  }) => _mutateSession(() async {
    try {
      await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  });

  Future<void> signupWithEmail({
    required String email,
    required String password,
  }) => _mutateSession(() async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure.unknown('Firebase kullanıcı kaydı oluşturulamadı.');
      }
      await _profiles.createProfileIfMissing(user: user);
      await user.sendEmailVerification();
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    } on FirebaseException catch (e) {
      // Authentication may already have created the account before the
      // Firestore profile transaction fails. Keep the account recoverable:
      // the next sign-in runs createProfileIfMissing again.
      throw AuthFailure.unknown(
        'Hesap oluşturuldu ancak kullanıcı profili kaydedilemedi '
        '(Firestore: ${e.code}). İnternet bağlantısını ve Firestore '
        'kurallarını kontrol edip aynı hesapla tekrar giriş yap.',
      );
    }
  });

  Future<void> loginWithGoogle() => _mutateSession(() async {
    try {
      await _auth.signInWithProvider(firebase.GoogleAuthProvider());
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  });

  Future<void> loginWithApple() => _mutateSession(() async {
    try {
      await _auth.signInWithProvider(firebase.AppleAuthProvider());
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  });

  Future<void> logout() async {
    _setSessionState(const AsyncValue.loading());
    _setSessionState(await AsyncValue.guard(() async {
      await _auth.signOut();
      return const AuthState.unauthenticated();
    }));
  }

  Future<void> _mutateSession(Future<void> Function() mutate) async {
    _setSessionState(const AsyncValue.loading());
    _setSessionState(await AsyncValue.guard(() async {
      await mutate();
      return loadCurrentUser();
    }));
  }

  Future<void> sendPasswordRecovery({
    required String email,
    required String redirectUrl,
  }) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  }

  Future<void> completePasswordRecovery({
    required String userId,
    required String secret,
    required String newPassword,
  }) async {
    try {
      await _auth.confirmPasswordReset(
        code: secret,
        newPassword: newPassword,
      );
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  }

  Future<({String otpId, String responseBody})> sendEmailOTP({
    required String email,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthFailure.unknown('E-posta doğrulaması için oturum açılmalı.');
    }
    try {
      await user.sendEmailVerification();
      return (
        otpId: 'firebase-email-verification',
        responseBody: jsonEncode({'message': 'mail sent'}),
      );
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  }

  Future<({String verificationId})> verifyOtp({
    required String email,
    required String userOtp,
  }) async {
    // Firebase verifies email through the secure link it sends. The legacy
    // six-digit screen now checks the signed-in account's verification state.
    await _auth.currentUser?.reload();
    return (verificationId: 'firebase-email-verification');
  }

  Future<String?> checkVerificationStatus({
    required String verificationId,
  }) async {
    await _auth.currentUser?.reload();
    final user = _auth.currentUser;
    if (user?.emailVerified == true) {
      await _profiles.syncVerifiedEmail(user!);
      await refresh();
    }
    return user?.emailVerified == true ? 'true' : 'false';
  }

  Future<void> markUserVerified({required String uid}) async {
    await _auth.currentUser?.reload();
    final user = _auth.currentUser;
    if (user?.emailVerified == true) {
      await _profiles.syncVerifiedEmail(user!);
    }
    await refresh();
  }

  Future<String> updateEmail({
    required String uid,
    required String newEmail,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != uid) {
      throw const AuthFailure.unknown('Oturum kullanıcısı bulunamadı.');
    }
    try {
      await user.verifyBeforeUpdateEmail(newEmail.trim());
      await _profiles.markPendingEmail(uid, newEmail.trim());
      return 'pending_verification';
    } on firebase.FirebaseAuthException catch (e) {
      throw _mapException(e);
    }
  }

  AuthFailure _mapException(firebase.FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-email':
        return const AuthFailure.invalidCredentials();
      case 'email-already-in-use':
        return const AuthFailure.userAlreadyExists();
      case 'weak-password':
        return const AuthFailure.passwordTooShort();
      case 'network-request-failed':
        return const AuthFailure.network();
      case 'operation-not-allowed':
        return const AuthFailure.unknown('Bu giriş yöntemi Firebase Console > Authentication > Sign-in method bölümünde etkinleştirilmemiş.');
      case 'too-many-requests':
        return const AuthFailure.unknown('Çok fazla deneme yapıldı. Bir süre bekleyip tekrar dene.');
      case 'app-not-authorized':
        return const AuthFailure.unknown('Android uygulama imza SHA-1/SHA-256 değerleri Firebase projesinde kayıtlı değil.');
      default:
        return AuthFailure.unknown('${e.code}: ${e.message ?? 'Firebase Authentication hatası'}');
    }
  }
}
