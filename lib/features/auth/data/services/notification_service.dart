import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService({required void Function(String payload) onTapPayload})
    : _onTapPayload = onTapPayload;

  final void Function(String payload) _onTapPayload;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<User?>? _authSubscription;
  Future<void> _tokenSyncQueue = Future<void>.value();
  String? _activeUid;
  String? _activeTokenId;

  static const _androidChannel = AndroidNotificationDetails(
    'alpha_notifications',
    'ALPHA notifications',
    channelDescription: 'ALPHA social and room notifications',
    importance: Importance.max,
    priority: Priority.high,
  );

  static const _details = NotificationDetails(android: _androidChannel);

  Future<void> initialize() async {
    const androidInit = AndroidInitializationSettings('ic_launcher');
    const darwinInit = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
    );

    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _onTapPayload(payload);
      },
    );

    await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen(
      (_) => unawaited(_queueTokenSync(FirebaseAuth.instance.currentUser)),
    );
    await _authSubscription?.cancel();
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen(
      (user) => unawaited(_queueTokenSync(user)),
    );
    await _queueTokenSync(FirebaseAuth.instance.currentUser);
    await _foregroundSubscription?.cancel();
    _foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      final title = message.notification?.title;
      final body = message.notification?.body;
      if (title == null || body == null) return;
      unawaited(show(
        title: title,
        body: body,
        payload: message.data.isEmpty ? null : jsonEncode(message.data),
      ));
    });
  }

  Future<void> _queueTokenSync(User? user) {
    // Serialize auth changes and token refreshes so an older async operation
    // cannot re-register this device under a user who has already signed out.
    _tokenSyncQueue = _tokenSyncQueue
        .then((_) => _syncPushToken(user))
        .catchError((Object _) {});
    return _tokenSyncQueue;
  }

  Future<void> _syncPushToken(User? user) async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      final tokenId = token == null || token.isEmpty
          ? null
          : base64Url.encode(utf8.encode(token)).replaceAll('=', '');
      final previousUid = _activeUid;
      final previousTokenId = _activeTokenId;

      if (previousUid != null &&
          previousTokenId != null &&
          (user?.uid != previousUid || tokenId != previousTokenId)) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(previousUid)
            .collection('pushTokens')
            .doc(previousTokenId)
            .delete();
      }

      _activeUid = null;
      _activeTokenId = null;
      if (user == null || token == null || token.isEmpty || tokenId == null) {
        return;
      }

      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('pushTokens')
          .doc(tokenId)
          .set({
            'token': token,
            'platform': 'android',
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      _activeUid = user.uid;
      _activeTokenId = tokenId;
    } catch (_) {
      // Push registration is best-effort; notification setup must not crash
      // app startup or surface an unhandled async error.
    }
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _tokenRefreshSubscription?.cancel();
    await _authSubscription?.cancel();
  }

  Future<void> show({
    required String title,
    required String body,
    String? payload,
  }) async {
    await _plugin.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
      title: title,
      body: body,
      notificationDetails: _details,
      payload: payload,
    );
  }
}
