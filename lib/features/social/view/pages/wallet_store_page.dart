import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:resonate/features/social/data/firebase_purchase_service.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';

class WalletStorePage extends ConsumerStatefulWidget {
  const WalletStorePage({super.key});
  @override
  ConsumerState<WalletStorePage> createState() => _WalletStorePageState();
}

class _WalletStorePageState extends ConsumerState<WalletStorePage> {
  late Future<List<Map<String, dynamic>>> gifts;
  late Future<ProductDetailsResponse> products;
  static const packs = <(String, String, IconData)>[
    ('alpha_gold_100', '100 Altın', Icons.monetization_on),
    ('alpha_gold_500', '500 Altın', Icons.monetization_on),
    ('alpha_gold_1200', '1.200 Altın', Icons.monetization_on),
    ('alpha_crystal_50', '50 Kristal', Icons.diamond),
    ('alpha_crystal_250', '250 Kristal', Icons.diamond),
    ('alpha_plus_monthly', 'Plus Aylık', Icons.workspace_premium),
    ('alpha_plus_yearly', 'Plus Yıllık', Icons.workspace_premium),
  ];

  @override
  void initState() {
    super.initState();
    gifts = ref.read(firebaseSocialRepositoryProvider).fetchGiftCatalogue();
    products = ref.read(firebasePurchaseServiceProvider).loadProducts();
  }

  Future<void> buy(String id) async {
    try {
      final service = ref.read(firebasePurchaseServiceProvider);
      final response = await service.loadProducts();
      final matches = response.productDetails.where((item) => item.id == id);
      if (matches.isEmpty) throw StateError('Ürün Play Console üzerinde bulunamadı: ' + id);
      await service.buy(id, matches.first);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> sendGift(Map<String, dynamic> gift) async {
    final uidController = TextEditingController();
    final uid = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text((gift['emoji'] ?? '🎁').toString() + ' ' + (gift['name'] ?? 'Hediye').toString()),
      content: TextField(controller: uidController, decoration: const InputDecoration(labelText: 'Alıcının kullanıcı kimliği')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
        ElevatedButton(onPressed: () => Navigator.pop(dialogContext, uidController.text.trim()), child: const Text('Gönder')),
      ],
    ));
    uidController.dispose();
    if (uid == null || uid.isEmpty) return;
    try {
      await ref.read(firebaseSocialRepositoryProvider).sendGift(receiverUid: uid, giftId: gift['id'] as String);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hediye gönderildi.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(firebaseSocialRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Cüzdan ve Mağaza')),
      body: StreamBuilder<Map<String, dynamic>?>(
        stream: repository.watchMyEntitlements(),
        builder: (context, wallet) {
          final data = wallet.data ?? const <String, dynamic>{};
          return ListView(padding: const EdgeInsets.all(16), children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF13A9E8), Color(0xFF24BDEB), Color(0xFF1688B8)]),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFB9E7F4)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ALPHA CÜZDAN', style: TextStyle(color: Colors.white, letterSpacing: 2, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: _Balance('💎', 'Kristal', (data['crystalBalance'] ?? 0).toString())),
                  const SizedBox(width: 12),
                  Expanded(child: _Balance('🪙', 'Altın', (data['goldBalance'] ?? 0).toString())),
                ]),
                const SizedBox(height: 12),
                Text(data['plusActive'] == true ? '👑 Plus üyeliğin aktif' : 'Ücretsiz üyelik', style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w700)),
              ]),
            ),
            const SizedBox(height: 24),
            const _Heading('Altın, Kristal ve Plus'),
            const SizedBox(height: 10),
            FutureBuilder<ProductDetailsResponse>(
              future: products,
              builder: (context, snapshot) {
                if (snapshot.hasError) return _ErrorBox(snapshot.error.toString());
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                final found = {for (final item in snapshot.data!.productDetails) item.id: item};
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: packs.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.55),
                  itemBuilder: (context, index) {
                    final pack = packs[index];
                    final product = found[pack.$1];
                    return _ProductCard(pack.$2, pack.$3, product?.price ?? 'Mağazada yok', product != null, product == null ? null : () => buy(pack.$1));
                  },
                );
              },
            ),
            const SizedBox(height: 24),
            const _Heading('Hediye Mağazası'),
            const SizedBox(height: 10),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: gifts,
              builder: (context, snapshot) {
                if (snapshot.hasError) return _ErrorBox(snapshot.error.toString());
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: snapshot.data!.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .9),
                  itemBuilder: (context, index) {
                    final gift = snapshot.data![index];
                    return InkWell(
                      onTap: () => sendGift(gift),
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFD7EAF2))),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text((gift['emoji'] ?? '🎁').toString(), style: const TextStyle(fontSize: 30)),
                          Text((gift['name'] ?? 'Hediye').toString(), style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w700)),
                          Text((gift['priceGold'] ?? 0).toString() + ' Altın', style: const TextStyle(color: Color(0xFFFFC64A), fontSize: 12)),
                        ]),
                      ),
                    );
                  },
                );
              },
            ),
          ]);
        },
      ),
    );
  }
}

class _Balance extends StatelessWidget {
  const _Balance(this.icon, this.label, this.amount);
  final String icon, label, amount;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFD7EAF2))),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(icon, style: const TextStyle(fontSize: 22)),
      Text(amount, style: const TextStyle(color: Color(0xFF172F42), fontSize: 22, fontWeight: FontWeight.w800)),
      Text(label, style: const TextStyle(color: Color(0xFF607A8B))),
    ]),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.value);
  final String value;
  @override
  Widget build(BuildContext context) => Text(value, style: const TextStyle(color: Color(0xFF172F42), fontSize: 18, fontWeight: FontWeight.w800));
}

class _ProductCard extends StatelessWidget {
  const _ProductCard(this.title, this.icon, this.price, this.enabled, this.onTap);
  final String title, price;
  final IconData icon;
  final bool enabled;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(18),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFEAF7FC), Color(0xFFFFFFFF)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFD7EAF2))),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, color: const Color(0xFFE5A52B), size: 27),
        const SizedBox(height: 8),
        Text(title, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        Text(price, style: TextStyle(color: enabled ? const Color(0xFF1688B8) : const Color(0xFF8296A4), fontSize: 12)),
      ]),
    ),
  );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)), child: Text(message, style: const TextStyle(color: const Color(0xFF607A8B))));
}
