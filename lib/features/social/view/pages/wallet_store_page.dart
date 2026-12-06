import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:resonate/features/social/data/firebase_purchase_service.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';
import 'package:resonate/features/social/view/widgets/wallet_balance_badge.dart';

class WalletStorePage extends ConsumerStatefulWidget {
  const WalletStorePage({super.key});
  @override
  ConsumerState<WalletStorePage> createState() => _WalletStorePageState();
}

class _WalletStorePageState extends ConsumerState<WalletStorePage> {
  late Future<List<Map<String, dynamic>>> gifts;
  late Future<ProductDetailsResponse> products;
  StreamSubscription<PurchaseOutcome>? _purchaseSubscription;

  static const goldPacks = <(String, String, String)>[
    ('alpha_gold_100', '100 Altın', '+10 Bedava'),
    ('alpha_gold_500', '500 Altın', '+40 Bedava'),
    ('alpha_gold_1200', '1.200 Altın', '+100 Bedava'),
  ];
  static const crystalPacks = <(String, String, String)>[
    ('alpha_crystal_50', '50 Kristal', 'Başlangıç Paketi'),
    ('alpha_crystal_250', '250 Kristal', 'Avantajlı Paket'),
  ];
  static const plusPacks = <(String, String, String)>[
    ('alpha_plus_monthly', 'Plus Aylık', 'Tüm ayrıcalıklar'),
    ('alpha_plus_yearly', 'Plus Yıllık', 'En avantajlı üyelik'),
  ];

