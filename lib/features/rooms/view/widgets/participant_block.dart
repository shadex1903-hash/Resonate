import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:focused_menu/focused_menu.dart';
import 'package:focused_menu/modals.dart';
import 'package:resonate/features/profile/view/widgets/user_profile_card.dart';
import 'package:resonate/features/rooms/model/appwrite_room.dart';
import 'package:resonate/features/rooms/model/participant.dart';
import 'package:resonate/features/rooms/data/room_session.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/shared/widgets/session_participant_card.dart';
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

class ParticipantBlock extends ConsumerWidget {
  const ParticipantBlock({
    super.key,
    required this.room,
    required this.participant,
    this.featured = false,
  });

  final AppwriteRoom room;
  final Participant participant;

  final bool featured;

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
    Participant me, {
    required bool canControlRoom,
  }) {
    if (canControlRoom && !participant.isAdmin) {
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
          return Stack(
            clipBehavior: Clip.none,
            children: [
              _card(context, giftEmoji: gift?['emoji'] as String?),
              if (participant.isSpeaker && expiry is Timestamp)
                Positioned(
                  top: -6,
                  right: -6,
                  child: _ParticipantCountdown(expiresAt: expiry.toDate()),
                ),
            ],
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
          menuItems: _menuItems(context, ref, me, canControlRoom: canControlRoom),
          openWithTap: true,
          child: card,
        );
      },
    );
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

  Widget _card(BuildContext context, {String? giftEmoji}) => SessionParticipantCard(
    uid: participant.uid,
    name: participant.name,
    role: _userRole(context),
    avatarUrl: participant.dpUrl,
    featured: featured,
    isMicOn: participant.isSpeaker ? participant.isMicOn : null,
    handRaised: participant.hasRequestedToBeSpeaker,
    giftEmoji: giftEmoji,
  );
}

class _ParticipantCountdown extends StatefulWidget {
  const _ParticipantCountdown({required this.expiresAt});
  final DateTime expiresAt;

  @override
  State<_ParticipantCountdown> createState() => _ParticipantCountdownState();
}

class _ParticipantCountdownState extends State<_ParticipantCountdown> {
  Timer? _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void didUpdateWidget(covariant _ParticipantCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) {
      _now = DateTime.now();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.expiresAt.difference(_now).inSeconds.clamp(0, 86400);
    final minutes = (remaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (remaining % 60).toString().padLeft(2, '0');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: remaining <= 30 ? Colors.red.shade700 : Colors.black87,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white70, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          '$minutes:$seconds',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
