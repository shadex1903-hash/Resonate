import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/rooms/data/repositories/rooms_repository.dart';
import 'package:resonate/features/rooms/data/room_launcher.dart';
import 'package:resonate/features/rooms/view/pages/room_page.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';

class AlphaHubScreen extends ConsumerStatefulWidget {
  const AlphaHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<AlphaHubScreen> createState() => _AlphaHubScreenState();
}

class _AlphaHubScreenState extends ConsumerState<AlphaHubScreen> {
  late int _mainTab;
  int _groupTab = 0;
  bool _seeding = false;
  String? _seedError;

  @override
  void initState() {
    super.initState();
    _mainTab = widget.initialTab;
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureRooms());
  }

  @override
  void didUpdateWidget(covariant AlphaHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      setState(() => _mainTab = widget.initialTab);
    }
  }

  Future<void> _ensureRooms() async {
    if (_seeding) return;
    setState(() { _seeding = true; _seedError = null; });
    try {
      await ref.read(firebaseFunctionsProvider).httpsCallable('ensureAlphaRooms').call();
    } catch (error) {
      if (mounted) setState(() => _seedError = error.toString());
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _join(String id) async {
    try {
      final uid = ref.read(requireUserProvider).uid;
      final room = await ref.read(roomsRepositoryProvider).getRoomById(id, uid);
      if (room == null || !mounted) throw StateError('Oda bulunamadı.');
      final entered = await ref.read(roomLauncherProvider).enterRoom(room);
      if (mounted) await openRoomSheet(context, entered);
    } catch (error) {
      if (mounted) customSnackbar('Odaya katılınamadı', error.toString(), LogType.error);
    }
  }

  Future<void> _createPrivateRoom() async {
    // Tek dokunuşla varsayılan özel oda oluştur; kullanıcıyı ayar formuna sokma.
    final now = DateTime.now();
    final roomName = 'Oda ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    try {
      final room = await ref.read(roomLauncherProvider).createAndEnterLiveRoom(
        name: roomName,
        description: 'Yeni sohbetlere açık özel oda',
        tags: const ['Ortaya Karışık'],
        requestedCapacity: 4,
        roomType: 'private',
        category: 'Ortaya Karışık',
        videoChat: false,
        roomColor: '16A8D8',
      );
      if (mounted) await openRoomSheet(context, room);
    } catch (error) {
      if (!mounted) return;
      final message = error.toString();
      customSnackbar(
        'Oda oluşturulamadı',
        message.contains('NOT_FOUND') || message.contains('not-found')
            ? 'Oda servisi henüz sunucuda etkin değil. Firebase Functions dağıtımı gerekiyor.'
            : message,
        LogType.error,
      );
    }
  }


  @override
  Widget build(BuildContext context) {
    final firestore = ref.watch(firestoreProvider);
    final roomStream = firestore.collection('rooms').where('status', isEqualTo: 'live').snapshots();
    return Scaffold(
      backgroundColor: const Color(0xFF071321),
      body: SafeArea(
        child: Column(children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF0A263D), Color(0xFF0B4564), Color(0xFF087EA8)])),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.emoji_events, color: Colors.amber, size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _mainTab == 0 ? 'Grup Sohbet' : 'Odalar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                  padding: EdgeInsets.zero,
                  tooltip: 'Bilgi',
                  onPressed: () => showDialog<void>(context: context, builder: (_) => const AlertDialog(
                    title: Text('ALPHA odaları'),
                    content: Text('ALPHA odaları herkese açıktır. Özel odaları kendin oluşturabilir ve koltuk sayılarını yönetebilirsin.'),
                  )),
                  icon: const Icon(Icons.info_outline, color: Colors.white),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                  padding: EdgeInsets.zero,
                  tooltip: 'Favori odalarım',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const _FavoriteRoomsPage()),
                  ),
                  icon: const Icon(Icons.favorite_rounded, color: Color(0xFFFF8EAA)),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                  padding: EdgeInsets.zero,
                  tooltip: 'Pair Chat',
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PairChatHubPage())),
                  icon: const Icon(Icons.phone_android, color: Colors.white),
                ),
              ]),
              Align(
                alignment: Alignment.centerRight,
                child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: firestore.collection('users').doc(ref.read(requireUserProvider).uid).snapshots(),
                  builder: (context, snapshot) {
                    final wallet = snapshot.data?.data() ?? const <String, dynamic>{};
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .9), borderRadius: BorderRadius.circular(18)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.monetization_on, color: Color(0xFFFFB300), size: 20),
                        const SizedBox(width: 4),
                        Text('${wallet['goldBalance'] ?? 0}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                        const SizedBox(width: 12),
                        const Icon(Icons.diamond, color: Color(0xFF9B59FF), size: 20),
                        const SizedBox(width: 4),
                        Text('${wallet['crystalBalance'] ?? 0}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                      ]),
                    );
                  },
                ),
              ),
            ]),
          ),
          if (_mainTab == 0) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: SegmentedButton<int>(
                segments: const [ButtonSegment(value: 0, label: Text('ALPHA Odalar')), ButtonSegment(value: 1, label: Text('Özel Odalar'))],
                selected: {_groupTab},
                onSelectionChanged: (v) => setState(() => _groupTab = v.first),
              ),
            ),
          ],
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: roomStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_rounded, color: Color(0xFF63CBEA), size: 42), const SizedBox(height: 12), const Text('Odalar şu an yüklenemiyor', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17)), const SizedBox(height: 6), Text('Bağlantını kontrol edip tekrar dene.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .62))), const SizedBox(height: 12), OutlinedButton.icon(onPressed: _ensureRooms, icon: const Icon(Icons.refresh), label: const Text('Tekrar dene'))])));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final rooms = snapshot.data!.docs.where((doc) {
                  final data = doc.data();
                  if (_mainTab == 0 && _groupTab == 0) return data['roomType'] == 'alpha' || data['isSystemRoom'] == true;
                  if (_mainTab == 0 && _groupTab == 1) return data['roomType'] == 'private' && data['isSystemRoom'] != true;
                  return data['roomType'] != 'alpha' && data['roomType'] != 'private' && data['isSystemRoom'] != true && data['isPrivate'] != true;
                }).toList();

                rooms.sort((a, b) {
                  final now = DateTime.now();
                  final aUntil = a.data()['boostExpiresAt'] as Timestamp?;
                  final bUntil = b.data()['boostExpiresAt'] as Timestamp?;
                  final aBoosted = aUntil != null && aUntil.toDate().isAfter(now);
                  final bBoosted = bUntil != null && bUntil.toDate().isAfter(now);
                  if (aBoosted != bBoosted) return aBoosted ? -1 : 1;
                  return ((b.data()['boostCount'] as num?)?.toInt() ?? 0)
                      .compareTo((a.data()['boostCount'] as num?)?.toInt() ?? 0);
                });
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  children: [
                    if (_mainTab == 0 && _groupTab == 0) ...[
                      const _MiniGameStrip(),
                      const SizedBox(height: 14),
                    ],
                    if (rooms.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 44),
                        child: Center(
                          child: Text(
                            _mainTab == 0 && _groupTab == 0
                                ? (_seedError == null
                                    ? 'ALPHA Odaları hazırlanıyor…'
                                    : 'ALPHA Odaları şu an yüklenemiyor. Sunucu bağlantısı kontrol edilmeli.')
                                : 'Henüz aktif oda yok.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFFB6C7D4), fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    for (final doc in rooms) _RoomPreviewCard(
                      id: doc.id,
                      data: doc.data(),
                      firestore: firestore,
                      uid: ref.read(requireUserProvider).uid,
                      onJoin: () => _join(doc.id),
                    ),
                  ],
                );
              },
            ),
          ),
        ]),
      ),
      floatingActionButton: _mainTab == 0 && _groupTab == 1
          ? FloatingActionButton(onPressed: _createPrivateRoom, backgroundColor: const Color(0xFF13A9E8), child: const Icon(Icons.add, color: Colors.white, size: 34))
          : null,
    );
  }
}

