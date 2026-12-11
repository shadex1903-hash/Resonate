import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';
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
  bool _creatingQuickRoom = false;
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
      final api = AlphaApiClient(
        auth: const String.fromEnvironment('ALPHA_API_BASE_URL').isEmpty
            ? null
            : ref.read(firebaseAuthProvider),
      );
      if (api.isConfigured) {
        await api.ensureAlphaRooms();
      } else {
        await ref.read(firebaseFunctionsProvider).httpsCallable('ensureAlphaRooms').call();
      }
    } catch (error) {
      if (mounted) setState(() => _seedError = error.toString());
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _createQuickRoom() async {
    if (_creatingQuickRoom) return;
    setState(() => _creatingQuickRoom = true);
    try {
      final capacity = math.Random.secure().nextBool() ? 3 : 4;
      final room = await ref.read(roomLauncherProvider).createAndEnterLiveRoom(
        name: 'ALPHA Hızlı Sohbet',
        description: '$capacity kişilik rastgele sesli sohbet odası',
        tags: const ['Hızlı Sohbet', 'ALPHA'],
        requestedCapacity: capacity,
        roomType: 'standard',
        category: 'Hızlı Sohbet',
        roomColor: '079FE8',
      );
      if (mounted) await openRoomSheet(context, room);
    } catch (error) {
      if (mounted) {
        customSnackbar(
          'Oda oluşturulamadı',
          'Hızlı oda sunucusuna bağlanılamadı. Biraz sonra tekrar dene. ($error)',
          LogType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _creatingQuickRoom = false);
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
    final name = TextEditingController();
    final description = TextEditingController();
    var capacity = 4;
    var color = '16A8D8';
    var videoChat = false;
    final settings = await showModalBottomSheet<({
      String name,
      String description,
      int capacity,
      String color,
      bool videoChat,
    })>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20, 22, 20, MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Özel Oda Oluştur',
                  style: TextStyle(color: Color(0xFF10263D), fontSize: 22, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Odanın adını, kapasitesini ve görünümünü belirle.',
                  style: TextStyle(color: Color(0xFF718497)),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: name,
                  maxLength: 50,
                  style: const TextStyle(color: Color(0xFF17324A)),
                  decoration: const InputDecoration(
                    labelText: 'Oda adı',
                    labelStyle: TextStyle(color: Color(0xFF64798B)),
                    prefixIcon: Icon(Icons.meeting_room_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: description,
                  maxLength: 240,
                  minLines: 2,
                  maxLines: 3,
                  style: const TextStyle(color: Color(0xFF17324A)),
                  decoration: const InputDecoration(
                    labelText: 'Oda açıklaması',
                    labelStyle: TextStyle(color: Color(0xFF64798B)),
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Koltuk sayısı', style: TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final seats in const [4, 6, 8, 10, 12])
                      ChoiceChip(
                        label: Text('$seats kişi'),
                        selected: capacity == seats,
                        onSelected: (_) => setSheetState(() => capacity = seats),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Oda teması', style: TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final entry in const {
                      'Mavi': '16A8D8',
                      'Açık Mavi': '079FE8',
                      'Pembe': 'E91E63',
                      'Turuncu': 'F59E0B',
                      'Turkuaz': '16B8B0',
                      'Gece': '25334F',
                    }.entries)
                      GestureDetector(
                        onTap: () => setSheetState(() => color = entry.value),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: Color(int.parse('FF${entry.value}', radix: 16)),
                          child: color == entry.value
                              ? const Icon(Icons.check, color: Colors.white)
                              : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Görüntülü sohbet', style: TextStyle(color: Color(0xFF17324A))),
                  subtitle: const Text('Odaya kamera ile katılıma izin ver', style: TextStyle(color: Color(0xFF64798B))),
                  value: videoChat,
                  onChanged: (value) => setSheetState(() => videoChat = value),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF35B8), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    onPressed: () {
                      final roomName = name.text.trim();
                      if (roomName.isEmpty) return;
                      Navigator.pop(sheetContext, (
                        name: roomName,
                        description: description.text.trim(),
                        capacity: capacity,
                        color: color,
                        videoChat: videoChat,
                      ));
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Özel Odayı Oluştur'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    name.dispose();
    description.dispose();
    if (settings == null || !mounted) return;
    try {
      final room = await ref.read(roomLauncherProvider).createAndEnterLiveRoom(
        name: settings.name,
        description: settings.description,
        tags: const ['Ortaya Karışık'],
        requestedCapacity: settings.capacity,
        roomType: 'private',
        category: 'Ortaya Karışık',
        videoChat: settings.videoChat,
        roomColor: settings.color,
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
      backgroundColor: const Color(0xFFF4F8FC),
      body: SafeArea(
        child: Column(children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF079FE8), Color(0xFF16B9F2), Color(0xFF0789D8)],
              ),
              border: Border(bottom: BorderSide(color: Color(0xFF7DDCF8), width: .7)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF35B8), Color(0xFF078FE0)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: const [
                          BoxShadow(color: Color(0x440078C8), blurRadius: 14, offset: Offset(0, 5)),
                        ],
                      ),
                      child: const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 25),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('ALPHA', style: TextStyle(color: Colors.white, fontSize: 19, height: 1, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                          const SizedBox(height: 4),
                          Text(
                            _mainTab == 0 ? 'Topluluklara katıl, sesini duyur' : 'Canlı sohbet odalarını keşfet',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFEAF8FF), fontSize: 10.5, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
                      padding: EdgeInsets.zero,
                      tooltip: 'Bilgi',
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const AlertDialog(
                          title: Text('ALPHA odaları'),
                          content: Text('ALPHA odaları herkese açıktır. Özel odaları kendin oluşturabilir ve koltuk sayılarını yönetebilirsin.'),
                        ),
                      ),
                      icon: const Icon(Icons.help_outline_rounded, color: Colors.white70, size: 21),
                    ),
                    IconButton(
                      constraints: const BoxConstraints(minWidth: 38, minHeight: 40),
                      padding: EdgeInsets.zero,
                      tooltip: 'Eşleşme',
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PairChatHubPage())),
                      icon: const Icon(Icons.favorite_border_rounded, color: Colors.white70, size: 21),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Align(
                  alignment: Alignment.centerRight,
                  child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: firestore.collection('users').doc(ref.read(requireUserProvider).uid).snapshots(),
                    builder: (context, snapshot) {
                      final wallet = snapshot.data?.data() ?? const <String, dynamic>{};
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: const Color(0xCC087DBD),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFF83D9F7), width: .8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.circle, color: Color(0xFFFFC247), size: 9),
                            const SizedBox(width: 6),
                            const Icon(Icons.monetization_on_rounded, color: Color(0xFFFFC247), size: 17),
                            const SizedBox(width: 4),
                            Text('${wallet['goldBalance'] ?? 0}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            Container(width: 1, height: 17, margin: const EdgeInsets.symmetric(horizontal: 11), color: const Color(0xFF69C6E9)),
                            const Icon(Icons.diamond_rounded, color: Color(0xFFFF35B8), size: 17),
                            const SizedBox(width: 4),
                            Text('${wallet['crystalBalance'] ?? 0}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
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
                if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_rounded, color: Color(0xFF079FE8), size: 42), const SizedBox(height: 12), const Text('Odalar şu an yüklenemiyor', style: TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w800, fontSize: 17)), const SizedBox(height: 6), Text('Bağlantını kontrol edip tekrar dene.', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF64798B), fontSize: 13)), const SizedBox(height: 12), OutlinedButton.icon(onPressed: _ensureRooms, icon: const Icon(Icons.refresh), label: const Text('Tekrar dene'))])));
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
                final boostedRooms = rooms.where((doc) {
                  final expiry = doc.data()['boostExpiresAt'] as Timestamp?;
                  return expiry != null && expiry.toDate().isAfter(DateTime.now());
                }).toList();
                final topBoostedRoomId = boostedRooms.isEmpty ? null : boostedRooms.first.id;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                  children: [
                    if (_mainTab == 0 && _groupTab == 0) ...[
                      const _PremiumDiscoveryBanner(),
                      const SizedBox(height: 16),
                      _MiniGameStrip(apiClient: AlphaApiClient(
                        auth: const String.fromEnvironment('ALPHA_API_BASE_URL').isEmpty
                            ? null
                            : ref.read(firebaseAuthProvider),
                      )),
                      const SizedBox(height: 14),
                    ],
                    if (rooms.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 18),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _seedError == null ? Icons.graphic_eq_rounded : Icons.cloud_off_rounded,
                                color: const Color(0xFF079FE8),
                                size: 38,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _mainTab == 0 && _groupTab == 0
                                    ? (_seedError == null
                                        ? 'ALPHA Odaları hazırlanıyor…'
                                        : 'Sabit odalar sunucuda hazırlanamadı.')
                                    : 'Henüz aktif oda yok.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w800),
                              ),
                              if (_mainTab == 0 && _groupTab == 0 && _seedError != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  _seedError!,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFF64798B), fontSize: 11),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: _seeding ? null : _ensureRooms,
                                  icon: _seeding
                                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                      : const Icon(Icons.refresh_rounded),
                                  label: const Text('Sabit odaları yeniden yükle'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    for (final doc in rooms) _RoomPreviewCard(
                      id: doc.id,
                      data: doc.data(),
                      isTopBoosted: doc.id == topBoostedRoomId,
                      onJoin: () => _join(doc.id),
                    ),
                  ],
                );
              },
            ),
          ),
        ]),
      ),
      floatingActionButton: _mainTab == 0
          ? FloatingActionButton.extended(
              onPressed: _creatingQuickRoom
                  ? null
                  : (_groupTab == 0 ? _createQuickRoom : _createPrivateRoom),
              backgroundColor: const Color(0xFFFF35B8),
              foregroundColor: Colors.white,
              icon: _creatingQuickRoom
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(_groupTab == 0 ? Icons.graphic_eq_rounded : Icons.add),
              label: Text(_groupTab == 0 ? 'Hızlı oda oluştur' : 'Özel oda oluştur'),
            )
          : null,
    );
  }
}

