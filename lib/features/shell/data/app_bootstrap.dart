import 'dart:async';
import 'dart:developer' as developer;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:resonate/utils/dev_log.dart';
import 'package:resonate/core/providers/push_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/auth/model/auth_user.dart';
import 'package:resonate/features/auth/data/services/notification_service.dart';
import 'package:resonate/features/friends/data/friend_call_coordinator.dart';
import 'package:resonate/features/friends/data/services/callkit_service.dart';
import 'package:resonate/features/shell/data/repositories/push_target_repository.dart';
import 'package:resonate/features/shell/viewmodel/tabview_notifier.dart';
import 'package:resonate/routes/app_router.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/app_bootstrap.g.dart';

bool isTestMode = false;

// Boots app-wide Firebase Messaging and call services after auth state.
@Riverpod(keepAlive: true)
class AppBootstrap extends _$AppBootstrap {
  @override
  Future<void> build() async {
    final messaging = FirebaseMessaging.instance;
    final notifications = NotificationService(onTapPayload: _openUpcomingRoom);
    await notifications.initialize();

    StreamSubscription<RemoteMessage>? foregroundSubscription;
    StreamSubscription<RemoteMessage>? openedSubscription;
    String? subscribedUid;

    Future<void> handleRemoteOpen(RemoteMessage message) async {
      final data = message.data;
      if (data['type'] == 'incoming_call') {
        if (!isTestMode) {
          await ref.read(callKitServiceProvider).showIncomingCall(data);
        }
        return;
      }
      final roomId = data['roomId'] ?? data['roomName'];
      if (roomId is String && roomId.isNotEmpty) {
        _openUpcomingRoom(roomId);
      }
    }

    // The local notification service renders foreground FCM notifications.
    // This listener handles call invitations, which need the native call UI.
    foregroundSubscription = FirebaseMessaging.onMessage.listen((message) {
      if (message.data['type'] == 'incoming_call' && !isTestMode) {
        unawaited(ref.read(callKitServiceProvider).showIncomingCall(message.data));
      }
    });
    openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => unawaited(handleRemoteOpen(message)),
    );

    Future<void> syncPush(String? uid) async {
      if (uid == subscribedUid) return;
      subscribedUid = uid;
      final targets = ref.read(pushTargetRepositoryProvider);
      if (uid == null) {
        log('[push] no signed-in user; unregistering Firebase token');
        if (!isTestMode) unawaited(targets.unregister());
        return;
      }
      if (!isTestMode) unawaited(targets.register());
      log('[push] Firebase Messaging enabled for $uid');
    }

    ref.listen<AuthUser?>(
      currentUserProvider,
      (_, next) => unawaited(syncPush(next?.uid)),
      fireImmediately: true,
    );

    if (!isTestMode) {
      final callKit = ref.read(callKitServiceProvider)
        ..start(
          onAccept: (extra) => ref
              .read(friendCallCoordinatorProvider.notifier)
              .onAnswerCall(extra),
          onDecline: (extra) => ref
              .read(friendCallCoordinatorProvider.notifier)
              .onDeclinedCall(extra),
        );
      ref.onDispose(callKit.stop);

      final launchMessage = await messaging.getInitialMessage();
      if (launchMessage != null) await handleRemoteOpen(launchMessage);
    }

    ref.onDispose(() {
      foregroundSubscription?.cancel();
      openedSubscription?.cancel();
      notifications.dispose();
    });
  }

  void _openUpcomingRoom(String roomName) {
    ref.read(tabViewProvider.notifier).setIndex(1);
    ref.read(routerProvider).go(RoutePaths.tabview);
  }
}
