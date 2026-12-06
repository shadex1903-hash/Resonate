import 'package:flutter/material.dart';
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
import 'package:resonate/utils/ui_sizes.dart';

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
    return Scaffold(
      appBar: AppBar(backgroundColor: const Color(0xFF090D29), foregroundColor: Colors.white, elevation: 0),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFF090D29),
              Color(0xFF050719),
              Color(0xFF101033),
            ],
          ),
        ),
        padding: EdgeInsets.symmetric(
          vertical: UiSizes.height_20,
          horizontal: UiSizes.width_30,
        ),
        width: double.maxFinite,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Column(
              children: [
                SvgPicture.asset(
                  'assets/svg/resonate_logo_white.svg',
                  semanticsLabel: 'ALPHA logo',
                  height: UiSizes.height_110,
                  colorFilter: ColorFilter.mode(
                    Theme.of(context).colorScheme.primary,
                    BlendMode.srcIn,
                  ),
                ),
                SizedBox(height: UiSizes.height_10),
                Text(
                  'ALPHA',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontSize: UiSizes.size_28,
                  ),
                ),
              ],
            ),
            Text(
              'Sınırsız sohbet dünyasına\\nkatıl.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Column(
              children: [
                SizedBox(
                  width: double.maxFinite,
                  child: ElevatedButton(
                    onPressed: () {
                      showModalBottomSheet(
                        backgroundColor: const Color(0xFF101633),
                        shape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                        ),
                        context: context,
                        builder: welcomeAuthDialog,
                      );
                    },
                    child: Text(AppLocalizations.of(context)!.signInWithEmail),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(vertical: UiSizes.height_20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: UiSizes.width_20,
                          ),
                          child: const Divider(),
                        ),
                      ),
                      Text(
                        AppLocalizations.of(context)!.or,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: UiSizes.width_20,
                          ),
                          child: const Divider(),
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  AppLocalizations.of(context)!.continueWith,
                  style: TextStyle(
                    fontSize: UiSizes.size_20,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: UiSizes.height_20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _OAuthButton(
                      tooltip:
                          AppLocalizations.of(context)!.continueWithGoogle,
                      icon: FontAwesomeIcons.google,
                      isLoading: authState.isLoading,
                      onPressed: authState.isLoading ? () {} : () =>
                          ref.read(welcomeProvider.notifier).continueWithGoogle(),
                    ),
                    SizedBox(width: UiSizes.width_20),
                    _OAuthButton(
                      tooltip:
                          'Apple ile devam et',
                      icon: FontAwesomeIcons.apple,
                      isLoading: authState.isLoading,
                      onPressed: authState.isLoading ? () {} : () =>
                          ref.read(welcomeProvider.notifier).continueWithApple(),
                    ),
                  ],
                ),
              ],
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
      // Literal on purpose: 50×50 square with no close UiSizes.size_ token
      // (width_/height_ tokens scale differently per axis and would distort it).
      height: 50,
      width: 50,
      child: IconButton(
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: const Color(0xFF171F43),
          foregroundColor: Colors.white,
          side: const BorderSide(color: Color(0xFF39477D)),
        ),
        onPressed: onPressed,
        icon: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : FaIcon(icon),
      ),
    );
  }
}