class _PremiumDiscoveryBanner extends StatelessWidget {
  const _PremiumDiscoveryBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 176,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF10283D), Color(0xFF075A79), Color(0xFF087FA6)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Color(0xFF4AB9D1).withValues(alpha: .55)),
        boxShadow: const [BoxShadow(color: Color(0x1C073B57), blurRadius: 22, offset: Offset(0, 10))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: Stack(children: [
          Positioned(right: -24, top: -46, child: Container(
            width: 178, height: 178,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white10, width: 22)),
          )),
          Positioned(right: 22, bottom: -22, child: Icon(Icons.graphic_eq_rounded, size: 132, color: Colors.white.withValues(alpha: .10))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 18, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: Color(0x2EFFC247), borderRadius: BorderRadius.circular(20), border: Border.all(color: Color(0x8CFFD77A))),
                child: const Text('ALPHA COMMUNITY', style: TextStyle(color: Color(0xFFFFD77A), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
              ),
              const Spacer(),
              const Text('Sesini duyur.\nYeni dünyalara katıl.', style: TextStyle(color: Colors.white, fontSize: 19, height: 1.16, fontWeight: FontWeight.w900, letterSpacing: -.45)),
              const SizedBox(height: 7),
              Text('Canlı odalar, arkadaşlar ve ortak eğlence.', style: TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w500)),
            ]),
          ),
        ]),
      ),
    );
  }
}
class _RoomPreviewCard extends StatelessWidget {
  const _RoomPreviewCard({required this.id, required this.data, required this.isTopBoosted, required this.onJoin});
  final String id;
  final Map<String, dynamic> data;
  final bool isTopBoosted;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final firestore = FirebaseFirestore.instance;
    final capacity = (data['capacity'] as num?)?.toInt() ?? 4;
    final count = (data['participantCount'] as num?)?.toInt() ?? 0;
    final base = Color(int.tryParse('FF${data['roomColor'] ?? '6B35A8'}', radix: 16) ?? 0xFF6B35A8);
    final isAlpha = data['roomType'] == 'alpha' || data['isSystemRoom'] == true;
    final expiry = data['boostExpiresAt'] as Timestamp?;
    final boosted = expiry != null && expiry.toDate().isAfter(DateTime.now());
    final boostCount = (data['boostCount'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [const Color(0xFF102B43), const Color(0xFF123D58), Color.lerp(base, const Color(0xFF087FA6), .42)!],
        ),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: boosted ? const Color(0xFFFFD76A) : const Color(0xFF315B72), width: boosted ? 1.7 : 1),
        boxShadow: [BoxShadow(color: base.withValues(alpha: .22), blurRadius: 18, offset: const Offset(0, 7))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(children: [
          Positioned(right: -24, top: -38, child: Container(
            width: 150, height: 150,
            decoration: BoxDecoration(shape: BoxShape.circle, color: base.withValues(alpha: .15)),
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 15, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (boosted || isAlpha)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: boosted
                          ? const [Color(0xFFFFD76A), Color(0xFFB879F5)]
                          : const [Color(0xFFFF35B8), Color(0xFF0789D8)]),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(boosted ? Icons.auto_awesome : Icons.workspace_premium_rounded,
                          color: boosted ? const Color(0xFF8A145D) : Colors.white, size: 13),
                      const SizedBox(width: 5),
                      Text(boosted ? '${boostCount > 0 ? boostCount : 1} BOOST' : 'ALPHA ODASI',
                          style: TextStyle(color: boosted ? const Color(0xFF8A145D) : Colors.white,
                              fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
                    ]),
                  ),
                const Spacer(),
                Icon(Icons.people_alt_rounded, color: Colors.white.withValues(alpha: .75), size: 16),
                const SizedBox(width: 5),
                Text('$count/$capacity', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(width: 10),
                if (data['videoChat'] == true)
                  const Icon(Icons.videocam_rounded, color: Colors.white70, size: 17),
                if (data['isLocked'] == true)
                  const Padding(padding: EdgeInsets.only(left: 7), child: Icon(Icons.lock_rounded, color: Colors.white70, size: 16)),
              ]),
              const SizedBox(height: 10),
              Text(data['name'] as String? ?? 'Sohbet Odası',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900)),
              if ((data['description'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(data['description'] as String, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFFEAF8FF), fontSize: 11.5)),
              ],
              const SizedBox(height: 12),
              Row(children: [
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: firestore.collection('rooms').doc(id).collection('participants').limit(6).snapshots(),
                  builder: (context, snapshot) {
                    final members = snapshot.data?.docs ?? const [];
                    return Row(children: [
                      for (final member in members.take(4))
                        Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                            future: firestore.collection('users').doc(member.id).get(),
                            builder: (context, profile) {
                              final user = profile.data?.data();
                              final url = user?['profileImageUrl'] as String? ?? user?['photoUrl'] as String?;
                              return CircleAvatar(
                                radius: 16,
                                backgroundColor: const Color(0xFF087DBD),
                                backgroundImage: url == null || url.isEmpty ? null : NetworkImage(url),
                                child: url == null || url.isEmpty
                                    ? const Icon(Icons.person_rounded, color: Colors.white70, size: 16) : null,
                              );
                            },
                          ),
                        ),
                      if (members.length > 4)
                        CircleAvatar(radius: 16, backgroundColor: const Color(0xFF086DA6),
                            child: Text('+${members.length - 4}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold))),
                    ]);
                  },
                ),
                const Spacer(),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: firestore.collection('rooms').doc(id).collection('participants')
                      .where('cameraEnabled', isEqualTo: true).limit(1).snapshots(),
                  builder: (context, camera) {
                    final active = camera.data?.docs.isNotEmpty == true;
                    return Row(children: [
                      Icon(active ? Icons.videocam_rounded : Icons.mic_none_rounded,
                          color: active ? const Color(0xFFFF35B8) : const Color(0xFFEAF8FF), size: 16),
                      const SizedBox(width: 5),
                      Text(isAlpha ? '24/7 AÇIK' : (data['category'] as String? ?? 'ÖZEL ODA').toUpperCase(),
                          style: const TextStyle(color: Color(0xFFEAF8FF), fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: .4)),
                    ]);
                  },
                ),
                const SizedBox(width: 10),
                SizedBox(
                  height: 34,
                  child: FilledButton(
                    onPressed: count >= capacity || data['isLocked'] == true ? null : onJoin,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF35B8),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 17),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    child: const Text('Katıl', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _MiniGameStrip extends StatelessWidget {
  const _MiniGameStrip({required this.apiClient});
  final AlphaApiClient apiClient;

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: _MiniGameButton(
      icon: Icons.casino,
      title: 'Altın Çarkı',
      subtitle: '1 Altın · 0–3 Altın ödül',
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF087DBD),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => _WheelGameSheet(apiClient: apiClient),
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
        builder: (_) => _MinesGameSheet(apiClient: apiClient),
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
      height: 104,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: title == 'Altın Çarkı'
              ? const [Color(0xFFFFB13B), Color(0xFFE97824)]
              : const [Color(0xFF18A7B8), Color(0xFF1769A8)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: .28)),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(children: [
            Icon(icon, color: Colors.white, size: 25),
            const Spacer(),
            const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 19),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 2),
            Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 10)),
          ]),
        ],
      ),
    ),
  );
}