class _RoomPreviewCard extends StatelessWidget {
  const _RoomPreviewCard({required this.id, required this.data, required this.firestore, required this.uid, required this.onJoin});
  final String id;
  final Map<String, dynamic> data;
  final FirebaseFirestore firestore;
  final String uid;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final capacity = (data['capacity'] as num?)?.toInt() ?? 4;
    final count = (data['participantCount'] as num?)?.toInt() ?? 0;
    final color = Color(int.tryParse('FF${data['roomColor'] ?? '5B2DA8'}', radix: 16) ?? 0xFF5B2DA8);
    final isAlpha = data['roomType'] == 'alpha' || data['isSystemRoom'] == true;
    final boostExpiry = data['boostExpiresAt'] as Timestamp?;
    final isBoosted = boostExpiry != null && boostExpiry.toDate().isAfter(DateTime.now());
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color, Color.lerp(color, const Color(0xFF071A2B), .34)!]), borderRadius: BorderRadius.circular(24), border: Border.all(color: isBoosted ? const Color(0xFFFFD76A) : Colors.white.withValues(alpha: .24), width: isBoosted ? 2 : 1), boxShadow: [BoxShadow(color: color.withValues(alpha: .22), blurRadius: 18, offset: const Offset(0, 8))]),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (isBoosted) ...[
            Row(children: const [Icon(Icons.auto_awesome, color: Color(0xFFFFD76A), size: 17), SizedBox(width: 6), Text('ÖNE ÇIKARILAN ODA', style: TextStyle(color: Color(0xFFFFE7A3), fontWeight: FontWeight.w900, letterSpacing: 1))]),
            const SizedBox(height: 8),
          ],
          Row(children: [
            Expanded(child: Text(data['name'] as String? ?? 'Sohbet Odası', style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold))),
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: firestore.collection('users').doc(uid).collection('favoriteRooms').doc(id).snapshots(),
              builder: (context, favoriteSnapshot) {
                final isFavorite = favoriteSnapshot.data?.exists == true;
                return IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: isFavorite ? 'Favorilerden çıkar' : 'Favorilere ekle',
                  onPressed: () async {
                    try {
                      await FirebaseFunctions.instance.httpsCallable('toggleFavoriteRoom').call({'roomId': id});
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Favori işlemi yapılamadı: $error')),
                        );
                      }
                    }
                  },
                  icon: Icon(
                    isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: isFavorite ? const Color(0xFFFF6B91) : Colors.white70,
                  ),
                );
              },
            ),
            const Icon(Icons.call, color: Colors.white70, size: 18),
            Text(' $count/$capacity', style: const TextStyle(color: Colors.white)),
            const SizedBox(width: 12),
            const Icon(Icons.people, color: Colors.white70, size: 18),
          ]),
          const SizedBox(height: 12),
          Text(data['description'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: firestore.collection('rooms').doc(id).collection('participants').limit(6).snapshots(),
            builder: (context, snapshot) {
              final members = snapshot.data?.docs ?? const [];
              return Row(children: [
                for (final member in members.take(5))
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      future: firestore.collection('users').doc(member.id).get(),
                      builder: (context, profile) {
                        final user = profile.data?.data();
                        final url = user?['profileImageUrl'] as String? ?? user?['photoUrl'] as String?;
                        return CircleAvatar(
                          radius: 17,
                          backgroundColor: Colors.black26,
                          backgroundImage: url == null || url.isEmpty ? null : NetworkImage(url),
                          child: url == null || url.isEmpty ? const Icon(Icons.person, color: Colors.white70, size: 17) : null,
                        );
                      },
                    ),
                  ),
                if (members.length > 5)
                  CircleAvatar(radius: 17, backgroundColor: Colors.black38, child: Text('+${members.length - 5}', style: const TextStyle(color: Colors.white, fontSize: 11))),
                const Spacer(),
                if (data['videoChat'] == true)
                  const Icon(Icons.videocam, color: Colors.white, size: 19),
                if (data['isLocked'] == true)
                  const Padding(padding: EdgeInsets.only(left: 7), child: Icon(Icons.lock, color: Colors.white, size: 17)),
              ]);
            },
          ),
          const SizedBox(height: 12),
          Row(children: [
            Icon(isAlpha ? Icons.public : Icons.lock_outline, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(child: Text(isAlpha ? 'Sürekli açık ALPHA odası' : '${data['category'] ?? 'Özel oda'}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
            FilledButton(onPressed: count >= capacity || data['isLocked'] == true ? null : onJoin, child: const Text('Katıl')),
          ]),
        ]),
      ),
    );
  }
}

