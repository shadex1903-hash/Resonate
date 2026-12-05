import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:resonate/core/providers/get_storage_provider.dart';
import 'package:resonate/features/auth/data/repositories/auth_repository.dart';
import 'package:resonate/features/auth/model/auth_state.dart';
import 'package:resonate/features/shell/data/app_bootstrap.dart';
import 'package:resonate/routes/route_paths.dart';
import 'package:resonate/utils/ui_sizes.dart';

class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 2000),
      vsync: this,
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    _controller.forward();

    AuthState authState;
    try {
      authState = await ref.read(authSessionProvider.future);
    } catch (_) {
      authState = const AuthState.unauthenticated();
    }
    if (!mounted) return;

    final landingShown =
        ref.read(getStorageBoxProvider).read<bool>('landingScreenShown') ??
            false;

    final destination = switch (authState) {
      AuthStateAuthenticated() => RoutePaths.tabview,
      AuthStateNeedsOnboarding() => RoutePaths.onboarding,
      AuthStateBlocked() => RoutePaths.userBlocked,
      _ => landingShown ? RoutePaths.welcome : RoutePaths.landing,
    };
    if (context.mounted) context.go(destination);
    // Start notifications/call services after the first useful screen is shown.
    unawaited(ref.read(appBootstrapProvider.future));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF050719),
      body: SafeArea(
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset(
                  'assets/svg/resonate_logo_white.svg',
                  height: 150,
                  width: 150,
                  colorFilter: const ColorFilter.mode(
                    Color(0xFF9147FF),
                    BlendMode.srcIn,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'ALPHA',
                  style: TextStyle(
                    color: Color(0xFF9B55FF),
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
