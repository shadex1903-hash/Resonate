import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/auth/data/current_user.dart';

class AvatarMarketItem {
  const AvatarMarketItem(this.id, this.title, this.imageUrl, {this.gold = 0, this.crystal = 0, this.plus = false, this.free = false});
  final String id, title, imageUrl;
  final int gold, crystal;
  final bool plus, free;
}

const _marketItems = <AvatarMarketItem>[
  AvatarMarketItem('alpha_neon', 'Neon', 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85', free: true),
  AvatarMarketItem('alpha_queen', 'Kraliçe', 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=600&auto=format&fit=crop&q=85', crystal: 10000),
  AvatarMarketItem('alpha_flame', 'Ateş', 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=600&auto=format&fit=crop&q=85', crystal: 10000),
  AvatarMarketItem('alpha_style', 'Stil', 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=600&auto=format&fit=crop&q=85', gold: 100),
  AvatarMarketItem('alpha_ice', 'Buz', 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85', crystal: 20000),
  AvatarMarketItem('alpha_mystic', 'Mistik', 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=600&auto=format&fit=crop&q=85', plus: true),
  AvatarMarketItem('alpha_skull', 'Alev', 'https://images.unsplash.com/photo-1517841905240-472988babdf9?w=600&auto=format&fit=crop&q=85', crystal: 20000),
  AvatarMarketItem('alpha_glam', 'Glam', 'https://images.unsplash.com/photo-1529139574466-a303027c1d8b?w=600&auto=format&fit=crop&q=85', gold: 100),
  AvatarMarketItem('alpha_red', 'Kırmızı', 'https://images.unsplash.com/photo-1531123897727-8f129e1688ce?w=600&auto=format&fit=crop&q=85', gold: 50),
  AvatarMarketItem('alpha_dark', 'Gece', 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85', gold: 50),
  AvatarMarketItem('alpha_pink', 'Pembe', 'https://images.unsplash.com/photo-1488426862026-3ee34a7d66df?w=600&auto=format&fit=crop&q=85', gold: 500),
  AvatarMarketItem('alpha_joker', 'Kaos', 'https://images.unsplash.com/photo-1508214751196-bcfd4ca60f91?w=600&auto=format&fit=crop&q=85', gold: 1000),
  AvatarMarketItem('alpha_warrior', 'Savaşçı', 'https://images.unsplash.com/photo-1519085360753-af0119f7cbe7?w=600&auto=format&fit=crop&q=85', gold: 200),
  AvatarMarketItem('alpha_rider', 'Sürücü', 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85', plus: true),
  AvatarMarketItem('alpha_queen2', 'Asil', 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=600&auto=format&fit=crop&q=85', plus: true),
  AvatarMarketItem('alpha_shadow', 'Gölge', 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=600&auto=format&fit=crop&q=85', gold: 100),
];

class AvatarMarketPage extends ConsumerWidget {
  const AvatarMarketPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    if (user == null) return const Scaffold(body: Center(child: Text('Oturum açmanız gerekiyor.')));
    final userDoc = FirebaseFirestore.instance.collection('users').doc(user.uid);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userDoc.snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final selected = data['avatarId'] as String? ?? 'alpha_neon';
        final gold = (data['goldBalance'] as num?)?.toInt() ?? (data['gold'] as num?)?.toInt() ?? 0;
        final crystals = (data['crystalBalance'] as num?)?.toInt() ?? (data['crystals'] as num?)?.toInt() ?? 0;
        final plus = data['isPlus'] == true || data['isPremium'] == true;
        return Scaffold(
          backgroundColor: const Color(0xFFF2F7FA),
          appBar: AppBar(
            backgroundColor: const Color(0xFF102B43),
            foregroundColor: Colors.white,
            centerTitle: true,
            title: const Text('Avatar Stüdyosu', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.3)),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 10, top: 8, bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xFFEAF7FC), borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFB8E1ED))),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _balance('🪙', gold), _balance('💎', crystals),
                  ]),
                ),
              ),
            ],
          ),
          body: GridView.builder(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
            itemCount: _marketItems.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 14, mainAxisSpacing: 16, childAspectRatio: .82),
            itemBuilder: (context, index) {
              final item = _marketItems[index];
              final isSelected = selected == item.id;
              final unlocked = item.free || (data['ownedAvatars'] is List && (data['ownedAvatars'] as List).contains(item.id));
              final canUse = unlocked || (item.plus && plus);
              return GestureDetector(
                onTap: () async {
                  if (!canUse) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu avatar henüz hesabında açık değil. Satın alma ve Plus doğrulaması sunucuya bağlandığında kullanılabilecek.')));
                    return;
                  }
                  await userDoc.set({'avatarId': item.id, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
                },
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(fit: StackFit.expand, children: [
                    Image.network(item.imageUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: const Color(0xFF17364B), child: const Icon(Icons.person, color: Colors.white, size: 48))),
                    const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xD9000000)], stops: [0.48, 1]))),
                    if (isSelected)
                      Positioned(left: 9, right: 9, bottom: 9, child: Container(padding: const EdgeInsets.symmetric(vertical: 9), decoration: BoxDecoration(color: const Color(0xFF13A8C7), borderRadius: BorderRadius.circular(14)), child: const Text('KULLANILIYOR', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 11, letterSpacing: .7, fontWeight: FontWeight.w900))))
                    else
                      Positioned(left: 2, right: 2, bottom: 8, child: _price(item, canUse)),
                    if (item.plus)
                      const Positioned(top: 7, right: 7, child: _PlusBadge()),
                  ]),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _balance(String icon, int value) => Row(mainAxisSize: MainAxisSize.min, children: [
    Text(icon, style: const TextStyle(fontSize: 16)), const SizedBox(width: 7),
    Text(value.toString(), style: const TextStyle(color: Color(0xFF151515), fontSize: 15, fontWeight: FontWeight.w800)),
  ]);

  Widget _price(AvatarMarketItem item, bool canUse) {
    if (canUse) return const SizedBox.shrink();
    final label = item.plus ? 'Plus' : item.crystal > 0 ? item.crystal.toString() : item.gold.toString();
    return Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800, shadows: [Shadow(color: Colors.black, blurRadius: 5)])),
      if (!item.plus) ...[const SizedBox(width: 4), Text(item.crystal > 0 ? '💎' : '🪙', style: const TextStyle(fontSize: 16))],
    ]);
  }
}

class _PlusBadge extends StatelessWidget {
  const _PlusBadge();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFD76A), Color(0xFFE5A52B)]), borderRadius: BorderRadius.circular(12)),
    child: const Text('Plus', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
  );
}
