import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';

class AvatarMarketPage extends ConsumerStatefulWidget {
  const AvatarMarketPage({super.key});
  @override
  ConsumerState<AvatarMarketPage> createState() => _AvatarMarketPageState();
}

class _AvatarMarketPageState extends ConsumerState<AvatarMarketPage> {
  late Future<List<Map<String, dynamic>>> _avatars;

  @override
  void initState() {
    super.initState();
    _avatars = ref.read(firebaseSocialRepositoryProvider).fetchAvatarCatalogue();
  }

  Color _color(dynamic value, Color fallback) {
    if (value is! String) return fallback;
    final hex = value.replaceAll('#', '');
    final parsed = int.tryParse(hex, radix: 16);
    return parsed == null ? fallback : Color(0xFF000000 | parsed);
  }

  Future<void> _purchase(Map<String, dynamic> avatar, Set<String> owned) async {
    final id = avatar['id']?.toString() ?? '';
    if (id.isEmpty) return;
    if (owned.contains(id)) {
      try {
        await ref.read(firebaseSocialRepositoryProvider).equipAvatar(id);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Avatar profiline takıldı.')));
      } catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
      }
      return;
    }
    final currency = avatar['currency']?.toString() ?? 'goldBalance';
    final price = (avatar['price'] as num?)?.toInt() ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${avatar['name'] ?? 'Avatar'}'),
        content: Text(currency == 'plus'
            ? 'Bu avatar ALPHA Plus üyelerine özeldir. Satın alıp kullanmak istiyor musun?'
            : '$price ${currency == 'crystalBalance' ? 'Kristal' : 'Altın'} karşılığında bu avatarı almak istiyor musun?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Satın al')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(firebaseSocialRepositoryProvider).purchaseAvatar(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Avatar satın alındı ve profiline takıldı.')));
      setState(() { _avatars = ref.read(firebaseSocialRepositoryProvider).fetchAvatarCatalogue(); });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(firebaseSocialRepositoryProvider);
    return Scaffold(
      backgroundColor: const Color(0xFF292929),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0755B7),
        foregroundColor: Colors.white,
        title: const Text('Avatar Market', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: StreamBuilder<Map<String, dynamic>?>(
        stream: repository.watchMyEntitlements(),
        builder: (context, wallet) {
          final data = wallet.data ?? const <String, dynamic>{};
          final owned = (data['ownedAvatarIds'] as List<dynamic>? ?? const []).map((e) => e.toString()).toSet();
          final equipped = data['equippedAvatarId']?.toString();
          return Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(color: const Color(0xFFEAF1FF), borderRadius: BorderRadius.circular(18)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('🪙 ${data['goldBalance'] ?? 0}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
                    Text('💎 ${data['crystalBalance'] ?? 0}', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<Map<String, dynamic>>>(
                  future: _avatars,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Avatar mağazası şu anda yüklenemiyor: ${snapshot.error}', style: const TextStyle(color: Colors.white))));
                    if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: Colors.white));
                    final avatars = snapshot.data!;
                    return GridView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                      itemCount: avatars.length,
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: .82),
                      itemBuilder: (context, index) {
                        final avatar = avatars[index];
                        final id = avatar['id']?.toString() ?? '';
                        final isOwned = owned.contains(id);
                        final isEquipped = equipped == id;
                        final colors = avatar['colors'] as List<dynamic>? ?? const [];
                        final first = _color(colors.isNotEmpty ? colors[0] : null, const Color(0xFF162B55));
                        final second = _color(colors.length > 1 ? colors[1] : null, const Color(0xFF0877B8));
                        final currency = avatar['currency']?.toString() ?? 'goldBalance';
                        final price = (avatar['price'] as num?)?.toInt() ?? 0;
                        return InkWell(
                          onTap: () => _purchase(avatar, owned),
                          borderRadius: BorderRadius.circular(20),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [first, second])),
                                  child: Center(child: Text((avatar['emoji'] ?? '🙂').toString(), style: const TextStyle(fontSize: 58))),
                                ),
                                Positioned(left: 0, right: 0, bottom: 0, child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
                                  color: Colors.black.withOpacity(.55),
                                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                                    Text((avatar['name'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    Text(isEquipped ? 'Seçili' : isOwned ? 'Sende' : currency == 'plus' ? 'Plus 👑' : '$price ${currency == 'crystalBalance' ? '💎' : '🪙'}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                                  ]),
                                )),
                                if (isEquipped) const Positioned(top: 7, left: 7, child: Icon(Icons.check_circle, color: Colors.lightBlueAccent)),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
