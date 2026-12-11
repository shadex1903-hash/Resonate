import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';

Stream<DocumentSnapshot<Map<String, dynamic>>>? _spaceGameStream(String roomId) {
  try {
    return FirebaseFirestore.instance.collection('spaceGames').doc(roomId).snapshots();
  } on FirebaseException {
    return null;
  }
}

Stream<QuerySnapshot<Map<String, dynamic>>>? _spaceGamePlayersStream(String roomId) {
  try {
    return FirebaseFirestore.instance.collection('spaceGames').doc(roomId)
        .collection('players').snapshots();
  } on FirebaseException {
    return null;
  }
}

class SpaceGameEntry extends ConsumerWidget {
  const SpaceGameEntry({super.key, required this.roomId, required this.roomName});
  final String roomId;
  final String roomName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _spaceGameStream(roomId),
      builder: (context, snapshot) {
        final game = snapshot.data?.data() ?? const <String, dynamic>{};
        final status = game['status'] as String? ?? 'waiting';
        final count = (game['playerCount'] as num?)?.toInt() ?? 0;
        return Material(
          color: const Color(0xFF10263D),
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => showModalBottomSheet<void>(
              context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
              builder: (_) => _SpaceGameSheet(roomId: roomId, roomName: roomName),
            ),
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Row(children: [
                Container(width: 48, height: 48,
                  decoration: BoxDecoration(gradient: const LinearGradient(
                    colors: [Color(0xFF16B8C8), Color(0xFF2864A8)]),
                    borderRadius: BorderRadius.circular(15)),
                  child: const Icon(Icons.rocket_launch_rounded, color: Colors.white, size: 26)),
                const SizedBox(width: 13),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('UZAY VAMPİR KÖYLÜ',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .6)),
                  const SizedBox(height: 4),
                  Text(status == 'playing' ? 'Maç devam ediyor · $count oyuncu' :
                    status == 'finished' ? 'Maç tamamlandı · Yeniden başlatılabilir' :
                    '4–12 oyuncu · Gizli roller · Gemi görevleri',
                    style: const TextStyle(color: Color(0xFFB9D2E5), fontSize: 11)),
                ])),
                const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF48D8E8), size: 34),
              ]),
            ),
          ),
        );
      },
    );
  }
}

class _SpaceGameSheet extends ConsumerStatefulWidget {
  const _SpaceGameSheet({required this.roomId, required this.roomName});
  final String roomId;
  final String roomName;
  @override
  ConsumerState<_SpaceGameSheet> createState() => _SpaceGameSheetState();
}

class _SpaceGameSheetState extends ConsumerState<_SpaceGameSheet> {
  bool _busy = false;
  String? _role;
  String? _message;
  List<String> _tasks = const [];

  AlphaApiClient _api() => AlphaApiClient(auth: ref.read(firebaseAuthProvider));

