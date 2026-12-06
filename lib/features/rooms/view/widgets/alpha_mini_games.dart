import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class AlphaMiniGameStrip extends StatelessWidget {
  const AlphaMiniGameStrip({super.key});

  @override
  Widget build(BuildContext context) => _MiniGameStrip();
}

Future<void> showAlphaMiniGames(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF151B25),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const SafeArea(child: Padding(padding: EdgeInsets.fromLTRB(16, 18, 16, 22), child: _MiniGameStrip())),
  );
}

class _MiniGameStrip extends StatelessWidget {
  const _MiniGameStrip();

  @override
  Widget build(BuildContext context) => Column(children: [
    Row(children: [
    Expanded(child: _MiniGameButton(
      icon: Icons.casino,
      title: 'Altın Çarkı',
      subtitle: '1 Gold · 0–3 Gold ödül',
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
      subtitle: '1 Gold · güvenli kutuları aç',
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => const _MinesGameSheet(),
      ),
    )),
    ]),
    const SizedBox(height: 10),
    Row(children: [
      Expanded(child: _MiniGameButton(
        icon: Icons.auto_awesome,
        title: 'Şans Çarkı',
        subtitle: 'Sürpriz Gold ödülleri',
        onTap: () => showModalBottomSheet<void>(
          context: context, isScrollControlled: true, backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          builder: (_) => const _LuckyWheelGameSheet(),
        ),
      )),
      const SizedBox(width: 10),
      const Expanded(child: SizedBox()),
    ]),
    Align(alignment: Alignment.centerRight, child: TextButton.icon(
      onPressed: () => _showMiniGameHistory(context),
      icon: const Icon(Icons.history, size: 17, color: Color(0xFFB9D7E8)),
      label: const Text('Oyun geçmişim', style: TextStyle(color: Color(0xFFB9D7E8))),
    )),
  ]);
}

Future<void> _showMiniGameHistory(BuildContext context) async {
  try {
    final result = await FirebaseFunctions.instance.httpsCallable('listMiniGameHistory').call();
    final data = Map<String, dynamic>.from(result.data as Map);
    final items = (data['items'] as List? ?? const []).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context, backgroundColor: Colors.white, isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Oyun geçmişim', style: TextStyle(color: Color(0xFF172F42), fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          if (items.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('Henüz oyun geçmişin yok.', style: TextStyle(color: Color(0xFF607A8B))))),
          if (items.isNotEmpty) SizedBox(height: 420, child: ListView.separated(
            shrinkWrap: true, itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = items[index];
              final wheel = item['game'] == 'wheel';
              final entry = (item['entryGold'] as num?)?.toInt() ?? 0;
              final reward = (item['rewardGold'] as num?)?.toInt() ?? 0;
              final status = (item['status'] ?? 'completed').toString();
              final net = wheel ? reward - entry : status == 'cashed_out' ? reward - 1 : -entry;
              final timestamp = (item['createdAt'] as num?)?.toInt() ?? 0;
              final date = timestamp > 0 ? DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal() : null;
              return ListTile(
                leading: CircleAvatar(backgroundColor: const Color(0xFFEAF5FA), child: Icon(wheel ? Icons.casino : Icons.grid_view_rounded, color: const Color(0xFF087DB5))),
                title: Text(item['game'] == 'lucky_wheel' ? 'Şans Çarkı' : wheel ? 'Altın Çarkı' : 'Mayın Tarlası', style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w700)),
                subtitle: Text('${date == null ? 'Tarih yok' : '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}'} · ${status}', style: const TextStyle(color: Color(0xFF607A8B), fontSize: 12)),
                trailing: Text('${net >= 0 ? '+' : ''}$net Gold', style: TextStyle(color: net >= 0 ? const Color(0xFF16865B) : const Color(0xFFC62828), fontWeight: FontWeight.w900)),
              );
            },
          )),
        ]),
      )),
    );
  } catch (error) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Oyun geçmişi alınamadı: $error')));
  }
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
  int _spins = 0;

  Future<void> _spin() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _reward = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('playGoldWheel').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() { _reward = (data['rewardGold'] as num?)?.toInt() ?? 0; _spins++; });
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyGameError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 22, 22, MediaQuery.of(context).viewInsets.bottom + 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const _GameSheetHeader(title: 'Altın Çarkı', subtitle: 'Gold kazanma şansını dene. Her tur sunucuda güvenli şekilde hesaplanır.'),
        const SizedBox(height: 18),
        TweenAnimationBuilder<double>(
          key: ValueKey(_spins),
          tween: Tween(begin: 0, end: _spins == 0 ? 0 : (2 * 3.141592653589793 * 5) + ((_reward ?? 0) * 0.55)),
          duration: const Duration(milliseconds: 1800),
          curve: Curves.easeOutCubic,
          builder: (context, angle, child) => Transform.rotate(angle: angle, child: child),
          child: Container(
            width: 190, height: 190,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: const SweepGradient(colors: [Color(0xFFFFD54F), Color(0xFFFF8F00), Color(0xFF42A5F5), Color(0xFF26A69A), Color(0xFFFFD54F)]), border: Border.all(color: const Color(0xFF9A6500), width: 5), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 7))]),
            child: const Center(child: Icon(Icons.stars_rounded, color: Colors.white, size: 82)),
          ),
        ),
        const SizedBox(height: 12),
        const Text('0 · 1 · 2 · 3 GOLD', style: TextStyle(color: Color(0xFF8B5A00), fontWeight: FontWeight.w900, letterSpacing: 1.2)),
        if (_reward != null) Container(
          margin: const EdgeInsets.only(top: 16),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          decoration: BoxDecoration(color: const Color(0xFFFFF5D6), borderRadius: BorderRadius.circular(16)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.workspace_premium, color: Color(0xFFFFA000), size: 30),
            const SizedBox(width: 9),
            Text(_reward == 0 ? 'Bu turda ödül yok' : '$_reward Gold kazandın!', style: const TextStyle(color: Color(0xFF754900), fontSize: 18, fontWeight: FontWeight.w900)),
          ]),
        ),
        if (_error != null) _GameError(message: _error!),
        const SizedBox(height: 18),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _busy ? null : _spin,
          icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.casino),
          label: Text(_busy ? 'Çark dönüyor...' : '1 Gold ile çevir'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF087DB5), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 15)),
        )),
        const SizedBox(height: 8),
        const Text('Ödül oranları ve bakiye değişimi sunucu tarafından belirlenir.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF607A8B), fontSize: 12)),
      ]),
    ),
  );
}


