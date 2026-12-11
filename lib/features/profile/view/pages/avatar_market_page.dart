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

class AvatarMarketPage extends ConsumerStatefulWidget {
  const AvatarMarketPage({super.key});

  @override
  ConsumerState<AvatarMarketPage> createState() => _AvatarMarketPageState();
}

class _AvatarMarketPageState extends ConsumerState<AvatarMarketPage> {
  String _filter = 'Tümü';

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null) {
      return const Scaffold(
        backgroundColor: Color(0xFFF3F7FB),
        body: Center(child: Text('Oturum açmanız gerekiyor.')),
      );
    }
    final userDoc = FirebaseFirestore.instance.collection('users').doc(user.uid);
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: userDoc.snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data() ?? const <String, dynamic>{};
        final selected = data['avatarId'] as String? ?? 'alpha_neon';
        final gold = (data['goldBalance'] as num?)?.toInt() ?? (data['gold'] as num?)?.toInt() ?? 0;
        final crystals = (data['crystalBalance'] as num?)?.toInt() ?? (data['crystals'] as num?)?.toInt() ?? 0;
        final plus = data['isPlus'] == true || data['isPremium'] == true;
        final owned = data['ownedAvatars'] is List ? (data['ownedAvatars'] as List).whereType<String>().toSet() : <String>{};
        final active = _marketItems.where((item) => _matchesFilter(item, _filter)).toList();
        AvatarMarketItem? selectedItem;
        for (final item in _marketItems) {
          if (item.id == selected) {
            selectedItem = item;
            break;
          }
        }

        return Scaffold(
          backgroundColor: const Color(0xFFF3F7FB),
          appBar: AppBar(
            backgroundColor: const Color(0xFF102B43),
            foregroundColor: Colors.white,
            centerTitle: false,
            titleSpacing: 18,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Avatar Stüdyosu', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, letterSpacing: -.4)),
                Text('Tarzını seç, ALPHA’da kendini göster', style: TextStyle(color: Color(0xFFB8D2E4), fontSize: 10, fontWeight: FontWeight.w500)),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(color: const Color(0xFF1B405A), borderRadius: BorderRadius.circular(15), border: Border.all(color: const Color(0xFF47718C))),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _balance('🪙', gold), const SizedBox(height: 2), _balance('💎', crystals),
                  ]),
                ),
              ),
            ],
          ),
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Container(
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF153B59), Color(0xFF087D9C), Color(0xFF12A6B5)]),
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: const [BoxShadow(color: Color(0x22102B43), blurRadius: 16, offset: Offset(0, 7))],
                    ),
                    child: Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: SizedBox(
                          width: 82, height: 94,
                          child: selectedItem == null
                              ? const ColoredBox(color: Color(0xFF244A63), child: Icon(Icons.person_rounded, color: Colors.white, size: 42))
                              : Image.network(selectedItem.imageUrl, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF244A63), child: Icon(Icons.person_rounded, color: Colors.white, size: 42))),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('AVATARIN', style: TextStyle(color: Color(0xFFB9F2F4), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.4)),
                        const SizedBox(height: 4),
                        Text(selectedItem?.title ?? 'Varsayılan', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 5),
                        const Text('Profilinde şu anda görünen görünüm.', style: TextStyle(color: Color(0xFFD9F2F5), fontSize: 11)),
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(20)),
                          child: const Text('SEÇİLİ AVATAR', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .8)),
                        ),
                      ])),
                    ]),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final filter in const ['Tümü', 'Ücretsiz', 'Altın', 'Kristal', 'Plus'])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(filter),
                            selected: _filter == filter,
                            onSelected: (_) => setState(() => _filter = filter),
                            selectedColor: const Color(0xFF0C8CA8),
                            backgroundColor: Colors.white,
                            labelStyle: TextStyle(color: _filter == filter ? Colors.white : const Color(0xFF36536A), fontWeight: FontWeight.w800, fontSize: 12),
                            side: BorderSide(color: _filter == filter ? const Color(0xFF0C8CA8) : const Color(0xFFDCE7EF)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 13, mainAxisSpacing: 14, childAspectRatio: .76),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = active[index];
                      final isSelected = selected == item.id;
                      final unlocked = item.free || owned.contains(item.id);
                      final canUse = unlocked || (item.plus && plus);
                      return _AvatarMarketCard(
                        item: item, selected: isSelected, canUse: canUse,
                        onTap: () async {
                          if (!canUse) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Bu avatar henüz hesabında açık değil. Güvenli satın alma henüz etkinleştirilmedi.')),
                            );
                            return;
                          }
                          try {
                            await userDoc.set({'avatarId': item.id, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Avatar seçilemedi. Bağlantını kontrol edip tekrar dene.')));
                            }
                          }
                        },
                      );
                    },
                    childCount: active.length,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  bool _matchesFilter(AvatarMarketItem item, String filter) {
    switch (filter) {
      case 'Ücretsiz': return item.free;
      case 'Altın': return item.gold > 0;
      case 'Kristal': return item.crystal > 0;
      case 'Plus': return item.plus;
      default: return true;
    }
  }

  Widget _balance(String icon, int value) => Row(mainAxisSize: MainAxisSize.min, children: [
    Text(icon, style: const TextStyle(fontSize: 12)),
    const SizedBox(width: 5),
    Text(value.toString(), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
  ]);
}

class _AvatarMarketCard extends StatelessWidget {
  const _AvatarMarketCard({required this.item, required this.selected, required this.canUse, required this.onTap});
  final AvatarMarketItem item;
  final bool selected, canUse;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Stack(fit: StackFit.expand, children: [
        Image.network(item.imageUrl, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFFD9E5ED), child: Icon(Icons.person_rounded, color: Color(0xFF54748A), size: 52))),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x22000000), Colors.transparent, Color(0xE8001728)], stops: [0, .35, 1]))),
        if (!canUse) const Center(child: Icon(Icons.lock_rounded, color: Colors.white, size: 27)),
        Positioned(left: 11, right: 11, bottom: 12, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(item.title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900, shadows: [Shadow(color: Colors.black54, blurRadius: 5)])),
          const SizedBox(height: 5),
          if (selected)
            Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 8), decoration: BoxDecoration(color: const Color(0xFF0BA7B5), borderRadius: BorderRadius.circular(11)), child: const Text('KULLANILIYOR', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .7)))
          else if (canUse)
            const Text('KULLANMAK İÇİN DOKUN', style: TextStyle(color: Color(0xFFB9F7F0), fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .5))
          else
            Row(children: [
              Text(item.plus ? 'Plus üyelerine özel' : item.crystal > 0 ? item.crystal.toString() : item.gold.toString(),
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900)),
              if (!item.plus) ...[const SizedBox(width: 5), Text(item.crystal > 0 ? '💎' : '🪙', style: const TextStyle(fontSize: 13))],
            ]),
        ])),
        if (item.plus)
          Positioned(top: 10, right: 10, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFD76A), Color(0xFFE5A52B)]), borderRadius: BorderRadius.circular(12)),
            child: const Text('PLUS', style: TextStyle(color: Color(0xFF49310A), fontWeight: FontWeight.w900, fontSize: 9, letterSpacing: .6)),
          )),
      ]),
    ),
  );
}