class _FavoriteRoomsPage extends ConsumerWidget {
  const _FavoriteRoomsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(requireUserProvider).uid;
    final firestore = ref.watch(firestoreProvider);
    return Scaffold(
      backgroundColor: const Color(0xFF071321),
      appBar: AppBar(backgroundColor: const Color(0xFF0A263D), foregroundColor: Colors.white, title: const Text('Favori Odalarım')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: firestore.collection('users').doc(uid).collection('favoriteRooms').orderBy('createdAt', descending: true).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Favori odalar yüklenemedi.', style: TextStyle(color: Colors.white70)));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: Color(0xFF63CBEA)));
          final favorites = snapshot.data!.docs;
          if (favorites.isEmpty) return const Center(child: Padding(
            padding: EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.favorite_border_rounded, color: Color(0xFFFF8EAA), size: 58),
              SizedBox(height: 12),
              Text('Henüz favori odan yok', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              SizedBox(height: 6),
              Text('Oda kartlarındaki kalp simgesine dokunarak odalarını burada toplayabilirsin.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFB6C7D4))),
            ]),
          ));
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: favorites.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final roomId = favorites[index].id;
              return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                future: firestore.collection('rooms').doc(roomId).get(),
                builder: (context, roomSnapshot) {
                  if (!roomSnapshot.hasData) return const ListTile(leading: CircularProgressIndicator(color: Color(0xFF63CBEA)), title: Text('Oda yükleniyor…', style: TextStyle(color: Colors.white70)));
                  final roomDoc = roomSnapshot.data!;
                  if (!roomDoc.exists || roomDoc.data()?['status'] != 'live') return Card(
                    color: const Color(0xFF13283D),
                    child: ListTile(
                      title: Text(favorites[index].data()['roomName'] as String? ?? 'Artık aktif olmayan oda', style: const TextStyle(color: Colors.white)),
                      subtitle: const Text('Bu oda artık aktif değil.', style: TextStyle(color: Colors.white60)),
                      trailing: IconButton(tooltip: 'Favorilerden kaldır', icon: const Icon(Icons.favorite, color: Color(0xFFFF8EAA)), onPressed: () async {
                        try { await FirebaseFunctions.instance.httpsCallable('toggleFavoriteRoom').call({'roomId': roomId}); } catch (_) {}
                      }),
                    ),
                  );
                  final data = roomDoc.data()!;
                  final count = (data['participantCount'] as num?)?.toInt() ?? 0;
                  final capacity = (data['capacity'] as num?)?.toInt() ?? 4;
                  return Card(
                    color: const Color(0xFF13283D),
                    child: ListTile(
                      onTap: count >= capacity ? null : () async {
                        try {
                          final room = await ref.read(roomsRepositoryProvider).getRoomById(roomId, uid);
                          if (room == null || !context.mounted) return;
                          final entered = await ref.read(roomLauncherProvider).enterRoom(room);
                          if (context.mounted) await openRoomSheet(context, entered);
                        } catch (error) {
                          if (context.mounted) customSnackbar('Odaya katılınamadı', error.toString(), LogType.error);
                        }
                      },
                      leading: const CircleAvatar(backgroundColor: Color(0xFF24465C), child: Icon(Icons.meeting_room_rounded, color: Color(0xFF63CBEA))),
                      title: Text(data['name'] as String? ?? 'ALPHA Odası', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                      subtitle: Text('${count}/${capacity} kişi · ${data['category'] ?? 'Sohbet'}', style: const TextStyle(color: Colors.white60)),
                      trailing: IconButton(
                        tooltip: 'Favorilerden çıkar',
                        icon: const Icon(Icons.favorite, color: Color(0xFFFF8EAA)),
                        onPressed: () async {
                          try { await FirebaseFunctions.instance.httpsCallable('toggleFavoriteRoom').call({'roomId': roomId}); }
                          catch (error) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İşlem yapılamadı: $error'))); }
                        },
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _MiniGameStrip extends StatelessWidget {
  const _MiniGameStrip();

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: _MiniGameButton(
      icon: Icons.casino,
      title: 'Şans Çarkı',
      subtitle: '1 Altın · 0–3 Altın ödül',
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF101D30),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => const _WheelGameSheet(),
      ),
    )),
    const SizedBox(width: 10),
    Expanded(child: _MiniGameButton(
      icon: Icons.grid_view_rounded,
      title: 'Mayın Tarlası',
      subtitle: '1 Altın · güvenli kutuları aç',
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF101D30),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => const _MinesGameSheet(),
      ),
    )),
  ]);
}

