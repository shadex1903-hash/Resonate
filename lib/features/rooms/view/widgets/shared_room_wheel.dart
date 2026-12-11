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

/// A single room-scoped wheel. Every participant watches the same Firestore
/// document; the Worker is the only writer and charges the spinner atomically.
class SharedRoomWheel extends ConsumerStatefulWidget {
  const SharedRoomWheel({super.key, required this.roomId});
  final String roomId;

  @override
  ConsumerState<SharedRoomWheel> createState() => _SharedRoomWheelState();
}

class _SharedRoomWheelState extends ConsumerState<SharedRoomWheel> {
  bool _busy = false;
  String? _message;

  Future<void> _spin() async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try {
      final result = await AlphaApiClient(
        auth: ref.read(firebaseAuthProvider),
      ).spinSharedRoomWheel(widget.roomId);
      if (!mounted) return;
      setState(() {
        _message = 'Bu turda +${result['rewardGold']} Altın kazandın. '
            'Bakiye: ${result['balanceAfter']} Altın';
      });
    } catch (error) {
      if (mounted) {
        setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
      }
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
        final round = (data['round'] as num?)?.toInt() ?? 0;
        final reward = (data['rewardGold'] as num?)?.toInt();
        final roll = (data['roll'] as num?)?.toInt();
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF10263D),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF2A526B)),
          ),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFD36A), Color(0xFFEE9B28)],
                ),
              ),
              child: const Icon(Icons.casino_rounded, color: Color(0xFF10263D), size: 25),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('ODA ÇARKI', style: TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .7,
                )),
                const SizedBox(height: 3),
                Text(
                  round == 0 ? 'Herkes aynı sonucu görür · Çevirme 1 Altın'
                    : 'Son tur #$round · Son ödül: ${reward ?? 0} Altın',
                  style: const TextStyle(color: Color(0xFFB9D2E5), fontSize: 11),
                ),
                if (roll != null)
                  Text('Son çevirme kodu: $roll', style: const TextStyle(
                    color: Color(0xFF72DCE5), fontSize: 10,
                  )),
                if (_message != null)
                  Text(_message!, style: const TextStyle(color: Color(0xFFFFD36A), fontSize: 10)),
              ],
            )),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _busy ? null : _spin,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFFC451),
                foregroundColor: const Color(0xFF10263D),
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              ),
              child: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('ÇEVİR'),
            ),
          ]),
        );
      },
    );
  }
}
