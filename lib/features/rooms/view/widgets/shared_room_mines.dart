import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/rooms/data/alpha_api_client.dart';

Stream<DocumentSnapshot<Map<String, dynamic>>>? _roomMiniGameStream(String roomId) {
  try {
    return FirebaseFirestore.instance.collection('roomMiniGames').doc(roomId).snapshots();
  } on FirebaseException {
    return null;
  }
}

String? _currentFirebaseUid(WidgetRef ref) {
  try {
    return ref.read(firebaseAuthProvider).currentUser?.uid;
  } on FirebaseException {
    return null;
  }
}

/// One authoritative 3x3 mine board per voice room. Everyone watches the
/// same public state; hidden mine positions are only held by the Worker.
class SharedRoomMines extends ConsumerStatefulWidget {
  const SharedRoomMines({super.key, required this.roomId});
  final String roomId;

  @override
  ConsumerState<SharedRoomMines> createState() => _SharedRoomMinesState();
}

class _SharedRoomMinesState extends ConsumerState<SharedRoomMines> {
  bool _busy = false;
  String? _message;
  Timer? _resolveTimer;
  DateTime? _scheduledDeadline;

  void _scheduleResolution(bool active, DateTime? deadline) {
    if (!active || deadline == null) {
      _resolveTimer?.cancel();
      _resolveTimer = null;
      _scheduledDeadline = null;
      return;
    }
    if (_scheduledDeadline == deadline) return;
    _resolveTimer?.cancel();
    _scheduledDeadline = deadline;
    final delay = deadline.difference(DateTime.now());
    _resolveTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      if (!mounted) return;
      _run((api) => api.resolveSharedRoomMines(widget.roomId));
    });
  }

  @override
  void dispose() {
    _resolveTimer?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<Map<String, dynamic>> Function(AlphaApiClient api) action) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final api = AlphaApiClient(auth: ref.read(firebaseAuthProvider));
      final result = await action(api);
      if (!mounted) return;
      if (result['rewardGold'] != null) {
        setState(() => _message = '+${result['rewardGold']} Altın kazandın.');
      } else if (result['mine'] == true) {
        setState(() => _message = 'Mayın bulundu! Oda turu sona erdi.');
      } else if (result['safeCount'] != null) {
        final randomPick = result['noVotes'] == true;
        setState(() => _message = randomPick
            ? 'Oy kullanılmadı; sistem rastgele bir kutu açtı.'
            : 'En çok oy alan kutu açıldı. Güvenli hücre: ${result['safeCount']}');
      } else if (result['accepted'] == true) {
        setState(() => _message = 'Oyun kaydedildi. Oylama bitince kutu açılacak.');
      } else {
        setState(() => _message = 'Oda mayın turu başlatıldı.');
      }
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _roomMiniGameStream(widget.roomId),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final isMines = data['game'] == 'mines';
        final active = isMines && data['status'] == 'active';
        final lost = isMines && data['status'] == 'lost';
        final round = (data['round'] as num?)?.toInt() ?? 0;
        final safeCount = (data['safeCount'] as num?)?.toInt() ?? 0;
        final revealed = (data['revealed'] as List<dynamic>? ?? const [])
            .whereType<num>().map((value) => value.toInt()).toSet();
        final mineHit = data['mineHit'] == true;
        final lastIndex = (data['lastIndex'] as num?)?.toInt();
        final ownerUid = data['ownerUid'] as String?;
        final myUid = _currentFirebaseUid(ref);
        final isRoundOwner = ownerUid != null && ownerUid == myUid;
        final rawDeadline = data['votingEndsAt'];
        final voteDeadline = rawDeadline is Timestamp ? rawDeadline.toDate() : null;
        _scheduleResolution(active, voteDeadline);
        final votingOpen = active && voteDeadline != null && DateTime.now().isBefore(voteDeadline);
        final voteCounts = (data['voteCounts'] as List<dynamic>? ?? const [])
            .whereType<num>().map((value) => value.toInt()).toList();
        final hasVoted = (data['voterUids'] as List<dynamic>? ?? const []).contains(myUid);
        final canCashOut = active && isRoundOwner && safeCount > 0;
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF10263D),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF2A526B)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 42, height: 42,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [Color(0xFF55D6C2), Color(0xFF168E9B)]),
                ),
                child: const Icon(Icons.grid_view_rounded, color: Color(0xFF10263D), size: 24),
              ),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ODA MAYIN TARLASI', style: TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .5,
                )),
                Text(
                  !isMines || (!active && !lost)
                    ? 'Herkes aynı 3×3 tahtada oynar · Başlatma 1 Altın'
                    : 'Tur #$round · Güvenli hücre: $safeCount · Herkes 5 sn oy verir',
                  style: const TextStyle(color: Color(0xFFB9D2E5), fontSize: 11),
                ),
              ])),
              if (!active)
                FilledButton(
                  onPressed: _busy ? null : () => _run((api) => api.startSharedRoomMines(widget.roomId)),
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF55D6C2), foregroundColor: const Color(0xFF10263D)),
                  child: _busy
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('BAŞLAT · 1 ALTIN'),
                ),
            ]),
            if (active || lost) ...[
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: 9,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: 1.55,
                ),
                itemBuilder: (context, index) {
                  final opened = revealed.contains(index);
                  final votes = index < voteCounts.length ? voteCounts[index] : 0;
                  return FilledButton(
                    onPressed: _busy || !active || !votingOpen || hasVoted || opened
                      ? null
                      : () => _run((api) => api.voteSharedRoomMine(roomId: widget.roomId, index: index)),
                    style: FilledButton.styleFrom(
                      backgroundColor: opened
                        ? (mineHit && lastIndex == index ? const Color(0xFF8B3444) : const Color(0xFF1C806F))
                        : const Color(0xFF24435D),
                      disabledBackgroundColor: opened
                        ? (mineHit && lastIndex == index ? const Color(0xFF8B3444) : const Color(0xFF1C806F))
                        : const Color(0xFF24435D),
                      foregroundColor: Colors.white,
                    ),
                    child: opened
                      ? Icon(mineHit && lastIndex == index ? Icons.close_rounded : Icons.check_rounded)
                      : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Icon(Icons.how_to_vote_rounded, size: 18),
                          const SizedBox(height: 2),
                          Text('$votes oy', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                        ]),
                  );
                },
              ),
              if (active)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    hasVoted
                      ? 'Oyunuz kaydedildi. Süre bitince en çok oy alan kutu açılacak.'
                      : votingOpen
                        ? 'Bir kutuya dokunarak oy ver. Her katılımcının bir oy hakkı var.'
                        : 'Oy süresi doldu. Kutu otomatik açılıyor…',
                    style: const TextStyle(color: Color(0xFFB9D2E5), fontSize: 11),
                  ),
                ),
              if (canCashOut) ...[
                const SizedBox(height: 10),
                SizedBox(width: double.infinity, child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _run((api) => api.cashOutSharedRoomMines(widget.roomId)),
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('ÖDÜLÜ AL VE TURU BİTİR'),
                  style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFFD36A), side: const BorderSide(color: Color(0xFFFFD36A))),
                )),
              ],
            ],
            if (lost) const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Mayın bulundu. Oda turu sona erdi.', style: TextStyle(color: Color(0xFFFF9A9A), fontSize: 11)),
            ),
            if (_message != null) Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(_message!, style: const TextStyle(color: Color(0xFFFFD36A), fontSize: 11)),
            ),
          ]),
        );
      },
    );
  }
}
