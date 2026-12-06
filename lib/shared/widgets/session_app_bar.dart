import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/social/view/widgets/wallet_balance_badge.dart';
import 'package:resonate/utils/ui_sizes.dart';

class SessionAppBar extends ConsumerWidget {
  const SessionAppBar({
    super.key,
    this.icon = Icons.keyboard_arrow_down,
    this.onPressed,
  });

  final IconData icon;

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppBar(
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      actions: const [WalletBalanceBadge()],
      leading: IconButton(
        icon: Icon(icon, size: UiSizes.size_30),
        onPressed: onPressed ?? () => Navigator.of(context).pop(),
      ),
    );
  }
}
