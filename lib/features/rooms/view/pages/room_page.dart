import 'dart:async';

import 'package:resonate/features/rooms/view/widgets/alpha_mini_games.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:resonate/features/rooms/model/appwrite_room.dart';
import 'package:resonate/features/rooms/model/participant.dart';
import 'package:resonate/features/rooms/model/single_room_state.dart';
import 'package:resonate/features/rooms/view/pages/room_chat_page.dart';
import 'package:resonate/features/live_audio/view/widgets/audio_selector_dialog.dart';
import 'package:resonate/features/rooms/view/widgets/participant_block.dart';
import 'package:resonate/shared/widgets/session_app_bar.dart';
import 'package:resonate/shared/widgets/session_control_bar.dart';
import 'package:resonate/shared/widgets/session_exit_dialog.dart';
import 'package:resonate/shared/widgets/session_stage.dart';
import 'package:resonate/shared/widgets/session_header.dart';
import 'package:resonate/features/miniplayer/data/session_presented.dart';
import 'package:resonate/features/rooms/data/room_launcher.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/features/rooms/data/room_session.dart';
import 'package:resonate/features/live_audio/data/services/livekit_controller.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';
import 'package:resonate/utils/ui_sizes.dart';

Stream<DocumentSnapshot<Map<String, dynamic>>>? _roomDocumentStream(String roomId) {
  try {
    return FirebaseFirestore.instance.collection('rooms').doc(roomId).snapshots();
  } on FirebaseException {
    return null;
  }
}

class RoomPage extends ConsumerStatefulWidget {
  const RoomPage({
    super.key,
    required this.room,
    this.confirmLeaveOnOpen = false,
  });

  final AppwriteRoom room;

  final bool confirmLeaveOnOpen;

  @override
  ConsumerState<RoomPage> createState() => _RoomPageState();
}

class _RoomPageState extends ConsumerState<RoomPage> {
  AppwriteRoom get room => widget.room;

  late final SessionPresented _presence;

  @override
  void initState() {
    super.initState();
    _presence = ref.read(sessionPresentedProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // While this sheet is up the miniplayer stands down.
      _presence.enter();
      if (widget.confirmLeaveOnOpen) _confirmAndLeave();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _presence.exit());
    super.dispose();
  }

  Future<void> _setRoomLock(bool locked) async {
    try {
      await ref.read(roomsRepositoryProvider).setRoomLock(
        roomId: room.id,
        locked: locked,
      );
      if (!mounted) return;
      customSnackbar(
        locked ? 'Oda kilitlendi' : 'Oda açıldı',
        locked ? 'Yeni katılımcılar odaya katılamaz.' : 'Katılım yeniden açıldı.',
        LogType.success,
      );
    } catch (error) {
      if (!mounted) return;
      customSnackbar('İşlem başarısız', error.toString(), LogType.error);
    }
  }

  Future<void> _changeRoomCapacity(int capacity) async {
    if (capacity < 1 || capacity > 12) return;
    try {
      await ref.read(roomsRepositoryProvider).updateRoomCapacity(
        roomId: room.id,
        capacity: capacity,
      );
      if (!mounted) return;
      customSnackbar('Koltuk sayısı güncellendi',
          'Oda kapasitesi $capacity kişiye ayarlandı.', LogType.success);
    } catch (error) {
      if (!mounted) return;
      customSnackbar('Kapasite değiştirilemedi', error.toString(), LogType.error);
    }
  }

