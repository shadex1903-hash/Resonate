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

const _wheelColors = <String, Color>{
  'red': Color(0xFFE94B5F), 'blue': Color(0xFF4388F5),
  'green': Color(0xFF31B982), 'yellow': Color(0xFFFFC247),
  'purple': Color(0xFF9B70E8), 'orange': Color(0xFFF28A3B),
  'white': Color(0xFFE7EDF4),
};
const _wheelNames = <String, String>{
  'red': 'Kırmızı', 'blue': 'Mavi', 'green': 'Yeşil',
  'yellow': 'Sarı', 'purple': 'Mor', 'orange': 'Turuncu', 'white': 'Beyaz',
};

class SharedRoomWheel extends ConsumerStatefulWidget {
  const SharedRoomWheel({super.key, required this.roomId});
  final String roomId;
  @override
  ConsumerState<SharedRoomWheel> createState() => _SharedRoomWheelState();
}

class _SharedRoomWheelState extends ConsumerState<SharedRoomWheel> {
  static const _chips = [1, 5, 10, 50, 100];
  int _selectedChip = 10;
  bool _busy = false;
  String? _message;
  Map<String, int> _bets = {};
  int get _total => _bets.values.fold(0, (sum, value) => sum + value);

  int? _lastLoadedRound;
  int? _settlingRound;

