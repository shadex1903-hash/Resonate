import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:resonate/features/auth/view/widgets/welcome_dialog.dart';
import 'package:resonate/features/auth/data/repositories/auth_repository.dart';
import 'package:resonate/features/auth/model/auth_failure.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';
import 'package:resonate/features/auth/viewmodel/welcome_notifier.dart';
import 'package:resonate/l10n/app_localizations.dart';

const _alphaNavy = Color(0xFF071326);
const _alphaDeep = Color(0xFF050A17);
const _alphaBlue = Color(0xFF16B8EE);

class WelcomePage extends ConsumerWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authSessionProvider);
    ref.listen<AsyncValue>(authSessionProvider, (previous, next) {
      next.whenOrNull(error: (error, _) {
        final message = switch (error) {
          AuthFailureUnknown(:final message) => message,
          AuthFailureNetwork() => 'İnternet bağlantını kontrol edip tekrar dene.',
          _ => error.toString(),
        };
        customSnackbar('ALPHA', message, LogType.error);
      });
    });

    const systemUiStyle = SystemUiOverlayStyle(
      statusBarColor: _alphaNavy,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: _alphaDeep,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: _alphaDeep,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemUiStyle,
      child: Scaffold(
        backgroundColor: _alphaDeep,
        body: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_alphaNavy, _alphaDeep, Color(0xFF101A35)],
                    stops: [0, .58, 1],
                  ),
                ),
              ),
            ),
            Positioned(
              top: -110,
              right: -100,
              child: Container(
                width: 290,
                height: 290,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [_alphaBlue.withValues(alpha: .18), Colors.transparent],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight - 52),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const SizedBox(height: 8),
                          Column(
                            children: [
                              Container(
                                width: 124,
                                height: 124,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: .035),
                                  border: Border.all(color: _alphaBlue.withValues(alpha: .24)),
                                  boxShadow: [
                                    BoxShadow(
                                      color: _alphaBlue.withValues(alpha: .12),
                                      blurRadius: 38,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: SvgPicture.asset(
                                  'assets/svg/resonate_logo_white.svg',
                                  semanticsLabel: 'ALPHA logosu',
                                  fit: BoxFit.contain,
                                ),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'ALPHA',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 31,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 7,
                                ),
                              ),
                              const SizedBox(height: 9),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _alphaBlue.withValues(alpha: .09),
                                  borderRadius: BorderRadius.circular(30),
                                  border: Border.all(color: _alphaBlue.withValues(alpha: .25)),
                                ),
                                child: const Text(
                                  'SESİNİN YERİ BURASI',
                                  style: TextStyle(
                                    color: _alphaBlue,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          const SizedBox(height: 42),
                          const Text(
                            'Sesini duyur.\nYeni insanlarla tanış.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 27,
                              height: 1.28,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.5,
                            ),
                          ),
                          const SizedBox(height: 13),
                          Text(
                            'Canlı sohbetlere katıl, ilgi alanlarını paylaş ve yeni arkadaşlıklar keşfet.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .64),
                              fontSize: 14,
                              height: 1.6,
                            ),
                          ),
                          const Spacer(),
                          const SizedBox(height: 44),
                          SizedBox(
                            width: double.infinity,
                            height: 58,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _alphaBlue,
                                foregroundColor: const Color(0xFF031321),
                                elevation: 8,
                                shadowColor: _alphaBlue.withValues(alpha: .25),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
                              ),
                              onPressed: () {
                                showModalBottomSheet(
                                  backgroundColor: const Color(0xFF101B31),
                                  shape: const RoundedRectangleBorder(
                                    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                                  ),
                                  context: context,
                                  builder: welcomeAuthDialog,
                                );
                              },
                              child: Text(
                                AppLocalizations.of(context)!.signInWithEmail,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Row(
                            children: [
                              Expanded(child: Divider(color: Colors.white.withValues(alpha: .22))),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Text(
                                  AppLocalizations.of(context)!.or,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .52),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              Expanded(child: Divider(color: Colors.white.withValues(alpha: .22))),
                            ],
                          ),
                          const SizedBox(height: 22),
                          Text(
                            AppLocalizations.of(context)!.continueWith,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .82),
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _OAuthButton(
                                tooltip: AppLocalizations.of(context)!.continueWithGoogle,
                                icon: FontAwesomeIcons.google,
                                isLoading: authState.isLoading,
                                onPressed: authState.isLoading
                                    ? () {}
                                    : () => ref.read(welcomeProvider.notifier).continueWithGoogle(),
                              ),
                              const SizedBox(width: 18),
                              _OAuthButton(
                                tooltip: 'Apple ile devam et',
                                icon: FontAwesomeIcons.apple,
                                isLoading: authState.isLoading,
                                onPressed: authState.isLoading
                                    ? () {}
                                    : () => ref.read(welcomeProvider.notifier).continueWithApple(),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Devam ederek kullanım koşullarını kabul etmiş olursun.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white.withValues(alpha: .38), fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OAuthButton extends StatelessWidget {
  const _OAuthButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    required this.isLoading,
  });

  final String tooltip;
  final FaIconData icon;
  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 58,
      width: 58,
      child: IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: .07),
          foregroundColor: Colors.white,
          side: BorderSide(color: Colors.white.withValues(alpha: .17)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        onPressed: onPressed,
        icon: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2, color: _alphaBlue),
              )
            : FaIcon(icon, size: 25),
      ),
    );
  }
}
