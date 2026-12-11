import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:resonate/features/rooms/model/appwrite_room.dart';
import 'package:resonate/features/rooms/model/participant.dart';
import 'package:resonate/features/rooms/model/single_room_state.dart';
import 'package:resonate/features/rooms/view/pages/room_chat_page.dart';
import 'package:resonate/features/rooms/data/room_chat.dart';
import 'package:resonate/features/live_audio/view/widgets/audio_selector_dialog.dart';
import 'package:resonate/features/rooms/view/widgets/participant_block.dart';
import 'package:resonate/shared/widgets/session_app_bar.dart';
import 'package:resonate/shared/widgets/session_control_bar.dart';
import 'package:resonate/shared/widgets/session_exit_dialog.dart';
import 'package:resonate/shared/widgets/session_stage.dart';
import 'package:resonate/shared/widgets/session_header.dart';
import 'package:resonate/features/miniplayer/data/session_presented.dart';
import 'package:resonate/features/rooms/data/room_launcher.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';
import 'package:resonate/features/rooms/view/widgets/space_game_entry.dart';
import 'package:resonate/features/rooms/view/widgets/shared_room_wheel.dart';
import 'package:resonate/features/rooms/view/widgets/shared_room_mines.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/features/rooms/data/room_session.dart';
import 'package:resonate/features/rooms/data/services/room_gift_sound_service.dart';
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

  Future<void> _editPrivateRoom(Map<String, dynamic> data) async {
    final name = TextEditingController(text: data['name'] as String? ?? '');
    final description = TextEditingController(text: data['description'] as String? ?? '');
    var color = data['roomColor'] as String? ?? '079FE8';
    var videoChat = data['videoChat'] == true;
    final settings = await showModalBottomSheet<({String name, String description, String color, bool videoChat})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFFFFFF),
      builder: (sheetContext) => StatefulBuilder(builder: (context, setSheetState) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 24),
        child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Özel Oda Ayarları', style: TextStyle(color: Color(0xFF17324A), fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            TextField(controller: name, maxLength: 50, style: const TextStyle(color: Color(0xFF17324A)),
              decoration: const InputDecoration(labelText: 'Oda adı', labelStyle: TextStyle(color: Color(0xFF64798B)))),
            TextField(controller: description, maxLength: 240, style: const TextStyle(color: Color(0xFF17324A)),
              decoration: const InputDecoration(labelText: 'Açıklama', labelStyle: TextStyle(color: Color(0xFF64798B)))),
            const SizedBox(height: 12),
            const Text('Oda teması', style: TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 12, children: [
              for (final entry in const {'Mavi':'079FE8','Pembe':'FF35B8','Turkuaz':'16B8B0','Sarı':'F5B82E','Turuncu':'F59E0B','Gece':'25334F'}.entries)
                GestureDetector(onTap: () => setSheetState(() => color = entry.value),
                  child: CircleAvatar(radius: 20, backgroundColor: Color(int.parse('FF${entry.value}', radix: 16)),
                    child: color == entry.value ? const Icon(Icons.check, color: Colors.white) : null)),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Görüntülü sohbet', style: TextStyle(color: Color(0xFF17324A))),
              value: videoChat, onChanged: (value) => setSheetState(() => videoChat = value),
            ),
            const SizedBox(height: 12),
            SizedBox(width: double.infinity, child: FilledButton(
              onPressed: () => Navigator.pop(sheetContext, (
                name: name.text.trim(), description: description.text.trim(),
                color: color, videoChat: videoChat,
              )),
              child: const Text('Değişiklikleri Kaydet'),
            )),
          ],
        )),
      )),
    );
    name.dispose();
    description.dispose();
    if (settings == null || settings.name.isEmpty) return;
    try {
      await ref.read(roomsRepositoryProvider).updatePrivateRoomSettings(
        roomId: room.id, name: settings.name, description: settings.description,
        roomColor: settings.color, videoChat: settings.videoChat,
      );
      if (mounted) customSnackbar('Oda güncellendi', 'Özel oda ayarların kaydedildi.', LogType.success);
    } catch (error) {
      if (mounted) customSnackbar('Oda güncellenemedi', error.toString(), LogType.error);
    }
  }

  Future<void> _boostPrivateRoom() async {
    try {
      await ref.read(roomsRepositoryProvider).boostPrivateRoom(roomId: room.id);
      if (!mounted) return;
      customSnackbar('Odan öne çıkarıldı', '10 Kristal karşılığında 24 saat boyunca daha üst sıralarda gösterilecek.', LogType.success);
    } catch (error) {
      if (mounted) customSnackbar('Öne çıkarılamadı', error.toString(), LogType.error);
    }
  }

  Future<void> _changeRoomCapacity(int capacity) async {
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
      backgroundColor: const Color(0xFFF4F8FC),
      body: Stack(
        children: [
          Column(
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
                        title: data['name'] as String? ?? room.name,
                        description: data['description'] as String? ?? room.description,
                        tags: List<String>.from(data['tags'] as List? ?? room.tags),
                      ),
                    ),
                    if (canEditCapacity)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$occupied/$capacity',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Koltuk azalt',
                                visualDensity: VisualDensity.compact,
                                onPressed: waiting || capacity <= occupied
                                    ? null
                                    : () => _changeRoomCapacity(capacity - 1),
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                              IconButton(
                                tooltip: 'Koltuk artır',
                                visualDensity: VisualDensity.compact,
                                onPressed: waiting || capacity >= 12
                                    ? null
                                    : () => _changeRoomCapacity(capacity + 1),
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
                          ),
                        ],
                      ),
                    if (canEditCapacity)
                      PopupMenuButton<String>(
                        tooltip: 'Özel oda yönetimi',
                        onSelected: (value) {
                          if (value == 'edit') _editPrivateRoom(data);
                          if (value == 'boost') _boostPrivateRoom();
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.palette_outlined), title: Text('Odayı düzenle'))),
                          PopupMenuItem(value: 'boost', child: ListTile(leading: Icon(Icons.auto_awesome), title: Text('10 Kristal ile öne çıkar'))),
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
          SizedBox(height: UiSizes.height_10),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: UiSizes.width_20),
            child: Column(
              children: [
                SharedRoomWheel(roomId: room.id),
                SizedBox(height: UiSizes.height_10),
                SharedRoomMines(roomId: room.id),
                SizedBox(height: UiSizes.height_10),
                SpaceGameEntry(roomId: room.id, roomName: room.name),
              ],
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
                  );
                },
              ),
            ),
          ),
        ],
      ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 108,
            child: _RoomChatPeek(roomId: room.id, roomName: room.name),
          ),
          Positioned(
            top: 76,
            left: 16,
            right: 16,
            child: _RoomGiftCelebration(roomId: room.id),
          ),
        ],
      ),
    );
  }
}


