import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/view/pages/pair_chat_hub_page.dart';

const _bg = Color(0xFF071326);
const _panel = Color(0xFF111F35);
const _cyan = Color(0xFF20C8F2);
const _soft = Color(0xFFAFC2D9);

class AlphaDashboardPage extends ConsumerWidget {
  const AlphaDashboardPage({super.key, required this.onOpenRooms});

  final void Function({required int groupTab}) onOpenRooms;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(requireUserProvider).uid;
    return Scaffold(
      backgroundColor: _bg,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [_bg, Color(0xFF0B2142), _bg]),
        ),
        child: SafeArea(
          child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: ref.read(firestoreProvider).collection('users').doc(uid).snapshots(),
            builder: (context, snapshot) {
              final wallet = snapshot.data?.data() ?? const <String, dynamic>{};
              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38, height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          gradient: const LinearGradient(colors: [_cyan, Color(0xFF1764DB)]),
                        ),
                        child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 28),
                      ),
                      const SizedBox(width: 10),
                      const Text('ALPHA', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                      const Spacer(),
                      _balance(Icons.monetization_on_rounded, wallet['goldBalance'] ?? 0, const Color(0xFFFFC34D)),
                      const SizedBox(width: 8),
                      _balance(Icons.diamond_rounded, wallet['crystalBalance'] ?? 0, _cyan),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Container(
                    height: 190,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                        colors: [Color(0xFF123E80), Color(0xFF0757A9), Color(0xFF071B3B)]),
                      border: Border.all(color: const Color(0xFF2A9FE7).withValues(alpha: .55)),
                      boxShadow: [BoxShadow(color: _cyan.withValues(alpha: .12), blurRadius: 30, spreadRadius: 2)],
                    ),
                    child: Stack(
                      children: [
                        const Positioned(right: -8, top: -12, child: Icon(Icons.graphic_eq_rounded, color: Color(0x335ADFFF), size: 130)),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          const Text('Yeni insanlarla tanış,\nsohbetin tadını çıkar!', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, height: 1.25)),
                          const SizedBox(height: 17),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PairChatHubPage())),
                            icon: const Icon(Icons.arrow_forward_rounded),
                            label: const Text('Hemen Başla'),
                            style: FilledButton.styleFrom(backgroundColor: _cyan, foregroundColor: _bg, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13)),
                          ),
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(children: [
                    const Text('Keşfet', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                    const Spacer(),
                    TextButton(onPressed: () => onOpenRooms(groupTab: 0), child: const Text('Tümünü Gör', style: TextStyle(color: _cyan))),
                  ]),
                  const SizedBox(height: 8),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.35,
                    children: [
                      _ExploreTile(icon: Icons.favorite_rounded, color: const Color(0xFFFF4E91), title: 'Eşleşmeli\nSohbet',
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PairChatHubPage()))),
                      _ExploreTile(icon: Icons.headphones_rounded, color: _cyan, title: 'ALPHA\nOdalar',
                        onTap: () => onOpenRooms(groupTab: 0)),
                      _ExploreTile(icon: Icons.star_rounded, color: const Color(0xFFFFC34D), title: 'Özel\nOdalar',
                        onTap: () => onOpenRooms(groupTab: 1)),
                      _ExploreTile(icon: Icons.sports_esports_rounded, color: const Color(0xFF8C73FF), title: 'Mini\nOyunlar',
                        onTap: () => onOpenRooms(groupTab: 0)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: const LinearGradient(colors: [Color(0xFF26105D), Color(0xFF111F49), Color(0xFF071326)]),
                      border: Border.all(color: const Color(0xFF704DDB).withValues(alpha: .7)),
                    ),
                    child: Row(children: [
                      const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Plus’a Geç!', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                        SizedBox(height: 4),
                        Text('Daha fazla hak, daha fazla eğlence.', style: TextStyle(color: _soft, fontSize: 12)),
                      ])),
                      const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFFC34D), size: 62),
                    ]),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _balance(IconData icon, dynamic value, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
    decoration: BoxDecoration(color: const Color(0xFF172943), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white12)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 17),
      const SizedBox(width: 4),
      Text('$value', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
    ]),
  );
}

class _ExploreTile extends StatelessWidget {
  const _ExploreTile({required this.icon, required this.color, required this.title, required this.onTap});
  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: _panel,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withValues(alpha: .25))),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: color, size: 34),
          const SizedBox(height: 9),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, height: 1.15)),
        ]),
      ),
    ),
  );
}
