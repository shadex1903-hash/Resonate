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
    await _saveCurrentPushToken();
    await _tokenRefreshSubscription?.cancel();
    _tokenRefreshSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((_) => unawaited(_saveCurrentPushToken()));
    await _authSubscription?.cancel();
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((_) => unawaited(_saveCurrentPushToken()));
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

  Future<void> _saveCurrentPushToken() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null || token.isEmpty) return;
    final tokenId = base64Url.encode(utf8.encode(token)).replaceAll('=', '');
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