  void _syncRoundState(int round) {
    if (round < 1 || _lastLoadedRound == round) return;
    _lastLoadedRound = round;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final result = await AlphaApiClient(auth: ref.read(firebaseAuthProvider))
            .getSharedRoomWheelState(widget.roomId);
        final rawBets = result['bets'];
        if (!mounted) return;
        setState(() {
          _bets = rawBets is Map
              ? rawBets.map((key, value) => MapEntry(key.toString(), (value as num).toInt()))
              : <String, int>{};
          if (result['status'] == 'settled') {
            final color = result['winningColor'] as String?;
            final multiplier = result['winningMultiplier'];
            _message = color == null
                ? 'Tur tamamlandı.'
                : 'Tur sonucu: ${_wheelNames[color] ?? color} · x$multiplier';
          }
        });
      } catch (_) {
        if (mounted) _lastLoadedRound = null;
      }
    });
  }

  void _settleExpiredRound(int round) {
    if (round < 1 || _settlingRound == round) return;
    _settlingRound = round;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final result = await AlphaApiClient(auth: ref.read(firebaseAuthProvider))
            .settleSharedRoomWheel(widget.roomId);
        if (!mounted) return;
        final color = result['winningColor'] as String?;
        setState(() {
          _message = color == null
              ? 'Tur tamamlandı.'
              : 'Tur sonucu: ${_wheelNames[color] ?? color} · x${result['winningMultiplier']}';
        });
      } catch (_) {
        if (mounted) _settlingRound = null;
      }
    });
  }

  Future<void> _bet(String color) async {
    if (_busy) return;
    if (!_bets.containsKey(color) && _bets.length >= 5) {
      setState(() => _message = 'En fazla 5 farklı renge bahis koyabilirsin.');
      return;
    }
    if (_total + _selectedChip > 500) {
      setState(() => _message = 'Tur başına en fazla 500 Altın yatırabilirsin.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final result = await AlphaApiClient(auth: ref.read(firebaseAuthProvider))
          .placeSharedRoomWheelBet(roomId: widget.roomId, color: color, chip: _selectedChip,
            requestId: DateTime.now().microsecondsSinceEpoch.toString());
      if (!mounted) return;
      final rawBets = result['bets'];
      setState(() {
        if (rawBets is Map) {
          _bets = rawBets.map((key, value) => MapEntry(key.toString(), (value as num).toInt()));
        }
        _message = '${_wheelNames[color]} rengine +$_selectedChip Altın eklendi. Toplam: ${result['total']} Altın';
      });
    } catch (error) {
      if (mounted) setState(() => _message = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _chipButton(int value) {
    final selected = _selectedChip == value;
    return Expanded(child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: OutlinedButton(
        onPressed: _busy ? null : () => setState(() => _selectedChip = value),
        style: OutlinedButton.styleFrom(
          backgroundColor: selected ? const Color(0xFFFFC451) : const Color(0xFF17334B),
          foregroundColor: selected ? const Color(0xFF10263D) : Colors.white,
          side: BorderSide(color: selected ? const Color(0xFFFFC451) : const Color(0xFF42617A)),
          padding: const EdgeInsets.symmetric(vertical: 10),
        ),
        child: Text('$value', style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _roomMiniGameStream(widget.roomId),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final round = (data['round'] as num?)?.toInt() ?? 0;
        final status = data['status'] as String? ?? 'waiting';
        final endsAt = data['bettingEndsAt'] is Timestamp
            ? (data['bettingEndsAt'] as Timestamp).toDate() : null;
        final multipliers = data['multipliers'] is Map ? data['multipliers'] as Map : const <String, dynamic>{};
        final bettingOpen = status == 'betting' && endsAt != null && endsAt.isAfter(DateTime.now());
        _syncRoundState(round);
        if (status == 'betting' && endsAt != null && !endsAt.isAfter(DateTime.now())) {
          _settleExpiredRound(round);
        }
        final winningColor = data['winningColor'] as String?;
        final winningMultiplier = data['winningMultiplier'];
        return Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF10263D), Color(0xFF172E49)],
              begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF34536D)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 42, height: 42,
                decoration: const BoxDecoration(shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [Color(0xFFFFD36A), Color(0xFFEE9B28)])),
                child: const Icon(Icons.casino_rounded, color: Color(0xFF10263D))),
              const SizedBox(width: 11),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('ALTIN ÇARKI', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: .8)),
                SizedBox(height: 3),
                Text('7 renk · Ortak oda turu', style: TextStyle(color: Color(0xFFB9D2E5), fontSize: 11)),
              ])),
              Text('TUR #$round', style: const TextStyle(color: Color(0xFFFFD36A), fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 15),
            const Text('BAHİS MİKTARI · ALTIN', style: TextStyle(color: Color(0xFFB9D2E5), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .6)),
            const SizedBox(height: 7),
            Row(children: _chips.map(_chipButton).toList()),
            const SizedBox(height: 14),
            const Text('RENK SEÇ · EN FAZLA 5 RENK', style: TextStyle(color: Color(0xFFB9D2E5), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .6)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: _wheelColors.entries.map((entry) {
              final amount = _bets[entry.key] ?? 0;
              final multiplier = multipliers[entry.key];
              return SizedBox(
                width: (MediaQuery.sizeOf(context).width - 76) / 4,
                child: InkWell(
                  onTap: _busy || !bettingOpen ? null : () => _bet(entry.key),
                  borderRadius: BorderRadius.circular(13),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
                    decoration: BoxDecoration(color: entry.value.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: amount > 0 ? entry.value : entry.value.withValues(alpha: .5), width: amount > 0 ? 2 : 1)),
                    child: Column(children: [
                      Container(width: 23, height: 23, decoration: BoxDecoration(color: entry.value, shape: BoxShape.circle,
                        border: entry.key == 'white' ? Border.all(color: const Color(0xFF9BAEC0)) : null)),
                      const SizedBox(height: 5),
                      Text(_wheelNames[entry.key]!, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                      Text('$amount G', style: const TextStyle(color: Color(0xFFFFD36A), fontSize: 11, fontWeight: FontWeight.w900)),
                      if (multiplier != null) Text('x$multiplier', style: const TextStyle(color: Color(0xFF8EDDE2), fontSize: 10)),
                    ]),
                  ),
                ),
              );
            }).toList()),
            if (status == 'settled' && winningColor != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF1D604F).withValues(alpha: .35),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF48C99A)),
                ),
                child: Text(
                  'Kazanan: ${_wheelNames[winningColor] ?? winningColor} · x$winningMultiplier',
                  style: const TextStyle(color: Color(0xFF9AF0C8), fontWeight: FontWeight.w900),
                ),
              ),
            ],
            const SizedBox(height: 13),
            Row(children: [
              const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFFFFD36A), size: 17),
              const SizedBox(width: 6),
              Text('Toplam bahis: $_total / 500 Altın', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
              const Spacer(),
              Text('${_bets.length}/5 renk', style: const TextStyle(color: Color(0xFFB9D2E5), fontSize: 11)),
            ]),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: const TextStyle(color: Color(0xFFFFD36A), fontSize: 11)),
            ],
            if (!bettingOpen) ...[
              const SizedBox(height: 8),
              const Text('Bahis kabulü kapalı. Tur sonucu sunucuda kesinleşmeyi bekliyor.',
                style: TextStyle(color: Color(0xFFFFC979), fontSize: 11)),
            ],
            if (_busy) const Padding(padding: EdgeInsets.only(top: 8),
              child: LinearProgressIndicator(minHeight: 2)),
          ]),
        );
      },
    );
  }
}