class _MiniGameButton extends StatelessWidget {
  const _MiniGameButton({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: const Color(0xFF13283D), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF2C526B)), boxShadow: const [BoxShadow(color: Color(0x16000000), blurRadius: 12, offset: Offset(0, 5))]),
      child: Row(children: [
        Icon(icon, color: Colors.amber, size: 28),
        const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(color: Color(0xFFB7C9D8), fontSize: 11)),
        ])),
      ]),
    ),
  );
}

class _WheelGameSheet extends StatefulWidget {
  const _WheelGameSheet();

  @override
  State<_WheelGameSheet> createState() => _WheelGameSheetState();
}

class _WheelGameSheetState extends State<_WheelGameSheet> {
  bool _busy = false;
  int? _reward;
  String? _error;

  Future<void> _spin() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _reward = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('playGoldWheel').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() => _reward = (data['rewardGold'] as num?)?.toInt() ?? 0);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(22, 22, 22, MediaQuery.of(context).viewInsets.bottom + 28),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Şans Çarkı', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      const Icon(Icons.casino, color: Colors.amber, size: 88),
      const Text('Her çevirme 1 Altın. Ödüller sunucu tarafından belirlenir: 0, 1, 2 veya 3 Altın.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
      if (_reward != null) Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(_reward == 0 ? 'Bu kez ödül çıkmadı.' : 'Tebrikler! $_reward Altın kazandın.', style: const TextStyle(color: Colors.amber, fontSize: 18, fontWeight: FontWeight.bold)),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: _busy ? null : _spin,
        child: _busy ? const CircularProgressIndicator() : const Text('1 Altın karşılığında çevir'),
      )),
    ]),
  );
}

