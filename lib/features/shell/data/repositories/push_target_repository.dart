import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/utils/dev_log.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/push_target_repository.g.dart';

@Riverpod(keepAlive: true)
PushTargetRepository pushTargetRepository(Ref ref) => PushTargetRepository(
  auth: ref.watch(firebaseAuthProvider),
  firestore: ref.watch(firestoreProvider),
  messaging: FirebaseMessaging.instance,
);

/// Registers Android/iOS FCM tokens in the signed-in user's Firestore profile.
/// FCM provides the APNs bridge on Apple devices, so a separate Appwrite APNs
/// target is no longer needed.
class PushTargetRepository {
  PushTargetRepository({
    required FirebaseAuth auth,
    required FirebaseFirestore firestore,
    required FirebaseMessaging messaging,
  }) : _auth = auth,
       _firestore = firestore,
       _messaging = messaging;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FirebaseMessaging _messaging;

  String? _registeredUid;

  Future<void> register() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await _messaging.requestPermission(alert: true, badge: true, sound: true);
      final token = await _messaging.getToken();
      if (token == null || token.isEmpty) return;
      await _saveToken(user.uid, token);
      _registeredUid = user.uid;
    } catch (error) {
      log('[push] Firebase token registration failed: $error');
    }
  }

  Future<void> _saveToken(String uid, String token) async {
    final tokenId = base64Url.encode(utf8.encode(token)).replaceAll('=', '');
    final reference = _firestore
        .collection('users')
        .doc(uid)
        .collection('pushTokens')
        .doc(tokenId);
    final existing = await reference.get();
    await reference.set({
      'token': token,
      'platform': defaultTargetPlatform.name,
      'updatedAt': FieldValue.serverTimestamp(),
      if (!existing.exists) 'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Removes only this account's registration. The device token remains valid
  /// and can be registered for the next account that signs in.
  Future<void> unregister() async {
    final uid = _registeredUid ?? _auth.currentUser?.uid;
    if (uid == null) return;
    try {
      final token = await _messaging.getToken();
      if (token == null || token.isEmpty) return;
      final tokenId = base64Url.encode(utf8.encode(token)).replaceAll('=', '');
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('pushTokens')
          .doc(tokenId)
          .delete();
      _registeredUid = null;
    } catch (error) {
      log('[push] Firebase token unregister failed: $error');
    }
  }
}