  @override
  void initState() {
    super.initState();
    final repository = ref.read(firebaseSocialRepositoryProvider);
    gifts = repository.fetchGiftCatalogue();
    final purchaseService = ref.read(firebasePurchaseServiceProvider);
    products = purchaseService.loadProducts();
    _purchaseSubscription = purchaseService.outcomes.listen((outcome) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(outcome.success
            ? 'Satın alma tamamlandı. Bakiyen güncellendi.'
            : (outcome.message ?? 'Satın alma tamamlanamadı.')),
      ));
    });
  }

  @override
  void dispose() {
    _purchaseSubscription?.cancel();
    super.dispose();
  }

  Future<void> restorePurchases() async {
    try {
      await ref.read(firebasePurchaseServiceProvider).restore();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Satın alımların kontrol ediliyor.')));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> buy(String id) async {
    try {
      final response = await ref.read(firebasePurchaseServiceProvider).loadProducts();
      final matches = response.productDetails.where((item) => item.id == id);
      if (matches.isEmpty) throw StateError('Bu ürün şu anda Google Play mağazasında kullanılamıyor.');
      await ref.read(firebasePurchaseServiceProvider).buy(id, matches.first);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> sendGift(Map<String, dynamic> gift) async {
    final controller = TextEditingController();
    final uid = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text('${gift['emoji'] ?? '🎁'} ${gift['name'] ?? 'Hediye'}'),
      content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'Alıcının kullanıcı kimliği')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Gönder')),
      ],
    ));
    controller.dispose();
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
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: const Color(0xFF071326),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0B1E38),
          elevation: 0,
          scrolledUnderElevation: 0,
          foregroundColor: Colors.white,
          title: const Text('Cüzdan ve Mağaza', style: TextStyle(fontWeight: FontWeight.w900)),
          actions: const [WalletBalanceBadge()],
          bottom: const TabBar(
            indicatorColor: Color(0xFFFFB52E),
            indicatorWeight: 4,
            labelColor: Color(0xFFFFD27A),
            unselectedLabelColor: Color(0xFF9FB4CF),
            tabs: [
              Tab(text: 'Altın'),
              Tab(text: 'Altın Kulübü'),
              Tab(text: 'Kristal'),
            ],
          ),
        ),
        body: StreamBuilder<Map<String, dynamic>?>(
          stream: repository.watchMyEntitlements(),
          builder: (context, wallet) {
            final data = wallet.data ?? const <String, dynamic>{};
            return TabBarView(children: [
              _buildGoldTab(data),
              _buildPlusTab(data),
              _buildCrystalTab(data),
            ]);
          },
        ),
      ),
    );
  }

  Widget _buildGoldTab(Map<String, dynamic> wallet) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
    children: [
      _WalletHero(
        title: 'Altın Hediyeli Plus Paket',
        subtitle: 'ALPHA Plus ile sohbetin tadını çıkar, ayrıcalıkların keyfini sür.',
        icon: Icons.workspace_premium_rounded,
        onTap: null,
      ),
      const SizedBox(height: 22),
      const _SectionTitle('Altın Paketleri'),
      const SizedBox(height: 12),
      _productsGrid(goldPacks, const [Icons.monetization_on, Icons.savings, Icons.account_balance]),
      const SizedBox(height: 24),
      const _SectionTitle('Hediye Mağazası'),
      const SizedBox(height: 10),
      FutureBuilder<List<Map<String, dynamic>>>(
        future: gifts,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()));
          if (snapshot.hasError) return const Text('Hediyeler şu anda yüklenemiyor. Lütfen tekrar dene.');
          final items = snapshot.data ?? const [];
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .9),
            itemBuilder: (context, index) {
              final gift = items[index];
              return InkWell(
                onTap: () => sendGift(gift),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  decoration: BoxDecoration(color: const Color(0xFF122641), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withOpacity(.08))),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text((gift['emoji'] ?? '🎁').toString(), style: const TextStyle(fontSize: 32)),
                    Text((gift['name'] ?? 'Hediye').toString(), style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w800)),
                    Text('${gift['priceGold'] ?? 0} Altın', style: const TextStyle(color: Color(0xFFE49A13), fontWeight: FontWeight.w700, fontSize: 12)),
                  ]),
                ),
              );
            },
          );
        },
      ),
    ],
  );

  Widget _buildPlusTab(Map<String, dynamic> wallet) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _WalletHero(
        title: 'ALPHA Plus',
        subtitle: wallet['plusActive'] == true ? 'Plus üyeliğin aktif. Ayrıcalıkların tadını çıkar!' : 'Daha uzun sohbet, daha fazla günlük hak ve özel ayrıcalıklar.',
        icon: Icons.workspace_premium_rounded,
        onTap: null,
      ),
      const SizedBox(height: 20),
      _productsGrid(plusPacks, const [Icons.star_rounded, Icons.diamond_rounded]),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: restorePurchases, icon: const Icon(Icons.restore_rounded), label: const Text('Satın alımları geri yükle'), style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0xFF54708F)))),
      const SizedBox(height: 12),
      const Text('Plus üyeliğin; günlük kullanım haklarını artırır, özel avatar ve ayrıcalıklara erişim sağlar.', style: TextStyle(color: Color(0xFF607184), height: 1.5)),
    ],
  );

  Widget _buildCrystalTab(Map<String, dynamic> wallet) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const _WalletHero(title: 'Kristal Mağazası', subtitle: 'Özel avatarlar ve seçkin içerikler için Kristal kullan.', icon: Icons.diamond_rounded),
      const SizedBox(height: 20),
      _productsGrid(crystalPacks, const [Icons.diamond_outlined, Icons.diamond_rounded]),
    ],
  );

  Widget _productsGrid(List<(String, String, String)> packs, List<IconData> icons) => FutureBuilder<ProductDetailsResponse>(
    future: products,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text('Google Play ürünleri şu anda yüklenemiyor.');
      if (!snapshot.hasData) return const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()));
      final found = {for (final item in snapshot.data!.productDetails) item.id: item};
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: packs.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 12, crossAxisSpacing: 10, childAspectRatio: .78),
        itemBuilder: (context, index) {
          final pack = packs[index];
          final product = found[pack.$1];
          return InkWell(
            onTap: product == null ? null : () => buy(pack.$1),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFF304967))),
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3), decoration: BoxDecoration(color: const Color(0xFFFFB52E), borderRadius: BorderRadius.circular(13)), child: Text(pack.$3, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))),
                Icon(icons[index % icons.length], size: 38, color: const Color(0xFFE7A51D)),
                Text(pack.$2, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF172F42), fontWeight: FontWeight.w800)),
                Text(product?.price ?? 'Mağazada yok', style: const TextStyle(color: Color(0xFF111827), fontWeight: FontWeight.w900)),
              ]),
            ),
          );
        },
      );
    },
  );
}

class _WalletHero extends StatelessWidget {
  const _WalletHero({required this.title, required this.subtitle, required this.icon, this.onTap});
  final String title, subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xFFFFF0D1), Color(0xFFFFFFFF), Color(0xFFEAF2FF)]),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFF34516F)),
    ),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Color(0xFF172F42), fontSize: 19, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text(subtitle, style: const TextStyle(color: Color(0xFF536477), height: 1.35)),
        if (onTap != null) ...[
          const SizedBox(height: 14),
          FilledButton(onPressed: onTap, style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF8A00), foregroundColor: Colors.white), child: const Text('Göz At')),
        ],
      ])),
      const SizedBox(width: 10),
      Icon(icon, size: 76, color: const Color(0xFFFFB52E)),
    ]),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.value);
  final String value;
  @override
  Widget build(BuildContext context) => Text(value, style: const TextStyle(color: Color(0xFF172F42), fontSize: 20, fontWeight: FontWeight.w900));
}