class _MinesGameSheet extends StatefulWidget {
  const _MinesGameSheet();

  @override
  State<_MinesGameSheet> createState() => _MinesGameSheetState();
}

class _MinesGameSheetState extends State<_MinesGameSheet> {
  String? _sessionId;
  final Set<int> _opened = {};
  bool _busy = false;
  bool _lost = false;
  bool _finished = false;
  int _reward = 0;
  String? _error;

  Future<void> _start() async {
    setState(() { _busy = true; _error = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('startGoldMinesGame').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _sessionId = data['sessionId'] as String;
        _opened.clear(); _lost = false; _finished = false; _reward = 0;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reveal(int index) async {
    final session = _sessionId;
    if (session == null || _busy || _lost || _finished || _opened.contains(index)) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('revealGoldMinesCell').call({'sessionId': session, 'index': index});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _opened.add(index);
        _lost = data['lost'] == true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cashOut() async {
    final session = _sessionId;
    if (session == null || _busy || _lost || _finished || _opened.isEmpty) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('cashOutGoldMinesGame').call({'sessionId': session});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() { _reward = (data['rewardGold'] as num?)?.toInt() ?? 0; _finished = true; });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeCount = _opened.length;
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 22, 22, MediaQuery.of(context).viewInsets.bottom + 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Mayın Tarlası', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Oyun 1 Altın. 9 kutuda 2 mayın var. Güvenli kutuları aç ve istediğin anda ödülünü al.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
        const SizedBox(height: 14),
        if (_sessionId == null)
          SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy ? null : _start, child: Text(_busy ? 'Hazırlanıyor...' : '1 Altın ile başla')))
        else ...[
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 9, mainAxisSpacing: 9),
            itemCount: 9,
            itemBuilder: (context, index) {
              final opened = _opened.contains(index);
              return FilledButton(
                onPressed: opened || _busy || _lost || _finished ? null : () => _reveal(index),
                style: FilledButton.styleFrom(backgroundColor: opened ? (_lost && index == _opened.last ? Colors.red : Colors.green) : const Color(0xFF1255A6)),
                child: Icon(opened ? (_lost && index == _opened.last ? Icons.warning : Icons.diamond) : Icons.question_mark, color: Colors.white, size: 26),
              );
            },
          ),
          const SizedBox(height: 10),
          Text(_lost ? 'Mayına bastın. Oyun bitti.' : _finished ? 'Ödülün: $_reward Altın' : 'Güvenli kutu: $safeCount · Tahsil edilebilir ödül: ${const [0,1,1,2,3,5,8,12][safeCount]} Altın',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          if (!_lost && !_finished)
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy || safeCount == 0 ? null : _cashOut, child: const Text('Ödülü al'))),
          if (_lost || _finished)
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy ? null : _start, child: const Text('Yeni oyun'))),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 10), child: CircularProgressIndicator()),
      ]),
    );
  }
}
