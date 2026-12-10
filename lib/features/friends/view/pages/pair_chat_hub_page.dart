import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/data/pair_chat_session.dart';
import 'package:resonate/routes/route_paths.dart';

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
    final user = ref.watch(requireUserProvider);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF17324A),
        title: const Text('Eşleşmeli Sohbet'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 12),
              const Text('Yeni biriyle tanışmaya hazır mısın?',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF17324A), fontSize: 23, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              const Text('Ortadaki telefona dokun ve rastgele bir kullanıcıyla eşleş.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF64798B), fontSize: 15)),
              const SizedBox(height: 22),
              Center(
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _start(context, ref),
                  child: Container(
                    width: 180, height: 180,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(colors: [Color(0xFF079FE8), Color(0xFF16B9F2)]),
                      boxShadow: [BoxShadow(color: theme.colorScheme.primary.withValues(alpha: .4), blurRadius: 35, spreadRadius: 8)],
                    ),
                    child: const Icon(Icons.phone_iphone_rounded, color: Colors.white, size: 90),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Eşleşmek için dokun', style: TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w700, fontSize: 17)),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFDCEAF3))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Sohbette nasıl görünmek istersin?', style: TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Anonim eşleş', style: TextStyle(color: Color(0xFF17324A))),
                    subtitle: Text(anonymous ? 'Kimliğin gizli tutulur' : 'Profilin görünür', style: const TextStyle(color: Color(0xFF718397))),
                    value: anonymous,
                    onChanged: (value) => ref.read(pairChatProvider.notifier).setAnonymous(value),
                  ),
                  if (!anonymous)
                    Text(user.displayName, style: const TextStyle(color: Color(0xFF64798B))),
                ]),
              ),
              const SizedBox(height: 18),
              SizedBox(width: double.infinity, child: FilledButton.icon(
                onPressed: () => _start(context, ref),
                icon: const Icon(Icons.search),
                label: const Text('Rastgele kişi bul'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF35B8), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 17)),
              )),
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () => _chooseUser(context, ref),
                icon: const Icon(Icons.person_search, color: const Color(0xFF718397)),
                label: const Text('Kullanıcı seçerek sohbet et', style: TextStyle(color: Color(0xFF64798B))),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
        ),
      ),
    );
  }
}
