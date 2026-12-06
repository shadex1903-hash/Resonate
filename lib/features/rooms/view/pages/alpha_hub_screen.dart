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
  const AlphaHubScreen({super.key, this.initialTab = 0, this.initialGroupTab = 0});

  final int initialTab;
  final int initialGroupTab;

  @override
  ConsumerState<AlphaHubScreen> createState() => _AlphaHubScreenState();
}

class _AlphaHubScreenState extends ConsumerState<AlphaHubScreen> {
  late int _mainTab;
  int _groupTab = 0;
  bool _seeding = false;
  bool _creatingQuickRoom = false;
  String? _seedError;

  @override
  void initState() {
    super.initState();
    _mainTab = widget.initialTab;
    _groupTab = widget.initialGroupTab;
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureRooms());
  }

  @override
  void didUpdateWidget(covariant AlphaHubScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab || oldWidget.initialGroupTab != widget.initialGroupTab) {
      setState(() { _mainTab = widget.initialTab; _groupTab = widget.initialGroupTab; });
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

  Stream<QuerySnapshot<Map<String, dynamic>>> get _roomStream =>
      ref.read(firestoreProvider).collection('rooms').where('status', isEqualTo: 'live').snapshots();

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

  Future<void> _createQuickRoom() async {
    if (_creatingQuickRoom) return;
    setState(() => _creatingQuickRoom = true);
    try {
      final capacity = DateTime.now().millisecondsSinceEpoch.isEven ? 3 : 4;
      final room = await ref.read(roomLauncherProvider).createAndEnterLiveRoom(
        name: 'Hızlı Sohbet Odası',
        description: 'Rastgele katılımcılarla ücretsiz sesli sohbet.',
        tags: const ['Rastgele Sohbet'],
        requestedCapacity: capacity,
        roomType: 'standard',
        category: 'Sohbet',
        videoChat: false,
        roomColor: '1688E8',
      );
      if (mounted) await openRoomSheet(context, room);
    } catch (error) {
      if (mounted) customSnackbar('Hızlı oda oluşturulamadı', error.toString(), LogType.error);
    } finally {
      if (mounted) setState(() => _creatingQuickRoom = false);
    }
  }

  Future<void> _createPrivateRoom() async {
    final name = TextEditingController();
    final description = TextEditingController();
    int capacity = 4;
    String category = 'Ortaya Karışık';
    bool videoChat = false;
    String color = '1688E8';
    final settings = await showModalBottomSheet<({String name, String description, int capacity, String category, bool videoChat, String color})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, MediaQuery.of(context).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Center(child: Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0xFFD7EAF2), borderRadius: BorderRadius.circular(9)))),
              const SizedBox(height: 20),
              const Center(child: Text('Özel Oda Oluştur', style: TextStyle(color: Color(0xFF172F42), fontSize: 23, fontWeight: FontWeight.bold))),
              const SizedBox(height: 8),
              const Center(child: Text(
                'Oda oluşturma ücreti üyelik durumuna göre hesaplanır.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.amber, fontWeight: FontWeight.w700),
              )),
              const Center(child: Text(
                'Rastgele 3–4 kişilik odalar ücretsizdir.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF607A8B), fontSize: 12),
              )),
              const SizedBox(height: 20),
              _field(name, 'Oda adı'),
              const SizedBox(height: 12),
              _field(description, 'Açıklama (isteğe bağlı)', maxLines: 2),
              const SizedBox(height: 18),
              const Text('Kategori', style: TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: category,
                dropdownColor: Colors.white,
                style: const TextStyle(color: Color(0xFF172F42)),
                decoration: _decoration(),
                items: const ['Ortaya Karışık', 'İlişkiler', 'Müzik', 'Oyun', 'Dertleşme', 'Tanışalım']
                    .map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
                onChanged: (v) => setSheetState(() => category = v ?? category),
              ),
              const SizedBox(height: 18),
              const Text('Koltuk sayısı', style: TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: capacity,
                dropdownColor: Colors.white,
                style: const TextStyle(color: Color(0xFF172F42)),
                decoration: _decoration(),
                items: List<DropdownMenuItem<int>>.generate(
                  12,
                  (index) => DropdownMenuItem<int>(
                    value: index + 1,
                    child: Text('${index + 1} Kişi'),
                  ),
                ),
                onChanged: (value) {
                  if (value != null) setSheetState(() => capacity = value);
                },
              ),
              const SizedBox(height: 18),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Görüntülü sohbet', style: TextStyle(color: Color(0xFF172F42))),
                value: videoChat,
                onChanged: (v) => setSheetState(() => videoChat = v),
              ),
              const SizedBox(height: 10),
              const Text('Oda rengi', style: TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Wrap(spacing: 12, children: [
                for (final entry in const {'Mavi':'1688E8','Turkuaz':'13A9E8','Açık mavi':'52BDE3','Deniz':'1688B8','Gece':'164D69'}.entries)
                  GestureDetector(onTap: () => setSheetState(() => color = entry.value), child: CircleAvatar(radius: 18, backgroundColor: Color(int.parse('FF${entry.value}', radix: 16)), child: color == entry.value ? const Icon(Icons.check, color: Colors.white) : null)),
              ]),
              const SizedBox(height: 24),
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: () => Navigator.pop(sheetContext, (name: name.text.trim(), description: description.text.trim(), capacity: capacity, category: category, videoChat: videoChat, color: color)),
                child: const Text('Odayı Oluştur'),
              )),
            ]),
          ),
        ),
      ),
    );
    final roomName = settings?.name;
    name.dispose(); description.dispose();
    if (settings == null || roomName == null || roomName.isEmpty) return;
    try {
      final room = await ref.read(roomLauncherProvider).createAndEnterLiveRoom(
        name: roomName,
        description: settings.description,
        tags: [settings.category],
        requestedCapacity: settings.capacity,
        roomType: 'private',
        category: settings.category,
        videoChat: settings.videoChat,
        roomColor: settings.color,
      );
      if (mounted) await openRoomSheet(context, room);
    } catch (error) {
      if (mounted) customSnackbar('Oda oluşturulamadı', error.toString(), LogType.error);
    }
  }

  InputDecoration _decoration() => InputDecoration(
    filled: true, fillColor: const Color(0xFFF0F7FA),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
  );

  Widget _field(TextEditingController controller, String hint, {int maxLines = 1}) => TextField(
    controller: controller, maxLines: maxLines,
    style: const TextStyle(color: Color(0xFF172F42)),
    decoration: _decoration().copyWith(hintText: hint, hintStyle: const TextStyle(color: Color(0xFF8296A4))),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF151B25),
      body: SafeArea(
        child: Column(children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF11A8E8), Color(0xFF24BDEB), Color(0xFF52D1E8)])),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.emoji_events, color: Colors.amber, size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('ALPHA', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: 2)),
                      Text(
                        _mainTab == 0 ? (_groupTab == 0 ? 'ALPHA Odalar' : 'Özel Odalar') : 'Hızlı Odalar',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Bilgi',
                  onPressed: () => showDialog<void>(context: context, builder: (_) => const AlertDialog(
                    title: Text('ALPHA odaları'),
                    content: Text('ALPHA odaları herkese açıktır. Özel odaları kendin oluşturabilir ve koltuk sayılarını yönetebilirsin.'),
                  )),
                  icon: const Icon(Icons.info_outline, color: Colors.white),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PairChatHubPage())),
                  icon: const Icon(Icons.phone_android, color: Colors.white),
                ),
              ]),
              Align(
                alignment: Alignment.centerRight,
                child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                  stream: ref.read(firestoreProvider).collection('users').doc(ref.read(requireUserProvider).uid).snapshots(),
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
                        const Icon(Icons.diamond, color: Color(0xFF35BFE0), size: 20),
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
              stream: _roomStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text('Odalar yüklenemedi: ${snapshot.error}', style: const TextStyle(color: Color(0xFF607A8B))));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final rooms = snapshot.data!.docs.where((doc) {
                  final data = doc.data();
                  if (_mainTab == 0 && _groupTab == 0) return data['roomType'] == 'alpha' || data['isSystemRoom'] == true;
                  if (_mainTab == 0 && _groupTab == 1) return data['roomType'] == 'private' && data['isSystemRoom'] != true;
                  return data['roomType'] != 'alpha' && data['roomType'] != 'private' && data['isSystemRoom'] != true && data['isPrivate'] != true;
                }).toList();
                if (_mainTab == 0 && _groupTab == 0 && rooms.isEmpty && _seedError != null) {
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    children: [
                      const _MiniGameStrip(),
                      Padding(
                        padding: const EdgeInsets.only(top: 28),
                        child: Text(
                          'ALPHA odaları hazırlanamadı. $_seedError',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFB7C4D1)),
                        ),
                      ),
                    ],
                  );
                }
                if (rooms.isEmpty) {
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    children: [
                      if (_mainTab == 0 && _groupTab == 0)
                        const _MiniGameStrip(),
                      const Padding(
                        padding: EdgeInsets.only(top: 42),
                        child: Center(
                          child: Text('Henüz aktif oda yok.', style: TextStyle(color: Color(0xFF607A8B))),
                        ),
                      ),
                    ],
                  );
                }
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  children: [
                    if (_mainTab == 0 && _groupTab == 0)
                      const _MiniGameStrip(),
                    for (final doc in rooms) _RoomPreviewCard(
                      id: doc.id,
                      data: doc.data(),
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
          ? FloatingActionButton.extended(
              onPressed: _createPrivateRoom,
              backgroundColor: const Color(0xFF13A9E8),
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('Özel Oda Oluştur', style: TextStyle(color: Colors.white)),
            )
          : (_mainTab == 0 && _groupTab == 0) || _mainTab == 1
              ? FloatingActionButton.extended(
                  onPressed: _creatingQuickRoom ? null : _createQuickRoom,
                  backgroundColor: const Color(0xFF13A9E8),
                  icon: _creatingQuickRoom
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.flash_on, color: Colors.white),
                  label: Text(_creatingQuickRoom ? 'Oda hazırlanıyor' : 'Hızlı Oda Kur', style: const TextStyle(color: Colors.white)),
                )
              : null,
    );
  }
}

