import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_storage/firebase_storage.dart' as storage;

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
  (ref) => FirebaseProfileRepository(
    ref.watch(firestoreProvider),
    ref.watch(firebaseStorageProvider),
    ref.watch(firebaseAuthProvider),
  ),
);

class FirebaseProfileRepository {
  FirebaseProfileRepository(this._firestore, this._storage, this._auth);

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;
  final FirebaseAuth _auth;

  String? get currentUid => _auth.currentUser?.uid;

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
      'dob',
      'interests',
      'profileImageID',
      'profileImageUrl',
    };
    if (changes.isEmpty || !changes.keys.every(editableFields.contains)) {
      throw ArgumentError('Profile update contains unsupported fields.');
    }

    await _users.doc(uid).set({
      ...changes,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
  Future<bool> isUsernameAvailable(String username, {String? currentUsername}) async {
    final normalized = username.trim().toLowerCase();
    if (currentUsername != null && normalized == currentUsername.trim().toLowerCase()) return true;
    final snapshot = await _firestore.collection('usernames').doc(normalized).get();
    return !snapshot.exists;
  }

  Future<void> createUsername({required String username, String? uid, required String email}) async {
    final ownerUid = uid ?? currentUid;
    if (ownerUid == null) throw StateError('Firebase oturumu bulunamadı.');
    final reference = _firestore.collection('usernames').doc(username.trim().toLowerCase());
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      if (existing.exists) throw StateError('Bu kullanıcı adı zaten kullanılıyor.');
      transaction.set(reference, {'uid': ownerUid, 'email': email, 'createdAt': FieldValue.serverTimestamp()});
    });
  }

  Future<({String url, String id})> uploadProfileImage({required String uid, required String imagePath}) async {
    final file = File(imagePath);
    if (!await file.exists()) throw StateError('Seçilen profil fotoğrafı bulunamadı.');
    final reference = _storage.ref().child('users/$uid/profile_' + DateTime.now().millisecondsSinceEpoch.toString() + '.jpg');
    await reference.putFile(file, storage.SettableMetadata(contentType: 'image/jpeg'));
    return (url: await reference.getDownloadURL(), id: reference.fullPath);
  }

  Future<void> updateAccountName(String name) async {
    await _auth.currentUser?.updateDisplayName(name);
  }

  Future<void> createUserProfile({required String uid, required String name, required String username, required String profileImageUrl, required String dob, required String email, String? profileImageID, List<String> interests = const []}) async {
    await updateProfile(uid, {
      'displayName': name, 'username': username.toLowerCase(),
      'photoUrl': profileImageUrl, 'profileImageUrl': profileImageUrl,
      'profileImageID': profileImageID, 'dob': dob, 'interests': interests,
      'isProfileComplete': true,
    });
  }

  Future<void> markProfileComplete(String uid) async {
    await updateProfile(uid, {'isProfileComplete': true});
  }
}