  Future<void> _showRoomSettings(int capacity, int occupied) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Oda ayarları',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Dolu koltuk: $occupied · Toplam koltuk: $capacity/12'),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: capacity >= 12
                    ? null
                    : () {
                        Navigator.pop(sheetContext);
                        _changeRoomCapacity(capacity + 1);
                      },
                icon: const Icon(Icons.add),
                label: const Text('Koltuk ekle'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndLeave() async {
    final actionLabel = room.isUserAdmin
        ? AppLocalizations.of(context)!.delete
        : AppLocalizations.of(context)!.leave;
    final navigator = Navigator.of(context);
    final confirmed = await confirmSessionExit(context, actionLabel);
    if (!confirmed) return;
    unawaited(ref.read(roomLauncherProvider).leave(room));
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    // If an admin kicks, or the host closes the room
    ref.listen(roomSessionProvider(room), (_, next) {
      final session = next.value;
      if (session == null || (!session.wasKicked && !session.roomEnded)) return;

      final navigator = Navigator.of(context);
      final l10n = AppLocalizations.of(context)!;
      if (session.roomEnded) {
        customSnackbar(l10n.roomEnded, l10n.roomEndedMessage, LogType.info);
      } else {
        customSnackbar(l10n.oops, l10n.removedFromRoom, LogType.warning);
      }
      if (navigator.canPop()) navigator.pop();
    });

    final asyncState = ref.watch(roomSessionProvider(room));

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SessionAppBar(icon: Icons.arrow_back),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: UiSizes.width_20),
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: _roomDocumentStream(room.id),
              builder: (context, snapshot) {
                final data = snapshot.data?.data() ?? const <String, dynamic>{};
                final locked = data['isLocked'] == true;
                final capacity = (data['capacity'] as num?)?.toInt() ?? 4;
                final occupied = (data['participantCount'] as num?)?.toInt() ?? 1;
                final fixedAlphaRoom =
                    data['roomType'] == 'alpha' || data['isSystemRoom'] == true;
                final canEditCapacity = room.isUserAdmin && data['roomType'] == 'private' && !fixedAlphaRoom;
                final waiting = snapshot.connectionState == ConnectionState.waiting;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SessionHeader(
                        title: room.name,
                        description: room.description,
                        tags: room.tags,
                      ),
                    ),
                    if (canEditCapacity)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$occupied/$capacity',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          IconButton(
                            tooltip: 'Oda ayarları ve koltuk ekle',
                            visualDensity: VisualDensity.compact,
                            onPressed: waiting
                                ? null
                                : () => _showRoomSettings(capacity, occupied),
                            icon: const Icon(Icons.settings_outlined),
                          ),
                        ],
                      ),
                    if (room.isUserAdmin)
                      IconButton(
                        tooltip: locked ? 'Oda kilidini aç' : 'Odayı kilitle',
                        onPressed: waiting ? null : () => _setRoomLock(!locked),
                        icon: Icon(locked ? Icons.lock_rounded : Icons.lock_open_rounded),
                      ),
                    if (locked && !room.isUserAdmin)
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Icon(Icons.lock_rounded),
                      ),
                  ],
                );
              },
            ),
          ),
          SizedBox(height: UiSizes.height_16),
          Expanded(
            child: asyncState.when(
              loading: () => Center(
                child: LoadingAnimationWidget.threeRotatingDots(
                  color: Theme.of(context).colorScheme.primary,
                  size: MediaQuery.of(context).devicePixelRatio * 20,
                ),
              ),
              error: (e, _) =>
                  _RoomBody(room: room, state: null, onLeave: _confirmAndLeave),
              data: (state) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: _roomDocumentStream(room.id),
                builder: (context, roomSnapshot) {
                  final data = roomSnapshot.data?.data() ?? const <String, dynamic>{};
                  final privateRoomDesign = data.isNotEmpty &&
                      data['roomType'] != 'alpha' &&
                      data['isSystemRoom'] != true;
                  return _RoomBody(
                    room: room,
                    state: state,
                    onLeave: _confirmAndLeave,
                    privateRoomDesign: privateRoomDesign,
                    capacity: (data['capacity'] as num?)?.toInt() ?? 4,
                    occupied: (data['participantCount'] as num?)?.toInt() ?? state.participants.length,
                    onRemoveSeat: (nextCapacity) => _changeRoomCapacity(nextCapacity),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomBody extends StatelessWidget {
  const _RoomBody({
    required this.room,
    required this.state,
    required this.onLeave,
    this.privateRoomDesign = false,
    this.capacity = 4,
    this.occupied = 0,
    this.onRemoveSeat,
  });

  final AppwriteRoom room;
  final SingleRoomState? state;
  final VoidCallback onLeave;
  final bool privateRoomDesign;
  final int capacity;
  final int occupied;
  final ValueChanged<int>? onRemoveSeat;

  @override
  Widget build(BuildContext context) {
    final participants = state?.participants ?? const <Participant>[];
    final others = [
      for (final participant in participants)
        if (!participant.isAdmin) participant,
    ];

    return SessionStage(
      columns: privateRoomDesign ? 2 : 3,
      childAspectRatio: privateRoomDesign ? 0.62 : null,
      featured: [
        if (!privateRoomDesign)
          for (final participant in participants)
            if (participant.isAdmin)
              ParticipantBlock(
                key: ValueKey(participant.uid),
                room: room,
                participant: participant,
                featured: true,
              ),
      ],
      tileCount: privateRoomDesign
          ? (capacity > participants.length ? capacity : participants.length)
          : others.length,
      tileBuilder: (_, index) {
        if (privateRoomDesign && index >= participants.length) {
          return _PrivateRoomEmptySeat(
            canRemove: room.isUserAdmin && capacity > occupied && capacity > 1,
            onRemove: () => onRemoveSeat?.call(capacity - 1),
          );
        }
        final participant = privateRoomDesign ? participants[index] : others[index];
        return ParticipantBlock(
          key: ValueKey(participant.uid),
          room: room,
          participant: participant,
          privateRoomDesign: privateRoomDesign,
        );
      },
      emptyState: SessionStageEmpty(
        message: AppLocalizations.of(context)!.noParticipantsYet,
      ),
      controls: _Footer(room: room, onLeave: onLeave),
    );
  }
}


class _PrivateRoomEmptySeat extends StatelessWidget {
  const _PrivateRoomEmptySeat({
    required this.canRemove,
    required this.onRemove,
  });

  final bool canRemove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x66304F79),
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        children: [
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, size: 58, color: Colors.white),
                SizedBox(height: 8),
                Text('Boş koltuk', textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          if (canRemove)
            Positioned(
              top: 4,
              right: 4,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Boş koltuğu kaldır',
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemove,
                  icon: const Icon(Icons.remove, color: Colors.white, size: 20),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _sendRoomGift(
  BuildContext context,
  WidgetRef ref,
  AppwriteRoom room,
  SingleRoomState state,
) async {
  final recipients = state.participants
      .where((participant) => participant.uid != state.me.uid)
      .toList();
  if (recipients.isEmpty) {
    customSnackbar('Hediye', 'Odada hediye gönderebileceğin başka kullanıcı yok.', LogType.info);
    return;
  }
  final recipient = await showModalBottomSheet<Participant>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Hediye göndereceğin kişiyi seç')),
          for (final participant in recipients)
            ListTile(
              leading: CircleAvatar(
                backgroundImage: participant.dpUrl.isEmpty
                    ? null
                    : NetworkImage(participant.dpUrl),
                child: participant.dpUrl.isEmpty
                    ? const Icon(Icons.person)
                    : null,
              ),
              title: Text(participant.name),
              subtitle: Text(participant.isSpeaker ? 'Konuşmacı' : 'Dinleyici'),
              onTap: () => Navigator.pop(sheetContext, participant),
            ),
        ],
      ),
    ),
  );
  if (recipient == null || !context.mounted) return;

  try {
    final repository = ref.read(firebaseSocialRepositoryProvider);
    final gifts = await repository.fetchGiftCatalogue();
    if (!context.mounted || gifts.isEmpty) return;
    final gift = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Göndereceğin hediyeyi seç')),
            for (final item in gifts)
              ListTile(
                leading: Text((item['emoji'] ?? '🎁').toString(), style: const TextStyle(fontSize: 28)),
                title: Text((item['name'] ?? 'Hediye').toString()),
                subtitle: Text('${item['priceGold'] ?? 0} Gold'),
                onTap: () => Navigator.pop(sheetContext, item),
              ),
          ],
        ),
      ),
    );
    if (gift == null || !context.mounted) return;
    await repository.sendGift(
      receiverUid: recipient.uid,
      giftId: gift['id'] as String,
      roomId: room.id,
    );
    if (context.mounted) {
      customSnackbar('Hediye gönderildi', '${recipient.name} için ${gift['name']} gönderildi.', LogType.success);
    }
  } catch (error) {
    if (context.mounted) {
      customSnackbar('Hediye gönderilemedi', error.toString(), LogType.error);
    }
  }
}