class _WheelGameSheet extends StatefulWidget {
  const _WheelGameSheet({required this.apiClient});
  final AlphaApiClient apiClient;

  @override
  State<_WheelGameSheet> createState() => _WheelGameSheetState();
}

class _WheelGameSheetState extends State<_WheelGameSheet> {
  bool _busy = false;
  int? _reward;
  int? _balanceAfter;
  String? _error;

  Future<void> _spin() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _reward = null; });
    try {
      final Map<String, dynamic> data;
      if (widget.apiClient.isConfigured) {
        data = await widget.apiClient.playGoldWheel();
      } else {
        final result = await FirebaseFunctions.instance.httpsCallable('playGoldWheel').call();
        data = Map<String, dynamic>.from(result.data as Map);
      }
      if (!mounted) return;
      setState(() {
        _reward = (data['rewardGold'] as num?)?.toInt() ?? 0;
        _balanceAfter = (data['balanceAfter'] as num?)?.toInt();
      });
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
      const Text('Altın Çarkı', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      const SizedBox(height: 230, width: 230, child: CustomPaint(painter: _AlphaWheelPainter())),
      const Text('Her dönüş 1 Altın. Sunucu tarafından belirlenen ödül 0–3 Altın arasındadır.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
      if (_reward != null) Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(
          _reward! > 0 ? 'Kazandın! +$_reward Altın' : 'Bu tur ödül çıkmadı.',
          textAlign: TextAlign.center,
          style: TextStyle(color: _reward! > 0 ? Colors.amber : Colors.white70, fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      if (_balanceAfter != null) Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text('Yeni Altın bakiyen: $_balanceAfter', style: const TextStyle(color: Colors.white70)),
      ),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
      const SizedBox(height: 18),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: _busy ? null : _spin,
        child: _busy ? const CircularProgressIndicator() : const Text('1 Altın ile çevir'),
      )),
    ]),
  );
}