// ignore: unused_element
class _VampireGameEntry extends ConsumerWidget {
  const _VampireGameEntry({required this.roomId, required this.roomName});
  final String roomId;
  final String roomName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('vampireGames').doc(roomId).snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final status = data?['status'] as String? ?? 'waiting';
        final count = (data?['playerCount'] as num?)?.toInt() ?? 0;
        return Material(
          color: const Color(0xFF15243D),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => showModalBottomSheet<void>(
              context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
              builder: (_) => _VampireGameSheet(roomId: roomId, roomName: roomName),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(
                  color: const Color(0xFF8E2449), borderRadius: BorderRadius.circular(14)),
                  child: const Icon(Icons.nights_stay_rounded, color: Colors.white, size: 25)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('VAMPİR KÖYLÜ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1)),
                  const SizedBox(height: 3),
                  Text(status == 'playing' ? 'Oyun devam ediyor · $count oyuncu' : '5–15 kişi · Gizli roller · Sesli tartışma',
                    style: const TextStyle(color: Color(0xFFB8C7DC), fontSize: 11)),
                ])),
                const Icon(Icons.play_circle_fill_rounded, color: Color(0xFFFF557C), size: 32),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _VampireGameSheet extends ConsumerStatefulWidget {
  const _VampireGameSheet({required this.roomId, required this.roomName});
  final String roomId;
  final String roomName;
  @override
  ConsumerState<_VampireGameSheet> createState() => _VampireGameSheetState();
}
class _VampireGameSheetState extends ConsumerState<_VampireGameSheet> {
  bool _busy = false;
  String? _role;
  String? _message;
  String? _selectedUid;