  Future<void> _act(Future<Map<String, dynamic>> Function() action) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      var result = await action();
      if (result['role'] is String && result['taskIds'] == null) {
        result = await _api().getSpaceGameRole(widget.roomId);
      }
      if (!mounted) return;
      setState(() {
        if (result['role'] is String) _role = result['role'] as String;
        if (result['taskIds'] is List) _tasks = (result['taskIds'] as List).whereType<String>().toList();
        final winner = result['winner'];
        _message = winner == 'crew' ? 'Mürettebat kazandı!' :
          winner == 'vampires' ? 'Vampirler kazandı!' :
          result['waitingForVotes'] == true ? 'Oylar bekleniyor.' :
          result['waitingForOtherRoles'] == true ? 'Diğer oyuncuların hamleleri bekleniyor.' :
          result['waitingForVotes'] == false && result['votes'] != null ? 'Oyun sonucu hesaplandı.' :
          'İşlem tamamlandı.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadRole() async {
    await _act(() => _api().getSpaceGameRole(widget.roomId));
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(firebaseAuthProvider).currentUser;
    final uid = user?.uid ?? '';
    return Container(
      height: MediaQuery.of(context).size.height * .86,
      decoration: const BoxDecoration(color: Color(0xFFF4F8FC),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      child: SafeArea(child: Column(children: [
        const SizedBox(height: 10),
        Container(width: 42, height: 4, decoration: BoxDecoration(
          color: const Color(0xFFB9C7D4), borderRadius: BorderRadius.circular(5))),
        Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Row(children: [
            const Icon(Icons.rocket_launch_rounded, color: Color(0xFF087E9B), size: 28),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('UZAY VAMPİR KÖYLÜ', style: TextStyle(color: Color(0xFF10263D),
                fontSize: 17, fontWeight: FontWeight.w900)),
              Text(widget.roomName, style: const TextStyle(color: Color(0xFF718497), fontSize: 12)),
            ])),
            IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
          ])),
        Expanded(child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: _spaceGameStream(widget.roomId),
          builder: (context, gameSnapshot) {
            final game = gameSnapshot.data?.data() ?? const <String, dynamic>{};
            final status = game['status'] as String? ?? 'waiting';
            final phase = game['phase'] as String? ?? 'waiting';
            final players = (game['playerUids'] as List?)?.whereType<String>().toList() ?? const <String>[];
            final playerStream = _spaceGamePlayersStream(widget.roomId);
            return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: playerStream,
              builder: (context, playerSnapshot) {
                final docs = playerSnapshot.data?.docs ?? const [];
                final labels = {for (final doc in docs) doc.id:
                  (doc.data()['displayName'] as String? ?? 'Oyuncu')};
                return ListView(padding: const EdgeInsets.fromLTRB(18, 4, 18, 24), children: [
                  _panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const Expanded(child: Text('GEMİ DURUMU', style: TextStyle(
                          color: Color(0xFF718497), fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1))),
                        _pill(status == 'playing' ? 'MAÇTA' : status == 'finished' ? 'BİTTİ' : 'LOBİ',
                          status == 'playing' ? const Color(0xFF0A9A8A) : const Color(0xFF1976A8)),
                      ]),
                      const SizedBox(height: 12),
                      Text(status == 'playing' ? 'Görev aşaması · Tur ${game['round'] ?? 1}' :
                        status == 'finished' ? 'Oyun sona erdi' : 'Mürettebatını bekliyor',
                        style: const TextStyle(color: Color(0xFF10263D), fontSize: 19, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 5),
                      Text('${players.length}/12 oyuncu · En az 4 oyuncu ile başlar',
                        style: const TextStyle(color: Color(0xFF718497), fontSize: 12)),
                      const SizedBox(height: 12),
                      Wrap(spacing: 7, runSpacing: 7, children: [
                        for (final id in players)
                          Chip(avatar: const Icon(Icons.person, size: 16), label: Text(labels[id] ?? 'Oyuncu'),
                            visualDensity: VisualDensity.compact, backgroundColor: const Color(0xFFE8F1F7)),
                      ]),
                      if (status == 'waiting' && !players.contains(uid))
                        _actionButton('Oyuna katıl', Icons.login_rounded,
                          () => _act(() => _api().joinSpaceGame(widget.roomId))),
                      if (status == 'waiting' && players.contains(uid))
                        const Padding(padding: EdgeInsets.only(top: 10), child: Text('Lobiye katıldın. Maçın başlamasını bekle.', style: TextStyle(color: Color(0xFF0A8C84), fontWeight: FontWeight.w700))),
                      if (status == 'waiting')
                        _actionButton('Maçı başlat', Icons.rocket_launch_rounded,
                          () => _act(() => _api().startSpaceGame(widget.roomId))),
                      if (status == 'playing' && _role == null)
                        _actionButton('Gizli rolümü göster', Icons.visibility_rounded, _loadRole),
                    ]),
                  ),
                  if (_role != null) ...[
                    const SizedBox(height: 12),
                    _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_role == 'vampire' ? 'VAMPİR' : 'MÜRETTEBAT',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900,
                          color: _role == 'vampire' ? const Color(0xFFB52D55) : const Color(0xFF087E9B))),
                      const SizedBox(height: 4),
                      Text(_role == 'vampire' ? 'Görevleri sabote et ve kimliğini gizli tut.' :
                        'Gemi görevlerini tamamla ve vampirleri bul.',
                        style: const TextStyle(color: Color(0xFF526B80))),
                    ])),
                  ],
                  if (status == 'playing' && _role == 'crew' && phase == 'tasks') ...[
                    const SizedBox(height: 12),
                    _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('GEMİ GÖREVLERİ', style: TextStyle(color: Color(0xFF10263D),
                        fontWeight: FontWeight.w900, letterSpacing: .5)),
                      const SizedBox(height: 8),
                      for (final task in _tasks)
                        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.task_alt, color: Color(0xFF0B9B91)),
                          title: Text(_taskName(task), style: const TextStyle(color: Color(0xFF233E54))),
                          trailing: const Icon(Icons.arrow_forward_ios, size: 15),
                          onTap: _busy ? null : () => _act(() => _api().completeSpaceTask(roomId: widget.roomId, taskId: task))),
                    ])),
                  ],
                  if (status == 'playing' && _role == 'vampire' && phase == 'tasks') ...[
                    const SizedBox(height: 12),
                    _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('HEDEF SEÇ', style: TextStyle(color: Color(0xFFB52D55), fontWeight: FontWeight.w900)),
                      for (final doc in docs.where((d) => d.id != uid && d.data()['alive'] == true))
                        ListTile(contentPadding: EdgeInsets.zero, title: Text(labels[doc.id] ?? 'Oyuncu'),
                          trailing: const Icon(Icons.visibility_off_rounded),
                          onTap: _busy ? null : () => _act(() => _api().eliminateSpacePlayer(roomId: widget.roomId, targetUid: doc.id))),
                    ])),
                  ],
                  if (status == 'playing' && _role == 'crew' && (game['sabotage'] as String? ?? '').isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _panel(child: _actionButton('Sabotajı onar', Icons.build_circle_rounded,
                      () => _act(() => _api().repairSpaceSabotage(widget.roomId)))),
                  ],
                  if (status == 'playing' && docs.any((d) => d.data()['alive'] == false)) ...[
                    const SizedBox(height: 12),
                    _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('BULUNAN CESETLER', style: TextStyle(color: Color(0xFF10263D), fontWeight: FontWeight.w900)),
                      for (final doc in docs.where((d) => d.data()['alive'] == false))
                        _actionButton('${labels[doc.id] ?? 'Oyuncu'} · Cesedi bildir', Icons.report_rounded,
                          () => _act(() => _api().reportSpaceBody(roomId: widget.roomId, targetUid: doc.id))),
                    ])),
                  ],
                  if (status == 'playing' && _role == 'vampire' && phase == 'tasks') ...[
                    const SizedBox(height: 12),
                    _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('SABOTAJ', style: TextStyle(color: Color(0xFFB52D55), fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      for (final entry in const {'oxygen':'Oksijen sistemi','reactor':'Reaktör','communications':'Haberleşme'}.entries)
                        _actionButton(entry.value, Icons.warning_amber_rounded,
                          () => _act(() => _api().sabotageSpaceSystem(roomId: widget.roomId, system: entry.key))),
                    ])),
                  ],
                  if (status == 'playing') ...[
                    const SizedBox(height: 12),
                    _panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('TOPLANTI', style: TextStyle(color: Color(0xFF10263D), fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      _actionButton('Acil toplantı çağır', Icons.campaign_rounded,
                        () => _act(() => _api().callSpaceMeeting(widget.roomId))),
                      if (phase == 'meeting') ...[
                        const Text('Şüpheli oyuncuyu seç', style: TextStyle(color: Color(0xFF526B80))),
                        for (final id in players.where((id) => id != uid))
                          ListTile(contentPadding: EdgeInsets.zero, title: Text(labels[id] ?? 'Oyuncu'),
                            trailing: const Icon(Icons.how_to_vote_rounded),
                            onTap: _busy ? null : () => _act(() => _api().voteSpacePlayer(roomId: widget.roomId, targetUid: id))),
                        _actionButton('Kimseyi eleme', Icons.skip_next_rounded,
                          () => _act(() => _api().voteSpacePlayer(roomId: widget.roomId, targetUid: 'skip'))),
                      ],
                    ])),
                  ],
                  if (status == 'finished')
                    _actionButton('Yeni maç başlat', Icons.refresh_rounded,
                      () => _act(() => _api().resetSpaceGame(widget.roomId))),
                  if (_message != null) Padding(padding: const EdgeInsets.only(top: 12),
                    child: Text(_message!, style: const TextStyle(color: Color(0xFF087E9B), fontWeight: FontWeight.w700))),
                  if (_busy) const Padding(padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator())),
                ]);
              },
            );
          },
        )),
      ])),
    );
  }

  String _taskName(String id) => switch (id) {
    'engine_fuel' => 'Motor yakıtını doldur',
    'navigation' => 'Navigasyonu kalibre et',
    'shield_calibration' => 'Kalkanları ayarla',
    'oxygen_filter' => 'Oksijen filtresini temizle',
    'reactor_alignment' => 'Reaktörü hizala',
    'comms_repair' => 'İletişimi onar',
    _ => id,
  };

  Widget _panel({required Widget child}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFE1EAF1))),
    child: child,
  );

  Widget _pill(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900)),
  );

  Widget _actionButton(String text, IconData icon, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(top: 9),
    child: SizedBox(width: double.infinity, child: FilledButton.icon(
      onPressed: _busy ? null : onPressed, icon: Icon(icon), label: Text(text),
      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF087E9B),
        foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
    )),
  );
}
