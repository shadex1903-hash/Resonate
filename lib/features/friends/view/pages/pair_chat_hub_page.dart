import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/data/pair_chat_session.dart';
import 'package:resonate/routes/route_paths.dart';

const _navy = Color(0xFF06142C);
const _cyan = Color(0xFF20C8F2);
const _muted = Color(0xFF9CB5D4);

class PairChatHubPage extends ConsumerWidget {
  const PairChatHubPage({super.key});

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    try {
      ref.read(pairChatProvider.notifier).setLanguage(Localizations.localeOf(context).languageCode);
      await ref.read(pairChatProvider.notifier).quickMatch();
      if (context.mounted) context.push(RoutePaths.pairing);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Eşleşme başlatılamadı: $error')),
        );
      }
    }
  }

  Future<void> _chooseUser(BuildContext context, WidgetRef ref) async {
    try {
      ref.read(pairChatProvider.notifier).setLanguage(Localizations.localeOf(context).languageCode);
      await ref.read(pairChatProvider.notifier).choosePartner();
      if (context.mounted) context.push(RoutePaths.pairChatUsers);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kullanıcı listesi açılamadı: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final anonymous = ref.watch(pairChatProvider.select((s) => s.isAnonymous));
    final uid = ref.watch(requireUserProvider).uid;
    return Scaffold(
      backgroundColor: _navy,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_navy, Color(0xFF082B61), Color(0xFF064CA8), _navy],
            stops: [0, .38, .76, 1],
          ),
        ),
        child: SafeArea(
          child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: ref.read(firestoreProvider).collection('users').doc(uid).snapshots(),
            builder: (context, snapshot) {
              final data = snapshot.data?.data() ?? const <String, dynamic>{};
              final usage = data['dailyUsage'] is Map
                  ? Map<String, dynamic>.from(data['dailyUsage'] as Map)
                  : const <String, dynamic>{};
              final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
              final isToday = usage['date'] == today;
              final plusExpiry = data['plusExpiresAt'];
              final plusUntil = plusExpiry is Timestamp ? plusExpiry.toDate().millisecondsSinceEpoch : 0;
              final plus = data['plusActive'] == true && plusUntil > DateTime.now().millisecondsSinceEpoch;
              final extensionLimit = plus ? 30 : 15;
              final friendLimit = plus ? 10 : 5;
              final micLimit = plus ? 30 : 15;
              int remaining(String key, int limit) =>
                  math.max(0, limit - (isToday ? (usage[key] as num?)?.toInt() ?? 0 : 0)).toInt();

              return LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 690;
                  final circleSize = math.min(constraints.maxWidth * .58, compact ? 205.0 : 248.0);
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text('Ortaya Karışık', style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800)),
                              ),
                              _walletChip(data['goldBalance'], data['crystalBalance']),
                            ],
                          ),
                          SizedBox(height: compact ? 20 : 34),
                          const Text('Yeni biriyle tanışmaya hazır mısın?', textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 9),
                          const Text('Ortadaki telefona dokun ve rastgele bir kullanıcıyla eşleş.',
                            textAlign: TextAlign.center, style: TextStyle(color: _muted, fontSize: 14, height: 1.45)),
                          SizedBox(height: compact ? 22 : 34),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Center(
                                  child: GestureDetector(
                                    onTap: () => _start(context, ref),
                                    child: Container(
                                      width: circleSize,
                                      height: circleSize,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: const RadialGradient(
                                          colors: [Color(0xFF65DFFF), Color(0xFF1599ED), Color(0xFF0750B6)],
                                          stops: [0, .58, 1],
                                        ),
                                        border: Border.all(color: const Color(0xFF8CEBFF).withValues(alpha: .65), width: 2),
                                        boxShadow: [
                                          BoxShadow(color: _cyan.withValues(alpha: .32), blurRadius: 38, spreadRadius: 8),
                                          BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 18, offset: const Offset(0, 12)),
                                        ],
                                      ),
                                      child: Center(
                                        child: Container(
                                          width: circleSize * .48,
                                          height: circleSize * .48,
                                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                                          child: const Icon(Icons.call_rounded, color: Color(0xFF249DEB), size: 64),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                width: 72,
                                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 7),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFD9E9FA).withValues(alpha: .95),
                                  borderRadius: BorderRadius.circular(25),
                                  border: Border.all(color: Colors.white.withValues(alpha: .75)),
                                ),
                                child: Column(
                                  children: [
                                    _QuotaCounter(icon: Icons.hourglass_bottom_rounded, value: remaining('extensions', extensionLimit), label: 'Süre'),
                                    const SizedBox(height: 14),
                                    _QuotaCounter(icon: Icons.person_add_alt_1_rounded, value: remaining('friendAdds', friendLimit), label: 'Arkadaş'),
                                    const SizedBox(height: 14),
                                    _QuotaCounter(icon: Icons.groups_rounded, value: remaining('micEntries', micLimit), label: 'Mikrofon'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: compact ? 12 : 18),
                          const Text('Eşleşmek için dokun', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
                            decoration: BoxDecoration(color: const Color(0xFF061B3D).withValues(alpha: .88), borderRadius: BorderRadius.circular(28), border: Border.all(color: Colors.white24)),
                            child: Row(
                              children: [
                                const Icon(Icons.visibility_off_rounded, color: _cyan),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(anonymous ? 'Anonim eşleşme açık' : 'Profilin görünecek',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                                ),
                                Switch(
                                  value: anonymous,
                                  activeColor: _cyan,
                                  onChanged: (value) => ref.read(pairChatProvider.notifier).setAnonymous(value),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _ActionPill(
                                  icon: Icons.person_search_rounded,
                                  label: 'Kullanıcı seç',
                                  onTap: () => _chooseUser(context, ref),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _ActionPill(
                                  icon: Icons.refresh_rounded,
                                  label: 'Yeniden ara',
                                  onTap: () => _start(context, ref),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _walletChip(dynamic gold, dynamic crystal) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .9), borderRadius: BorderRadius.circular(22)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.monetization_on_rounded, color: Color(0xFFFFC13D), size: 20),
      const SizedBox(width: 5),
      Text('${gold ?? 0}', style: const TextStyle(color: _navy, fontWeight: FontWeight.w800)),
      const SizedBox(width: 10),
      const Icon(Icons.diamond_rounded, color: _cyan, size: 19),
      const SizedBox(width: 4),
      Text('${crystal ?? 0}', style: const TextStyle(color: _navy, fontWeight: FontWeight.w800)),
    ]),
  );
}

class _QuotaCounter extends StatelessWidget {
  const _QuotaCounter({required this.icon, required this.value, required this.label});
  final IconData icon;
  final int value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Icon(icon, color: const Color(0xFF123B70), size: 22),
      const SizedBox(height: 3),
      Text('$value', style: const TextStyle(color: Color(0xFF092B58), fontSize: 17, fontWeight: FontWeight.w900)),
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF315477), fontSize: 9, fontWeight: FontWeight.w600)),
    ],
  );
}

class _ActionPill extends StatelessWidget {
  const _ActionPill({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    icon: Icon(icon, size: 19),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: Color(0xFF5ABBEF)),
      backgroundColor: const Color(0xFF071E43).withValues(alpha: .72),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}
