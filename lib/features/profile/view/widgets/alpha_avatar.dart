import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AlphaAvatarDefinition {
  const AlphaAvatarDefinition(this.id, this.name, this.emoji, this.colors, {this.imageUrl});
  final String id;
  final String name;
  final String emoji;
  final List<Color> colors;
  final String? imageUrl;
}

const alphaAvatars = <AlphaAvatarDefinition>[
  AlphaAvatarDefinition('fox', 'Tilki', '🦊', [Color(0xFFFFA34D), Color(0xFFB84A24)]),
  AlphaAvatarDefinition('cat', 'Kedi', '🐱', [Color(0xFFFFC1D6), Color(0xFFB85D9C)]),
  AlphaAvatarDefinition('panda', 'Panda', '🐼', [Color(0xFFB7D9E8), Color(0xFF557E9A)]),
  AlphaAvatarDefinition('wolf', 'Kurt', '🐺', [Color(0xFF9BA9C8), Color(0xFF485575)]),
  AlphaAvatarDefinition('tiger', 'Kaplan', '🐯', [Color(0xFFFFC15C), Color(0xFFD65A22)]),
  AlphaAvatarDefinition('rabbit', 'Tavşan', '🐰', [Color(0xFFFFD9E8), Color(0xFFC47EA8)]),
  AlphaAvatarDefinition('bear', 'Ayı', '🐻', [Color(0xFFD6A879), Color(0xFF79502F)]),
  AlphaAvatarDefinition('astronaut', 'Astronot', '👨‍🚀', [Color(0xFF9D9BFF), Color(0xFF5147A8)]),
  AlphaAvatarDefinition('robot', 'Robot', '🤖', [Color(0xFF8FE4E0), Color(0xFF347E91)]),
  AlphaAvatarDefinition('unicorn', 'Tek Boynuz', '🦄', [Color(0xFFFFB6F0), Color(0xFF8E68D8)]),
  AlphaAvatarDefinition('dragon', 'Ejderha', '🐲', [Color(0xFF8DE0A5), Color(0xFF247C61)]),
  AlphaAvatarDefinition('lion', 'Aslan', '🦁', [Color(0xFFFFD36D), Color(0xFFB66B26)]),
  AlphaAvatarDefinition('koala', 'Koala', '🐨', [Color(0xFFC6D1DC), Color(0xFF657B91)]),
  AlphaAvatarDefinition('deer', 'Geyik', '🦌', [Color(0xFFE9B98A), Color(0xFF98613C)]),
  AlphaAvatarDefinition('frog', 'Kurbağa', '🐸', [Color(0xFFB5E879), Color(0xFF4E9A4C)]),
  AlphaAvatarDefinition('shark', 'Köpek Balığı', '🦈', [Color(0xFF91CBEA), Color(0xFF356C9B)]),
  AlphaAvatarDefinition('alpha_neon', 'Neon', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_queen', 'Kraliçe', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_flame', 'Ateş', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1500648767791-00dcc994a43e?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_style', 'Stil', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_ice', 'Buz', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_mystic', 'Mistik', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_skull', 'Alev', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1517841905240-472988babdf9?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_glam', 'Glam', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1529139574466-a303027c1d8b?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_red', 'Kırmızı', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1531123897727-8f129e1688ce?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_dark', 'Gece', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_pink', 'Pembe', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1488426862026-3ee34a7d66df?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_joker', 'Kaos', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1508214751196-bcfd4ca60f91?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_warrior', 'Savaşçı', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1519085360753-af0119f7cbe7?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_rider', 'Sürücü', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1506794778202-cad84cf45f1d?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_queen2', 'Asil', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=600&auto=format&fit=crop&q=85'),
  AlphaAvatarDefinition('alpha_shadow', 'Gölge', '', [Color(0xFF252039), Color(0xFF080610)], imageUrl: 'https://images.unsplash.com/photo-1524504388940-b1c1722653e1?w=600&auto=format&fit=crop&q=85'),
];

final userAvatarIdProvider = StreamProvider.family<String?, String>((ref, uid) {
  if (uid.isEmpty || Firebase.apps.isEmpty) return Stream.value(null);
  return FirebaseFirestore.instance.collection('users').doc(uid).snapshots().map(
    (snapshot) => snapshot.data()?['avatarId'] as String?,
  );
});

class AlphaAvatar extends StatelessWidget {
  const AlphaAvatar({super.key, required this.avatarId, this.size = 72});
  final String? avatarId;
  final double size;

  @override
  Widget build(BuildContext context) {
    AlphaAvatarDefinition? avatar;
    for (final item in alphaAvatars) {
      if (item.id == avatarId) {
        avatar = item;
        break;
      }
    }
    if (avatar == null) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Icon(Icons.person_rounded, size: size * .55),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: avatar.colors),
        border: Border.all(color: Colors.white.withValues(alpha: .9), width: size * .025),
        boxShadow: [BoxShadow(color: avatar.colors.last.withValues(alpha: .32), blurRadius: size * .22, offset: Offset(0, size * .07))],
      ),
      alignment: Alignment.center,
      child: avatar.imageUrl != null
          ? ClipOval(child: Image.network(avatar.imageUrl!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.person_rounded, size: size * .55, color: Colors.white)))
          : Text(avatar.emoji, style: TextStyle(fontSize: size * .56, height: 1.1)),
    );
  }
}

Future<void> showAlphaAvatarPicker(BuildContext context, String uid) async {
  final current = await FirebaseFirestore.instance.collection('users').doc(uid).get();
  if (!context.mounted) return;
  final selected = current.data()?['avatarId'] as String?;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF171022),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(8))),
            const SizedBox(height: 18),
            const Text('Avatarını seç', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('ALPHA avatarlarından birini profilinde kullan.', style: TextStyle(color: Color(0xFFC8B9D8), fontSize: 12)),
            const SizedBox(height: 18),
            SizedBox(
              height: 320,
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: alphaAvatars.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 14, crossAxisSpacing: 10, childAspectRatio: .82),
                itemBuilder: (context, index) {
                  final avatar = alphaAvatars[index];
                  final active = selected == avatar.id;
                  return InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () async {
                      await FirebaseFirestore.instance.collection('users').doc(uid).set(
                        {'avatarId': avatar.id, 'updatedAt': FieldValue.serverTimestamp()},
                        SetOptions(merge: true),
                      );
                      if (sheetContext.mounted) Navigator.of(sheetContext).pop();
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: active ? const Color(0xFFFFD76A) : Colors.transparent, width: 2.5),
                          ),
                          child: AlphaAvatar(avatarId: avatar.id, size: 62),
                        ),
                        const SizedBox(height: 5),
                        Text(avatar.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: active ? const Color(0xFFFFD76A) : Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