class _Footer extends ConsumerStatefulWidget {
  const _Footer({required this.room, required this.onLeave});

  final AppwriteRoom room;
  final VoidCallback onLeave;

  @override
  ConsumerState<_Footer> createState() => _FooterState();
}

class _FooterState extends ConsumerState<_Footer> {
  bool _cameraEnabled = false;

  Future<void> _toggleCamera() async {
    try {
      await ref.read(liveKitControllerProvider.notifier).setCameraEnabled(!_cameraEnabled);
      if (mounted) setState(() => _cameraEnabled = !_cameraEnabled);
    } catch (error) {
      if (mounted) customSnackbar('Kamera açılamadı', error.toString(), LogType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final onLeave = widget.onLeave;
    final state = ref.watch(roomSessionProvider(room)).value;
    if (state == null) return const SizedBox.shrink();
    final notifier = ref.read(roomSessionProvider(room).notifier);

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _roomDocumentStream(room.id),
      builder: (context, roomSnapshot) {
        final roomData = roomSnapshot.data?.data();
        final controllerUid = roomData?['roomControllerUid'] as String?;
        final isAlphaRoom = roomData?['roomType'] == 'alpha' ||
            roomData?['isSystemRoom'] == true;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state.me.isSpeaker)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.timer_outlined),
                    label: const Text('Süreyi uzat'),
                    onPressed: () async {
                      try {
                        final result = await notifier.extendParticipantTime(room: room);
                        if (!context.mounted) return;
                        final seconds = (result['secondsAdded'] as num?)?.toInt() ?? 0;
                        final paidWithGold = result['payment'] == 'gold';
                        customSnackbar(
                          'Süre uzatıldı',
                          paidWithGold
                              ? '2 Altın karşılığında $seconds saniye eklendi.'
                              : 'Günlük hakkından $seconds saniye eklendi.',
                          LogType.success,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          customSnackbar('Süre uzatılamadı', error.toString(), LogType.error);
                        }
                      }
                    },
                  ),
                ),
              if (!isAlphaRoom && (controllerUid == null || controllerUid.isEmpty))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.workspace_premium_outlined),
                    label: const Text('Odayı sahiplen · 1 Altın'),
                    onPressed: () async {
                      try {
                        await ref.read(roomsRepositoryProvider).claimRoomControl(roomId: room.id);
                        if (context.mounted) {
                          customSnackbar('Oda kontrolü sende', 'Diğer katılımcıların mikrofonlarını yönetebilirsin.', LogType.success);
                        }
                      } catch (error) {
                        if (context.mounted) customSnackbar('Oda sahiplenilemedi', error.toString(), LogType.error);
                      }
                    },
                  ),
                )
              else if (!isAlphaRoom && controllerUid == state.me.uid)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('Oda kontrolü sende · Katılımcıları susturabilirsin'),
                ),
              if (roomData?['videoChat'] == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: _toggleCamera,
                    icon: Icon(_cameraEnabled ? Icons.videocam : Icons.videocam_off),
                    label: Text(_cameraEnabled ? 'Kamerayı kapat' : 'Kamerayı aç'),
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => showAlphaMiniGames(context),
                    icon: const Icon(Icons.sports_esports_outlined),
                    label: const Text('Mini oyunlar'),
                  ),
                ),
              ),
              SessionControlBar(
                controls: [
          SessionControl(SessionControlKind.leave, onTap: onLeave),
          SessionControl(
            SessionControlKind.mic,
            active: state.me.isMicOn,
            onTap: state.me.isSpeaker
                ? () => state.me.isMicOn
                      ? notifier.turnOffMic(room)
                      : notifier.turnOnMic(room)
                : null,
          ),
          SessionControl(
            SessionControlKind.raiseHand,
            active: state.me.hasRequestedToBeSpeaker,
            onTap: () => state.me.hasRequestedToBeSpeaker
                ? notifier.unRaiseHand(room)
                : notifier.raiseHand(room),
          ),
          SessionControl(
            SessionControlKind.audioDevice,
            onTap: () => showAudioDeviceSelector(context),
          ),
          SessionControl(
            SessionControlKind.gift,
            onTap: () => _sendRoomGift(context, ref, room, state),
          ),
          SessionControl(
            SessionControlKind.chat,
            onTap: () => openLiveRoomChatSheet(context, room),
          ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> openRoomSheet(
  BuildContext context,
  AppwriteRoom room, {
  bool confirmLeave = false,
}) {
  return showModalBottomSheet(
    context: context,
    builder: (_) => RoomPage(room: room, confirmLeaveOnOpen: confirmLeave),
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(50)),
    ),
    isScrollControlled: true,
    enableDrag: true,
    isDismissible: false,
  );
}
