import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focused_menu/focused_menu.dart';
import 'package:focused_menu/modals.dart';
import 'package:resonate/features/profile/view/widgets/user_profile_card.dart';
import 'package:resonate/features/rooms/model/appwrite_room.dart';
import 'package:resonate/features/rooms/model/participant.dart' as room_model;
import 'package:resonate/features/rooms/data/room_session.dart';
import 'package:resonate/features/live_audio/data/services/livekit_controller.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/features/rooms/data/services/room_gift_sound_service.dart';
import 'package:resonate/shared/widgets/session_participant_card.dart';
import 'package:resonate/shared/widgets/livekit_video_renderer.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/utils/ui_sizes.dart';
import 'package:resonate/features/rooms/model/user_report_model.dart';
import 'package:resonate/features/rooms/view/widgets/report_widget.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';

class _FocusedMenuItemData {
  _FocusedMenuItemData(this.text, this.action);
  final String text;
  final VoidCallback action;
}

Stream<DocumentSnapshot<Map<String, dynamic>>>? _participantDocumentStream(String roomId, String uid) {
  try {
    return FirebaseFirestore.instance.collection('rooms').doc(roomId).collection('participants').doc(uid).snapshots();
  } on FirebaseException {
    return null;
  }
}

Stream<DocumentSnapshot<Map<String, dynamic>>>? _roomControlDocumentStream(String roomId) {
  try {
    return FirebaseFirestore.instance.collection('rooms').doc(roomId).snapshots();
  } on FirebaseException {
    return null;
  }
}

class _GiftSoundEffect extends StatefulWidget {
  const _GiftSoundEffect({
    required this.giftKey,
    required this.giftCreatedAt,
    required this.child,
  });

  final String? giftKey;
  final DateTime? giftCreatedAt;
  final Widget child;

  @override
  State<_GiftSoundEffect> createState() => _GiftSoundEffectState();
}

class _GiftSoundEffectState extends State<_GiftSoundEffect> {
  late final RoomGiftSoundService _sound = RoomGiftSoundService();

