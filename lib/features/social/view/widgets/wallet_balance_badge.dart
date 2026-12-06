import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/social/data/firebase_social_repository.dart';

class WalletBalanceBadge extends ConsumerWidget {
  const WalletBalanceBadge({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Widget tests and pre-Firebase startup screens can render before Firebase is initialized.
    if (Firebase.apps.isEmpty) return const SizedBox.shrink();
    final repository = ref.watch(firebaseSocialRepositoryProvider);
    return StreamBuilder<Map<String, dynamic>?>(
      stream: repository.watchMyEntitlements(),
      builder: (context, snapshot) {
        final data = snapshot.data ?? const <String, dynamic>{};
        final gold = (data['goldBalance'] as num?)?.toInt() ?? 0;
        final crystal = (data['crystalBalance'] as num?)?.toInt() ?? 0;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Material(
            color: const Color(0xFF142B49),
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _WalletAmount(icon: '🪙', value: gold),
                    const SizedBox(height: 3),
                    _WalletAmount(icon: '💎', value: crystal),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WalletAmount extends StatelessWidget {
  const _WalletAmount({required this.icon, required this.value});
  final String icon;
  final int value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(icon, style: const TextStyle(fontSize: 15)),
      const SizedBox(width: 6),
      Text(value.toString(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
    ],
  );
}
