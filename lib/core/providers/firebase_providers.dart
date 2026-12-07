import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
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
  (ref) => FirebaseStorage.instanceFor(
    app: Firebase.app(),
    bucket: 'gs://alpha-86532.firebasestorage.app',
  ),
);

final firebaseFunctionsProvider = Provider<FirebaseFunctions>(
  (ref) => FirebaseFunctions.instance,
);

final firebaseProfileRepositoryProvider = Provider<FirebaseProfileRepository>(
  (ref) => FirebaseProfileRepository(
    ref.watch(firestoreProvider),
  ),
);

class FirebaseProfileRepository {
  FirebaseProfileRepository(
    this._firestore, {
    FirebaseStorage? storage,
    FirebaseAuth? auth,
  }) : _storageOverride = storage,
       _authOverride = auth;

  final FirebaseFirestore _firestore;
  final FirebaseStorage? _storageOverride;
  final FirebaseAuth? _authOverride;

  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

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
      'email',
      'pendingEmail',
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
    if (!snapshot.exists) return true;
    // A previous interrupted onboarding attempt may already have reserved
    // this exact username for the signed-in account. Allow that account to retry.
    return snapshot.data()?['uid'] == currentUid;
  }

  Future<void> createUsername({required String username, String? uid, required String email}) async {
    final ownerUid = uid ?? currentUid;
    if (ownerUid == null) throw StateError('Firebase oturumu bulunamadı.');
    final reference = _firestore.collection('usernames').doc(username.trim().toLowerCase());
    await _firestore.runTransaction((transaction) async {
      final existing = await transaction.get(reference);
      if (existing.exists && existing.data()?['uid'] != ownerUid) {
        throw StateError('Bu kullanıcı adı zaten kullanılıyor.');
      }
      transaction.set(reference, {'uid': ownerUid, 'createdAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    });
  }

  Future<({String url, String id})> uploadProfileImage({required String uid, required String imagePath}) async {
    final file = File(imagePath);
    if (!await file.exists()) throw StateError('Seçilen profil fotoğrafı bulunamadı.');
    final reference = _storage.ref().child('users/$uid/profile_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await reference.putFile(file, storage.SettableMetadata(contentType: 'image/jpeg'));
    return (url: await reference.getDownloadURL(), id: reference.fullPath);
  }

  Future<void> updateAccountName(String name) async {
    await _auth.currentUser?.updateDisplayName(name);
  }

  /// Atomically claims the username and completes the profile. This prevents
  /// a failed profile write from leaving an orphaned username reservation.
  Future<void> createUserProfile({
    required String uid,
    required String name,
    required String username,
    required String profileImageUrl,
    required String dob,
    required String email,
    String? profileImageID,
    List<String> interests = const [],
  }) async {
    final signedInUid = currentUid;
    if (signedInUid == null || signedInUid != uid) {
      throw StateError('Profil oturumu ile kullanıcı kimliği eşleşmiyor.');
    }
    final normalizedUsername = username.trim().toLowerCase();
    if (normalizedUsername.isEmpty) {
      throw ArgumentError('Kullanıcı adı boş olamaz.');
    }

    final userRef = _users.doc(uid);
    final usernameRef = _firestore
        .collection('usernames')
        .doc(normalizedUsername);

    await _firestore.runTransaction((transaction) async {
      final usernameSnapshot = await transaction.get(usernameRef);
      final userSnapshot = await transaction.get(userRef);

      if (usernameSnapshot.exists &&
          usernameSnapshot.data()?['uid'] != uid) {
        throw StateError('Bu kullanıcı adı zaten kullanılıyor.');
      }
      if (!userSnapshot.exists) {
        throw StateError(
          'Kullanıcı profili bulunamadı. Oturumu yenileyip tekrar dene.',
        );
      }

      final now = FieldValue.serverTimestamp();
      transaction.set(usernameRef, {
        'uid': uid,
        'createdAt': now,
      }, SetOptions(merge: true));
      transaction.set(userRef, {
        'uid': uid,
        'email': email,
        'displayName': name,
        'username': normalizedUsername,
        'photoUrl': profileImageUrl,
        'profileImageUrl': profileImageUrl,
        'profileImageID': profileImageID,
        'dob': dob,
        'interests': interests,
        'isProfileComplete': true,
        'updatedAt': now,
      }, SetOptions(merge: true));
    });
  }

  Future<void> markProfileComplete(String uid) async {
    await updateProfile(uid, {'isProfileComplete': true});
  }

  String newFollowerDocumentId() =>
      _firestore.collection('followers').doc().id;

  Stream<void> followersChanged(String uid) => _firestore
      .collection('followers')
      .where('followingUserId', isEqualTo: uid)
      .snapshots()
      .map<void>((_) {});

  Future<List<Map<String, dynamic>>> fetchFollowers(String uid) async {
    final result = await _firestore
        .collection('followers')
        .where('followingUserId', isEqualTo: uid)
        .get();
    return [
      for (final doc in result.docs) {'\$id': doc.id, ...doc.data()},
    ];
  }

  Future<int> followerCount(String uid) async {
    final result = await _firestore
        .collection('followers')
        .where('followingUserId', isEqualTo: uid)
        .get();
    return result.docs.length;
  }

  Future<void> followUser({
    required String documentId,
    required Map<String, dynamic> data,
  }) async {
    await _firestore.collection('followers').doc(documentId).set({
      ...data,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unfollowUser(String documentId) =>
      _firestore.collection('followers').doc(documentId).delete();

  Future<void> changeUsername({
    required String uid,
    required String email,
    required String oldUsername,
    required String newUsername,
  }) async {
    final normalizedOld = oldUsername.trim().toLowerCase();
    final normalizedNew = newUsername.trim().toLowerCase();
    if (normalizedNew.isEmpty) throw ArgumentError('Kullanıcı adı boş olamaz.');
    final newRef = _firestore.collection('usernames').doc(normalizedNew);
    final oldRef = _firestore.collection('usernames').doc(normalizedOld);
    final userRef = _users.doc(uid);
    await _firestore.runTransaction((transaction) async {
      final newName = await transaction.get(newRef);
      final oldName = await transaction.get(oldRef);
      if (newName.exists && newName.data()?['uid'] != uid) {
        throw StateError('Bu kullanıcı adı zaten kullanılıyor.');
      }
      transaction.set(newRef, {
        'uid': uid,
        'createdAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (normalizedOld != normalizedNew &&
          oldName.exists &&
          oldName.data()?['uid'] == uid) {
        transaction.delete(oldRef);
      }
      transaction.update(userRef, {
        'username': normalizedNew,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> updateUsernameEmail(String username, String email) async {
    // Email addresses belong only in the private user profile, never in the
    // publicly readable username availability index.
    final uid = currentUid;
    if (uid == null) throw StateError('Firebase oturumu bulunamadı.');
    await updateProfile(uid, {'email': email});
  }

  Future<void> deleteUsername(String username) async {
    final uid = currentUid;
    if (uid == null) throw StateError('Firebase oturumu bulunamadı.');
    final reference = _firestore.collection('usernames').doc(username.toLowerCase());
    final snapshot = await reference.get();
    if (snapshot.data()?['uid'] == uid) await reference.delete();
  }

  Future<void> deleteProfileImage(String fileId) async {
    if (fileId.isEmpty) return;
    await _storage.ref().child(fileId).delete();
  }

  Future<void> updateProfileImageRow({
    required String uid,
    required String url,
    required String id,
  }) => updateProfile(uid, {
    'photoUrl': url,
    'profileImageUrl': url,
    'profileImageID': id,
  });

  Future<void> clearProfileImageRow(String uid) => updateProfile(uid, {
    'photoUrl': '',
    'profileImageUrl': '',
    'profileImageID': null,
  });

  Future<bool> isEmailAvailable(String email) async {
    final result = await _users.where('email', isEqualTo: email).limit(1).get();
    return result.docs.isEmpty;
  }

  Future<void> updateUserEmail(String uid, String email) =>
      updateProfile(uid, {'email': email});

  Future<void> markPendingEmail(String uid, String email) =>
      updateProfile(uid, {'pendingEmail': email});

  Future<void> syncVerifiedEmail(User user) async {
    if (!user.emailVerified || user.email == null) return;
    final userRef = _users.doc(user.uid);
    await _firestore.runTransaction((transaction) async {
      final profile = await transaction.get(userRef);
      final data = profile.data();
      if (data == null || data['pendingEmail'] != user.email) return;
      final username = data['username'] as String?;
      final usernameRef = username == null || username.isEmpty
          ? null
          : _firestore.collection('usernames').doc(username.toLowerCase());
      final usernameDoc = usernameRef == null
          ? null
          : await transaction.get(usernameRef);
      transaction.update(userRef, {
        'email': user.email,
        'pendingEmail': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (usernameRef != null &&
          usernameDoc?.data()?['uid'] == user.uid) {
        transaction.update(usernameRef, {'email': user.email});
      }
    });
  }

  Future<void> changeEmailInAuth({
    required String email,
    required String password,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw FirebaseAuthException(code: 'user-not-found');
    }
    final credential = EmailAuthProvider.credential(
      email: user.email!,
      password: password,
    );
    await user.reauthenticateWithCredential(credential);
    await user.verifyBeforeUpdateEmail(email);
    await markPendingEmail(user.uid, email);
  }

  Future<void> deleteUserProfile(String uid) => _users.doc(uid).delete();
}