  AlphaApiClient _api() => AlphaApiClient(auth: ref.read(firebaseAuthProvider));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadRole());
  }

  Future<void> _loadRole() async {
    try {
      final result = await _api().getMyVampireRole(widget.roomId);
      if (mounted && (result['role'] as String? ?? '').isNotEmpty) {
        setState(() => _role = result['role'] as String);
      }
    } catch (_) {}
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final result = await action();
      if (mounted) {
        setState(() {
          _role = result['role'] as String? ?? _role;
          _message = result['waitingForOtherRoles'] == true
              ? 'Hamlen kaydedildi. Diğer rollerin hamleleri bekleniyor.'
              : result['waitingForVotes'] == true
                  ? 'Oyunuz kaydedildi. Diğer oyuncular bekleniyor.'
                  : result['phase'] == 'day' ? 'Sabah oldu. Köy meydanı açıldı.'
                      : result['phase'] == 'night' ? 'Gece başladı. Gizli hamleni seç.'
                          : 'Hamlen kaydedildi.';
        });
      }
    } catch (e) { if (mounted) setState(() => _message = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  String _roleLabel(String? role) => switch (role) {
    'vampire' => 'VAMPİR',
    'doctor' => 'DOKTOR',
    'seer' => 'KÂHİN',
    'hunter' => 'AVCI',
    'villager' => 'KÖYLÜ',
    _ => 'GİZLİ ROL',
  };

  @override
  Widget build(BuildContext context) {
    final game = FirebaseFirestore.instance.collection('vampireGames').doc(widget.roomId);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: game.snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final status = data['status'] as String? ?? 'waiting';
        final phase = data['phase'] as String? ?? 'waiting';
        final count = (data['playerCount'] as num?)?.toInt() ?? 0;
        final uid = ref.watch(firebaseAuthProvider).currentUser?.uid;
        final players = (data['playerUids'] as List? ?? const []).cast<String>();
        final isJoined = uid != null && players.contains(uid);
        final isHost = data['createdBy'] == uid;
        return Container(
          decoration: const BoxDecoration(color: Color(0xFF101A2D), borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.of(context).viewInsets.bottom + 24),
          child: SafeArea(top: false, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)))),
            const SizedBox(height: 18),
            Row(children: [const Icon(Icons.nights_stay_rounded, color: Color(0xFFFF557C), size: 28), const SizedBox(width: 10),
              const Expanded(child: Text('Vampir Köylü', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900))),
              Text('$count/15', style: const TextStyle(color: Color(0xFFB8C7DC), fontWeight: FontWeight.bold))]),
            const SizedBox(height: 12),
            Text(status == 'playing' ? (phase == 'night' ? 'GECE · Gizli hamle zamanı' : phase == 'day' ? 'GÜNDÜZ · Köy meydanı' : 'MAÇ TAMAMLANDI') : 'Köy meydanı · Oyuncuların katılmasını bekliyor',
              style: const TextStyle(color: Color(0xFFFFA0B7), fontWeight: FontWeight.w800, letterSpacing: .5)),
            const SizedBox(height: 8),
            const Text('Vampirler gizlice avlanır. Köylüler konuşup şüphelileri oylayarak köyü kurtarmaya çalışır.',
              style: TextStyle(color: Color(0xFFB8C7DC), height: 1.4)),
            if (_role != null) Padding(padding: const EdgeInsets.only(top: 12), child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFF263650), borderRadius: BorderRadius.circular(13), border: Border.all(color: const Color(0xFFFF557C))),
              child: Text('GİZLİ ROLÜN: ${_roleLabel(_role)}', style: const TextStyle(color: Color(0xFFFFD166), fontSize: 16, fontWeight: FontWeight.w900)))),
            if (_message != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_message!, style: const TextStyle(color: Color(0xFFFFA0B7), fontSize: 12))),
            const SizedBox(height: 12),
            if (status == 'playing' && phase != 'finished')
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: game.collection('players').snapshots(),
                builder: (context, playerSnapshot) {
                  final docs = playerSnapshot.data?.docs ?? const [];
                  final alive = docs.where((doc) => doc.data()['alive'] == true && doc.id != uid).toList();
                  if (alive.isEmpty) return const Text('Hedef seçmek için hayatta oyuncu bekleniyor.', style: TextStyle(color: Colors.white70));
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(phase == 'night' ? 'GECE HEDEFİNİ SEÇ' : 'OY VERECEĞİN OYUNCUYU SEÇ',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                    const SizedBox(height: 7),
                    SizedBox(height: 148, child: ListView.builder(
                      itemCount: alive.length,
                      itemBuilder: (context, index) {
                        final doc = alive[index];
                        final selected = _selectedUid == doc.id;
                        return ListTile(
                          dense: true,
                          onTap: () => setState(() => _selectedUid = doc.id),
                          leading: CircleAvatar(backgroundColor: selected ? const Color(0xFFFF557C) : const Color(0xFF344763),
                            child: const Icon(Icons.person, color: Colors.white, size: 18)),
                          title: Text(doc.data()['displayName'] as String? ?? 'Oyuncu', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                          trailing: Icon(selected ? Icons.check_circle : Icons.circle_outlined, color: selected ? const Color(0xFFFF557C) : Colors.white38),
                        );
                      },
                    )),
                    if (_role == 'vampire' || _role == 'doctor' || _role == 'seer' || phase == 'day')
                      SizedBox(width: double.infinity, child: FilledButton(
                        onPressed: _busy || _selectedUid == null ? null : () => _run(() => phase == 'night'
                          ? _api().submitVampireNightAction(roomId: widget.roomId, targetUid: _selectedUid!)
                          : _api().submitVampireVote(roomId: widget.roomId, targetUid: _selectedUid!)),
                        child: Text(_busy ? 'Gönderiliyor…' : phase == 'night' ? 'Gizli hamleyi gönder' : 'Oyumu gönder'))),
                  ]);
                },
              ),
            if (!isJoined && status == 'waiting')
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: _busy ? null : () => _run(() => _api().joinVampireGame(widget.roomId)),
                child: Text(_busy ? 'Bağlanıyor…' : 'Oyuna katıl'))),
            if (isJoined && status == 'waiting')
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: _busy || count < 5 || !isHost ? null : () => _run(() => _api().startVampireGame(widget.roomId)),
                child: Text(!isHost ? 'Oda kurucusu oyunu başlatır' : count < 5 ? 'Başlamak için en az 5 oyuncu' : 'Oyunu başlat'))),
            if (status == 'finished')
              Text('Maç sona erdi · Kazanan: ${data['winner'] == 'vampires' ? 'Vampirler' : 'Köylüler'}',
                style: const TextStyle(color: Color(0xFFFFD166), fontWeight: FontWeight.w900)),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: Center(child: CircularProgressIndicator())),
          ])),
        );
      },
    );
  }
}