class _RoomPreviewCard extends StatelessWidget {
  const _RoomPreviewCard({required this.id, required this.data, required this.onJoin});
  final String id;
  final Map<String, dynamic> data;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final capacity = (data['capacity'] as num?)?.toInt() ?? 4;
    final count = (data['participantCount'] as num?)?.toInt() ?? 0;
    final color = Color(int.tryParse('FF${data['roomColor'] ?? '1688E8'}', radix: 16) ?? 0xFF1688E8);
    final isAlpha = data['roomType'] == 'alpha' || data['isSystemRoom'] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(22), border: Border.all(color: Colors.white54)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(data['name'] as String? ?? 'Sohbet Odası', style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold))),
            const Icon(Icons.call, color: Colors.white70, size: 18),
            Text(' $count/$capacity', style: const TextStyle(color: Colors.white)),
            const SizedBox(width: 12),
            const Icon(Icons.people, color: Colors.white70, size: 18),
          ]),
          const SizedBox(height: 12),
          Text(data['description'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance.collection('rooms').doc(id).collection('participants').limit(6).snapshots(),
            builder: (context, snapshot) {
              final members = snapshot.data?.docs ?? const [];
              return Row(children: [
                for (final member in members.take(5))
                  Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      future: FirebaseFirestore.instance.collection('users').doc(member.id).get(),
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
        backgroundColor: Colors.white,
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
        backgroundColor: Colors.white,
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
      decoration: BoxDecoration(color: const Color(0xFF252D3A), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF344256))),
      child: Row(children: [
        Icon(icon, color: Colors.amber, size: 28),
        const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Color(0xFFF2F6FA), fontWeight: FontWeight.bold)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(color: Color(0xFFAAB8C7), fontSize: 11)),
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
      const Text('Şans Çarkı', style: TextStyle(color: Color(0xFF172F42), fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      const Icon(Icons.casino, color: Colors.amber, size: 88),
      const Text('Her çevirme 1 Altın. Ödüller sunucu tarafından belirlenir: 0, 1, 2 veya 3 Altın.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF607A8B))),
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
        const Text('Mayın Tarlası', style: TextStyle(color: Color(0xFF172F42), fontSize: 23, fontWeight: FontWeight.bold)),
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