class _LuckyWheelGameSheet extends StatefulWidget {
  const _LuckyWheelGameSheet();

  @override
  State<_LuckyWheelGameSheet> createState() => _LuckyWheelGameSheetState();
}

class _LuckyWheelGameSheetState extends State<_LuckyWheelGameSheet> {
  bool _busy = false;
  int _spins = 0;
  int? _reward;
  String? _error;

  Future<void> _spin() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _reward = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('playLuckyWheel').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() { _reward = (data['rewardGold'] as num?)?.toInt() ?? 0; _spins++; });
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyGameError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(22, 22, 22, MediaQuery.of(context).viewInsets.bottom + 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const _GameSheetHeader(title: 'Şans Çarkı', subtitle: 'Sürpriz Gold ödülünü dene. Sonuç ve bakiye sunucuda hesaplanır.'),
        const SizedBox(height: 18),
        TweenAnimationBuilder<double>(
          key: ValueKey(_spins),
          tween: Tween(begin: 0, end: _spins == 0 ? 0 : (2 * 3.141592653589793 * 6) + ((_reward ?? 0) * .42)),
          duration: const Duration(milliseconds: 1900),
          curve: Curves.easeOutCubic,
          builder: (context, angle, child) => Transform.rotate(angle: angle, child: child),
          child: Container(
            width: 190, height: 190,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const SweepGradient(colors: [Color(0xFF7C4DFF), Color(0xFF26A69A), Color(0xFFFFCA28), Color(0xFFEF5350), Color(0xFF7C4DFF)]),
              border: Border.all(color: const Color(0xFF4527A0), width: 5),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 7))],
            ),
            child: const Center(child: Icon(Icons.auto_awesome, color: Colors.white, size: 78)),
          ),
        ),
        const SizedBox(height: 12),
        const Text('0 · 1 · 2 · 3 · 5 GOLD', style: TextStyle(color: Color(0xFF5E35B1), fontWeight: FontWeight.w900, letterSpacing: 1.2)),
        if (_reward != null) Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text(_reward == 0 ? 'Bu turda ödül yok' : '$_reward Gold kazandın!',
            style: const TextStyle(color: Color(0xFF5E35B1), fontSize: 20, fontWeight: FontWeight.w900)),
        ),
        if (_error != null) _GameError(message: _error!),
        const SizedBox(height: 18),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: _busy ? null : _spin,
          icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.auto_awesome),
          label: Text(_busy ? 'Çark dönüyor...' : '1 Gold ile çevir'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF673AB7), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 15)),
        )),
      ]),
    ),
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
  final Set<int> _mines = {};
  bool _busy = false;
  bool _lost = false;
  bool _finished = false;
  int _reward = 0;
  int _cashOutValue = 0;
  String? _error;

  Future<void> _start() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await FirebaseFunctions.instance.httpsCallable('startGoldMinesGame').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _sessionId = data['sessionId'] as String;
        _opened.clear(); _mines.clear(); _lost = false; _finished = false;
        _reward = 0; _cashOutValue = 0;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyGameError(error));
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
        _cashOutValue = (data['cashOutGold'] as num?)?.toInt() ?? 0;
        if (_lost) {
          _mines.addAll((data['mineIndexes'] as List? ?? const []).whereType<num>().map((v) => v.toInt()));
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyGameError(error));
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
      setState(() { _reward = (data['rewardGold'] as num?)?.toInt() ?? 0; _cashOutValue = _reward; _finished = true; });
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyGameError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeCount = _opened.length - (_lost ? 1 : 0);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(22, 22, 22, MediaQuery.of(context).viewInsets.bottom + 28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const _GameSheetHeader(title: 'Mayın Tarlası', subtitle: 'Güvenli hücreleri aç, çarpanın yükselsin. Mayına basmadan önce kazancını tahsil et.'),
          const SizedBox(height: 14),
          if (_sessionId == null)
            const _MinesRulesCard()
          else ...[
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _GameStat(label: 'Güvenli hücre', value: '$safeCount/7'),
              _GameStat(label: 'Tahsil edilebilir', value: '$_cashOutValue Gold'),
              _GameStat(label: 'Mayın', value: '2'),
            ]),
            const SizedBox(height: 14),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 10, mainAxisSpacing: 10),
              itemCount: 9,
              itemBuilder: (context, index) {
                final opened = _opened.contains(index);
                final revealedMine = _lost && _mines.contains(index);
                final color = revealedMine ? const Color(0xFFC62828) : opened ? const Color(0xFF16865B) : const Color(0xFF155A91);
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: color.withValues(alpha: .22), blurRadius: 7, offset: const Offset(0, 3))]),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: opened || _busy || _lost || _finished ? null : () => _reveal(index),
                      child: Center(child: Icon(
                        revealedMine ? Icons.warning_rounded : opened ? Icons.diamond_rounded : Icons.question_mark_rounded,
                        color: Colors.white, size: 30,
                      )),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Text(_lost ? 'Mayına bastın. Bu turun giriş bedeli kaybedildi.' : _finished ? 'Tahsil edildi: $_reward Gold' : 'Güvenli hücre: $safeCount · Bir sonraki tahsilat: $_cashOutValue Gold',
              textAlign: TextAlign.center,
              style: TextStyle(color: _lost ? const Color(0xFFB71C1C) : const Color(0xFF176B50), fontWeight: FontWeight.w800)),
            if (!_lost && !_finished)
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: _busy || safeCount == 0 ? null : _cashOut,
                icon: const Icon(Icons.account_balance_wallet_outlined),
                label: const Text('Kazancı tahsil et'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF087D59), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
              )),
            if (_lost || _finished)
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: _busy ? null : _start,
                icon: const Icon(Icons.refresh),
                label: const Text('Yeni oyun başlat · 1 Gold'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF087DB5), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14)),
              )),
          ],
          if (_error != null) _GameError(message: _error!),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: CircularProgressIndicator()),
          const SizedBox(height: 8),
          const Text('Mayın yerleri ve ödül tutarı güvenlik için sunucuda saklanır.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF607A8B), fontSize: 12)),
        ]),
      ),
    );
  }
}