class _RoomChatPeek extends ConsumerWidget {
  const _RoomChatPeek({required this.roomId, required this.roomName});

  final String roomId;
  final String roomName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncMessages = ref.watch(roomChatMessagesProvider(roomId, roomName, false));
    final messages = asyncMessages.value ?? const <dynamic>[];
    final visible = messages
        .where((message) => !message.isDeleted && message.pollId == null)
        .toList()
        .reversed
        .take(4)
        .toList()
        .reversed
        .toList();
    if (visible.isEmpty) return const SizedBox.shrink();

    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xD9162D49),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final message in visible)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: const Color(0xFF079FE8),
                        backgroundImage: message.creatorImgUrl.isNotEmpty
                            ? NetworkImage(message.creatorImgUrl)
                            : null,
                        child: message.creatorImgUrl.isEmpty
                            ? const Icon(Icons.person, size: 17, color: Colors.white)
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: RichText(
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          text: TextSpan(
                            children: [
                              TextSpan(
                                text: '${message.creatorName}\n',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              TextSpan(
                                text: message.content,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomGiftCelebration extends StatefulWidget {
  const _RoomGiftCelebration({required this.roomId});

  final String roomId;

  @override
  State<_RoomGiftCelebration> createState() => _RoomGiftCelebrationState();
}

class _RoomGiftCelebrationState extends State<_RoomGiftCelebration> {
  final RoomGiftSoundService _giftSound = RoomGiftSoundService();
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  Timer? _hideTimer;
  Map<String, dynamic>? _gift;
  final Set<String> _seenGiftEvents = <String>{};

  @override
  void initState() {
    super.initState();
    // Widget tests and offline previews may not have a Firebase app. Gift
    // celebrations are optional, so the room UI must remain usable without it.
    try {
      _subscription = FirebaseFirestore.instance
          .collection('rooms')
          .doc(widget.roomId)
          .collection('participants')
          .snapshots()
          .listen(_onParticipantSnapshot, onError: (_) {});
    } catch (_) {
      _subscription = null;
    }
  }

  void _onParticipantSnapshot(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final now = DateTime.now();
    for (final change in snapshot.docChanges) {
      final participantData = change.doc.data();
      if (participantData == null) continue;
      final activeGift = participantData['activeGift'];
      if (activeGift is! Map) continue;
      final createdAt = activeGift['createdAt'];
      if (createdAt is! Timestamp) continue;
      final created = createdAt.toDate();
      final age = now.difference(created);
      if (age.isNegative || age > const Duration(seconds: 20)) continue;
      final eventKey = '${change.doc.id}_${createdAt.microsecondsSinceEpoch}';
      if (!_seenGiftEvents.add(eventKey)) continue;
      if (_seenGiftEvents.length > 100) _seenGiftEvents.clear();
      _showGift(Map<String, dynamic>.from(activeGift));
    }
  }

  void _showGift(Map<String, dynamic> gift) {
    _hideTimer?.cancel();
    if (mounted) setState(() => _gift = gift);
    unawaited(_giftSound.playGiftChime());
    _hideTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted) setState(() => _gift = null);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _subscription?.cancel();
    _giftSound.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gift = _gift;
    if (gift == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        child: Material(
          key: ValueKey('${gift['createdAt']}'),
          elevation: 14,
          color: const Color(0xF21B2945),
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (gift['emoji'] ?? '🎁').toString(),
                  style: const TextStyle(fontSize: 38),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        '🎉 SESLİ HEDİYE',
                        style: TextStyle(
                          color: Color(0xFFFFD36A),
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.1,
                        ),
                      ),
                      Text(
                        '${gift['senderName'] ?? 'Bir kullanıcı'} odada ${gift['name'] ?? 'hediye'} hediyesi gönderdi!',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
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
  });

  final AppwriteRoom room;
  final SingleRoomState? state;
  final VoidCallback onLeave;
  final bool privateRoomDesign;
  final int capacity;

  @override
  Widget build(BuildContext context) {
    final participants = state?.participants ?? const <Participant>[];
    final speakers = [
      for (final participant in participants)
        if (participant.isSpeaker || participant.isAdmin) participant,
    ];
    final listeners = [
      for (final participant in participants)
        if (!participant.isSpeaker && !participant.isAdmin) participant,
    ];
    final emptySeats = privateRoomDesign
        ? (capacity - participants.length).clamp(0, 12)
        : 0;

    return SessionStage(
      columns: 3,
      featured: [
        if (speakers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text(
                    'KONUŞMACILAR',
                    style: TextStyle(
                      color: Color(0xFF17324A),
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.62,
                  ),
                  itemCount: speakers.length + emptySeats,
                  itemBuilder: (context, index) {
                    if (index >= speakers.length) {
                      return const _PrivateRoomEmptySeat();
                    }
                    final participant = speakers[index];
                    return ParticipantBlock(
                      key: ValueKey('speaker-${participant.uid}'),
                      room: room,
                      participant: participant,
                      privateRoomDesign: true,
                    );
                  },
                ),
              ],
            ),
          ),
      ],
      tileCount: listeners.length,
      tileBuilder: (_, index) {
        final participant = listeners[index];
        return ParticipantBlock(
          key: ValueKey('listener-${participant.uid}'),
          room: room,
          participant: participant,
        );
      },
      emptyState: speakers.isEmpty && listeners.isEmpty
          ? SessionStageEmpty(
              message: AppLocalizations.of(context)!.noParticipantsYet,
            )
          : null,
      controls: _Footer(room: room, onLeave: onLeave),
    );
  }
}


class _PrivateRoomEmptySeat extends StatelessWidget {
  const _PrivateRoomEmptySeat();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x66304F79),
      borderRadius: BorderRadius.circular(22),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add, size: 58, color: Colors.white),
          SizedBox(height: 8),
          Text('Sohbete Katıl', textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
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
  bool _cameraStopPending = false;

  Future<void> _stopCameraForRevocation() async {
    if (!_cameraEnabled || _cameraStopPending) return;
    _cameraStopPending = true;
    try {
      await ref.read(liveKitControllerProvider.notifier).setCameraEnabled(false);
    } catch (_) {
      // A room permission change must still hide the camera control locally.
    } finally {
      _cameraStopPending = false;
      if (mounted) setState(() => _cameraEnabled = false);
    }
  }

  Future<void> _toggleCamera() async {
    final next = !_cameraEnabled;
    final state = ref.read(roomSessionProvider(widget.room)).value;
    if (state == null) return;
    try {
      final roomSnapshot = await FirebaseFirestore.instance
          .collection('rooms').doc(widget.room.id).get();
      final participantSnapshot = await FirebaseFirestore.instance
          .collection('rooms').doc(widget.room.id)
          .collection('participants').doc(state.me.uid).get();
      final roomAllowsCamera = roomSnapshot.data()?['videoChat'] == true;
      var userAllowsCamera = participantSnapshot.data()?['cameraAllowed'] == true;
      if (next && roomAllowsCamera && !userAllowsCamera && state.me.isAdmin) {
        await ref.read(roomsRepositoryProvider).setRoomParticipantCameraPermission(
          roomId: widget.room.id,
          targetUid: state.me.uid,
          allowed: true,
        );
        userAllowsCamera = true;
      }
      if (next && (!roomAllowsCamera || !userAllowsCamera)) {
        if (mounted) customSnackbar(
          'Kamera izni gerekli',
          'Oda kamerası açık olmalı ve oda sahibi veya moderatör sana kamera izni vermeli.',
          LogType.warning,
        );
        return;
      }
      await ref.read(liveKitControllerProvider.notifier).setCameraEnabled(next);
      await FirebaseFirestore.instance
          .collection('rooms')
          .doc(widget.room.id)
          .collection('participants')
          .doc(state.me.uid)
          .set({
            'cameraEnabled': next,
            'cameraUpdatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
      if (mounted) setState(() => _cameraEnabled = next);
    } catch (error) {
      try {
        await ref.read(liveKitControllerProvider.notifier).setCameraEnabled(_cameraEnabled);
      } catch (_) {}
      if (mounted) customSnackbar('Kamera durumu güncellenemedi', error.toString(), LogType.error);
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
        if (roomData?['videoChat'] != true && _cameraEnabled) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _stopCameraForRevocation();
          });
        }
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
                StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: FirebaseFirestore.instance
                      .collection('rooms').doc(room.id)
                      .collection('participants').doc(state.me.uid).snapshots(),
                  builder: (context, participantSnapshot) {
                    final cameraAllowed = participantSnapshot.data?.data()?['cameraAllowed'] == true || state.me.isAdmin;
                    if (!cameraAllowed && _cameraEnabled) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _stopCameraForRevocation();
                      });
                    }
                    if (!cameraAllowed) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton.icon(
                        onPressed: _toggleCamera,
                        icon: Icon(_cameraEnabled ? Icons.videocam : Icons.videocam_off),
                        label: Text(_cameraEnabled ? 'Kamerayı kapat' : 'Kamerayı aç'),
                      ),
                    );
                  },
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