  @override
  void didUpdateWidget(covariant _GiftSoundEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.giftKey == null || widget.giftKey == oldWidget.giftKey) return;
    final createdAt = widget.giftCreatedAt;
    if (createdAt == null) return;
    final age = DateTime.now().difference(createdAt);
    if (!age.isNegative && age <= const Duration(seconds: 20)) {
      _sound.playGiftChime();
    }
  }

  @override
  void dispose() {
    _sound.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class ParticipantBlock extends ConsumerWidget {
  const ParticipantBlock({
    super.key,
    required this.room,
    required this.participant,
    this.featured = false,
    this.privateRoomDesign = false,
  });

  final AppwriteRoom room;
  final room_model.Participant participant;

  final bool featured;
  final bool privateRoomDesign;

  String _userRole(BuildContext context) {
    if (participant.isAdmin) return AppLocalizations.of(context)!.admin;
    if (participant.isModerator) return AppLocalizations.of(context)!.moderator;
    if (participant.isSpeaker) return AppLocalizations.of(context)!.speaker;
    return AppLocalizations.of(context)!.listener;
  }

  List<FocusedMenuItem> _makeItems(
    BuildContext context,
    List<_FocusedMenuItemData> items,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    return items
        .map(
          (item) => FocusedMenuItem(
            title: Expanded(
              child: Text(
                item.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: UiSizes.size_14),
              ),
            ),
            trailingIcon: Icon(
              Icons.remove_circle_outline,
              color: colorScheme.error,
              size: UiSizes.size_18,
            ),
            onPressed: item.action,
            backgroundColor: colorScheme.surface,
          ),
        )
        .toList();
  }

  Future<void> _reportAndMaybeKick(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final draft = await showDialog<ReportDraft>(
      context: context,
      builder: (_) => ReportWidget(
        participantName: participant.name,
        participantId: participant.uid,
      ),
    );
    if (draft == null) return;

    final filed = await ref
        .read(roomSessionProvider(room).notifier)
        .reportAndKick(room, participant, report: draft);
    customSnackbar(
      filed ? l10n.success : l10n.error,
      filed ? l10n.reportSubmitted : l10n.reportFailed,
      filed ? LogType.success : LogType.error,
    );
  }

  List<FocusedMenuItem> _menuItems(
    BuildContext context,
    WidgetRef ref,
    room_model.Participant me, {
    required bool canControlRoom,
    required bool cameraAllowed,
    required bool roomCameraEnabled,
  }) {
    if (canControlRoom && !participant.isAdmin &&
        !me.isAdmin && !me.isModerator) {
      final muted = participant.isMicOn;
      return _makeItems(context, [
        _FocusedMenuItemData(
          muted ? 'Mikrofonu kapat' : 'Mikrofonu aç',
          () => _setRoomMute(context, ref, muted),
        ),
      ]);
    }
    if ((!me.isAdmin && !me.isModerator) || participant.isAdmin) return [];
    final notifier = ref.read(roomSessionProvider(room).notifier);

    if (me.isAdmin) {
      if (participant.isModerator) {
        return _makeItems(context, [
          if (roomCameraEnabled)
            _FocusedMenuItemData(
              cameraAllowed ? 'Kamera iznini kaldır' : 'Kamera izni ver',
              () => _setCameraPermission(context, ref, !cameraAllowed),
            ),
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.removeModerator,
            () => notifier.setRole(room, participant, ParticipantRole.listener),
          ),
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.kickOut,
            () => notifier.kickOutParticipant(room, participant),
          ),
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.reportParticipant,
            () => _reportAndMaybeKick(context, ref),
          ),
        ]);
      } else {
        return _makeItems(context, [
          if (roomCameraEnabled)
            _FocusedMenuItemData(
              cameraAllowed ? 'Kamera iznini kaldır' : 'Kamera izni ver',
              () => _setCameraPermission(context, ref, !cameraAllowed),
            ),
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.addModerator,
            () =>
                notifier.setRole(room, participant, ParticipantRole.moderator),
          ),
          if (participant.hasRequestedToBeSpeaker)
            _FocusedMenuItemData(
              AppLocalizations.of(context)!.addSpeaker,
              () =>
                  notifier.setRole(room, participant, ParticipantRole.speaker),
            ),
          if (participant.isSpeaker)
            _FocusedMenuItemData(
              AppLocalizations.of(context)!.makeListener,
              () =>
                  notifier.setRole(room, participant, ParticipantRole.listener),
            ),
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.kickOut,
            () => notifier.kickOutParticipant(room, participant),
          ),
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.reportParticipant,
            () => _reportAndMaybeKick(context, ref),
          ),
        ]);
      }
    }

    if (me.isModerator) {
      if (participant.isModerator) return [];
      return _makeItems(context, [
        if (roomCameraEnabled)
          _FocusedMenuItemData(
            cameraAllowed ? 'Kamera iznini kaldır' : 'Kamera izni ver',
            () => _setCameraPermission(context, ref, !cameraAllowed),
          ),
        if (participant.hasRequestedToBeSpeaker)
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.addSpeaker,
            () => notifier.setRole(room, participant, ParticipantRole.speaker),
          ),
        if (participant.isSpeaker)
          _FocusedMenuItemData(
            AppLocalizations.of(context)!.makeListener,
            () => notifier.setRole(room, participant, ParticipantRole.listener),
          ),
        _FocusedMenuItemData(
          AppLocalizations.of(context)!.kickOut,
          () => notifier.kickOutParticipant(room, participant),
        ),
        _FocusedMenuItemData(
          AppLocalizations.of(context)!.reportParticipant,
          () => _reportAndMaybeKick(context, ref),
        ),
      ]);
    }

    return [];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(
      roomSessionProvider(room).select((session) => session.value?.me),
    );
    if (me == null) return const SizedBox.shrink();

    final avatarUrl = resolveAvatarUrl(ref, participant.dpUrl);
    final card = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => showUserProfileCard(
        context,
        uid: participant.uid,
        name: participant.name,
        avatarUrl: avatarUrl,
      ),
      child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _participantDocumentStream(room.id, participant.uid),
        builder: (context, snapshot) {
          final data = snapshot.data?.data();
          final gift = participant.isSpeaker && data?['activeGift'] is Map
              ? Map<String, dynamic>.from(data!['activeGift'] as Map)
              : null;
          final expiry = data?['speakerExpiresAt'];
          final giftCreatedAtValue = gift?['createdAt'];
          final giftCreatedAt = giftCreatedAtValue is Timestamp
              ? giftCreatedAtValue.toDate()
              : null;
          final giftKey = gift == null
              ? null
              : '${gift['giftId'] ?? ''}:${gift['senderUid'] ?? ''}:${giftCreatedAt?.microsecondsSinceEpoch ?? ''}';
          return StreamBuilder<void>(
            stream: ref.read(liveKitControllerProvider.notifier).videoChanges,
            builder: (context, _) {
              final videoTrack = ref.read(liveKitControllerProvider.notifier)
                  .videoTrackFor(participant.uid);
              return _GiftSoundEffect(
                giftKey: giftKey,
                giftCreatedAt: giftCreatedAt,
                child: _card(
                  context,
                  giftEmoji: gift?['emoji'] as String?,
                  giftName: gift?['name'] as String?,
                  giftSenderName: gift?['senderName'] as String?,
                  speakerExpiresAt: participant.isSpeaker && expiry is Timestamp
                      ? expiry.toDate()
                      : null,
                  likesCount: (data?['likesCount'] as num?)?.toInt() ?? 0,
                  onLike: participant.uid == me.uid ? null : () => _toggleLike(context, ref),
                  videoView: videoTrack == null ||
                          data?['cameraAllowed'] != true ||
                          data?['cameraEnabled'] != true
                      ? null
                      : LiveKitVideoRenderer(track: videoTrack),
                ),
              );
            },
          );
        },
      ),
    );

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _roomControlDocumentStream(room.id),
      builder: (context, roomSnapshot) {
        final roomData = roomSnapshot.data?.data();
        final canControlRoom = roomData?['roomControllerUid'] == me.uid && participant.uid != me.uid;
        final canModerate =
            (me.isAdmin || (me.isModerator && !participant.isModerator)) &&
            !participant.isAdmin;
        if (!canModerate && !canControlRoom) return card;
        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _participantDocumentStream(room.id, participant.uid),
          builder: (context, participantSnapshot) {
            final cameraAllowed = participantSnapshot.data?.data()?['cameraAllowed'] == true;
            return FocusedMenuHolder(
              onPressed: () {},
              menuItemExtent: MediaQuery.textScalerOf(context).scale(UiSizes.height_45),
              menuWidth: MediaQuery.sizeOf(context).width * 0.62,
              menuBoxDecoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(5.0),
                border: Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: UiSizes.width_1,
                ),
              ),
              duration: const Duration(milliseconds: 100),
              animateMenuItems: true,
              blurBackgroundColor: Theme.of(
                context,
              ).colorScheme.surface.withValues(alpha: 0.54),
              menuItems: _menuItems(
                context, ref, me,
                canControlRoom: canControlRoom,
                cameraAllowed: cameraAllowed,
                roomCameraEnabled: roomData?['videoChat'] == true,
              ),
              openWithTap: true,
              child: card,
            );
          },
        );
      },
    );
  }

  Future<void> _setCameraPermission(
    BuildContext context,
    WidgetRef ref,
    bool allowed,
  ) async {
    try {
      await ref.read(roomsRepositoryProvider).setRoomParticipantCameraPermission(
        roomId: room.id,
        targetUid: participant.uid,
        allowed: allowed,
      );
      if (context.mounted) {
        customSnackbar(
          allowed ? 'Kamera izni verildi' : 'Kamera izni kaldırıldı',
          allowed
              ? '${participant.name} artık odada görüntü açabilir.'
              : '${participant.name} için kamera kapatıldı.',
          LogType.success,
        );
      }
    } catch (error) {
      if (context.mounted) {
        customSnackbar('Kamera izni değiştirilemedi', error.toString(), LogType.error);
      }
    }
  }

  Future<void> _toggleLike(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(roomsRepositoryProvider).toggleRoomParticipantLike(
        roomId: room.id,
        targetUid: participant.uid,
      );
    } catch (error) {
      if (context.mounted) {
        customSnackbar('Beğeni gönderilemedi', error.toString(), LogType.error);
      }
    }
  }

  Future<void> _setRoomMute(
    BuildContext context,
    WidgetRef ref,
    bool muted,
  ) async {
    try {
      await ref.read(roomsRepositoryProvider).setRoomParticipantMute(
        roomId: room.id,
        targetUid: participant.uid,
        muted: muted,
      );
      if (context.mounted) {
        customSnackbar(
          muted ? 'Mikrofon kapatıldı' : 'Mikrofon açıldı',
          muted ? '${participant.name} susturuldu.' : '${participant.name} için susturma kaldırıldı.',
          LogType.success,
        );
      }
    } catch (error) {
      if (context.mounted) customSnackbar('İşlem başarısız', error.toString(), LogType.error);
    }
  }

  Widget _card(
    BuildContext context, {
    String? giftEmoji,
    String? giftName,
    String? giftSenderName,
    DateTime? speakerExpiresAt,
    int likesCount = 0,
    VoidCallback? onLike,
    Widget? videoView,
  }) => SessionParticipantCard(
    uid: participant.uid,
    name: participant.name,
    role: _userRole(context),
    avatarUrl: participant.dpUrl,
    featured: featured,
    // Speakers always use the large BlindID-inspired stage card; listeners stay compact.
    privateRoomDesign: participant.isSpeaker,
    isMicOn: participant.isSpeaker ? participant.isMicOn : null,
    handRaised: participant.hasRequestedToBeSpeaker,
    giftEmoji: giftEmoji,
    giftName: giftName,
    giftSenderName: giftSenderName,
    speakerExpiresAt: speakerExpiresAt,
    likesCount: likesCount,
    onLike: onLike,
    videoView: videoView,
  );
}