class _GameSheetHeader extends StatelessWidget {
  const _GameSheetHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Column(children: [
    Container(width: 42, height: 5, decoration: BoxDecoration(color: const Color(0xFFD7EAF2), borderRadius: BorderRadius.circular(9))),
    const SizedBox(height: 18),
    Text(title, style: const TextStyle(color: Color(0xFF172F42), fontSize: 23, fontWeight: FontWeight.w900)),
    const SizedBox(height: 6),
    Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF607A8B), fontSize: 13)),
  ]);
}

class _MinesRulesCard extends StatelessWidget {
  const _MinesRulesCard();
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity, padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: const Color(0xFFF0F7FA), borderRadius: BorderRadius.circular(16)),
    child: const Column(children: [
      Icon(Icons.grid_view_rounded, color: Color(0xFF087DB5), size: 42),
      SizedBox(height: 8),
      Text('9 hücre · 2 mayın', style: TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w900, fontSize: 17)),
      SizedBox(height: 5),
      Text('Her oyun 1 Gold. Güvenli hücre açtıkça tahsil edilebilir ödül artar. Mayına basarsan tur sona erer.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF607A8B))),
    ]),
  );
}

class _GameStat extends StatelessWidget {
  const _GameStat({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Column(children: [
    Text(label, style: const TextStyle(color: Color(0xFF607A8B), fontSize: 11)),
    const SizedBox(height: 3),
    Text(value, style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w900)),
  ]);
}

class _GameError extends StatelessWidget {
  const _GameError({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity, margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: const Color(0xFFFFEBEE), borderRadius: BorderRadius.circular(12)),
    child: Text(message, style: const TextStyle(color: Color(0xFFB71C1C), fontSize: 12)),
  );
}

String _friendlyGameError(Object error) {
  final value = error.toString();
  if (value.contains('failed-precondition')) return 'Yeterli Gold yok veya oyun oturumu artık geçerli değil.';
  if (value.contains('unauthenticated')) return 'Oynamak için hesabına giriş yapmalısın.';
  return value.replaceFirst('FirebaseFunctionsException: ', '');
}
