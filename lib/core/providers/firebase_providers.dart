import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Firebase SDK entry points. Keep these injectable so repositories and tests
/// can replace the Firebase instances without depending on global singletons.
final firebaseAuthProvider = Provider<FirebaseAuth>(
  (ref) => FirebaseAuth.instance,
);

final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

final firebaseStorageProvider = Provider<FirebaseStorage>(
  (ref) => FirebaseStorage.instance,
);

final firebaseProfileRepositoryProvider = Provider<FirebaseProfileRepository>(
  (ref) => FirebaseProfileRepository(ref.watch(firestoreProvider)),
);

class FirebaseProfileRepository {
  FirebaseProfileRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Stream<Map<String, dynamic>?> watchProfile(String uid) {
    return _users.doc(uid).snapshots().map((snapshot) => snapshot.data());
  }

  Future<Map<String, dynamic>?> getProfile(String uid) async {
    final snapshot = await _users.doc(uid).get();
    return snapshot.data();
  }

  /// Creates the initial profile once. Existing profile fields are preserved.
  Future<void> createProfileIfMissing({
    required User user,
    String? username,
  }) async {
    final reference = _users.doc(user.uid);
    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(reference);
      if (snapshot.exists) return;

      final now = FieldValue.serverTimestamp();
      transaction.set(reference, {
        'uid': user.uid,
        'email': user.email ?? '',
        'displayName': user.displayName ?? '',
        'username': username ?? '',
        'photoUrl': user.photoURL,
        'isProfileComplete': false,
        'createdAt': now,
        'updatedAt': now,
      });
    });
  }

  Future<void> updateProfile(
    String uid,
    Map<String, dynamic> changes,
  ) async {
    const editableFields = {
      'displayName',
      'username',
      'photoUrl',
      'bio',
      'isProfileComplete',
    };
    if (changes.isEmpty || !changes.keys.every(editableFields.contains)) {
      throw ArgumentError('Profile update contains unsupported fields.');
    }

    await _users.doc(uid).set({
      ...changes,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