class _MinesGameSheet extends StatefulWidget {
  const _MinesGameSheet({required this.apiClient});
  final AlphaApiClient apiClient;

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
      final data = widget.apiClient.isConfigured
          ? await widget.apiClient.startGoldMinesGame()
          : Map<String, dynamic>.from((await FirebaseFunctions.instance.httpsCallable('startGoldMinesGame').call()).data as Map);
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
      final data = widget.apiClient.isConfigured
          ? await widget.apiClient.revealGoldMinesCell(sessionId: session, index: index)
          : Map<String, dynamic>.from((await FirebaseFunctions.instance.httpsCallable('revealGoldMinesCell').call({'sessionId': session, 'index': index})).data as Map);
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
      final data = widget.apiClient.isConfigured
          ? await widget.apiClient.cashOutGoldMinesGame(session)
          : Map<String, dynamic>.from((await FirebaseFunctions.instance.httpsCallable('cashOutGoldMinesGame').call({'sessionId': session})).data as Map);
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

class _AlphaWheelPainter extends CustomPainter {
  const _AlphaWheelPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * .46;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const colors = [
      Color(0xFFFF0B62), Color(0xFF8B16E8), Color(0xFFFF7900),
      Color(0xFF176BEA), Color(0xFF9B5A16), Color(0xFFE5169A),
      Color(0xFF20D94B), Color(0xFF858585), Color(0xFF13A9D8),
    ];
    final sweep = 2 * math.pi / colors.length;
    final fill = Paint()..style = PaintingStyle.fill;
    final border = Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = const Color(0xFFE7F4FF);
    for (var i = 0; i < colors.length; i++) {
      fill.color = colors[i];
      canvas.drawArc(rect, -math.pi / 2 + i * sweep, sweep, true, fill);
      final angle = -math.pi / 2 + i * sweep;
      final labelAngle = angle + sweep / 2;
      final label = TextPainter(
        text: TextSpan(text: ['10X','7X','7X','15X','6X','9X','8X','5X','3X'][i],
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black, blurRadius: 3)])),
        textDirection: TextDirection.ltr,
      )..layout();
      final labelRadius = radius * .66;
      canvas.save();
      canvas.translate(center.dx + math.cos(labelAngle) * labelRadius, center.dy + math.sin(labelAngle) * labelRadius);
      canvas.rotate(labelAngle + math.pi / 2);
      label.paint(canvas, Offset(-label.width / 2, -label.height / 2));
      canvas.restore();
    }
    canvas.drawCircle(center, radius, border);
    canvas.drawCircle(center, radius * .18, Paint()..color = const Color(0xFFFFD83D));
    canvas.drawCircle(center, radius * .18, border);
    final pointer = Path()
      ..moveTo(center.dx, center.dy - radius - 9)
      ..lineTo(center.dx - 17, center.dy - radius - 35)
      ..lineTo(center.dx + 17, center.dy - radius - 35)
      ..close();
    canvas.drawPath(pointer, Paint()..color = const Color(0xFFFFD23F));
  }

  @override
  bool shouldRepaint(covariant _AlphaWheelPainter oldDelegate) => false;
}
