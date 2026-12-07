
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get_storage/get_storage.dart';
import 'package:resonate/features/achievements/data/activity_recorder.dart';
import 'package:resonate/features/achievements/view/widgets/badge_celebration.dart';
import 'package:resonate/features/activity_status/data/my_activity_status.dart';
import 'package:resonate/features/miniplayer/data/services/pip_controller.dart';
import 'package:resonate/features/miniplayer/view/widgets/miniplayer_host.dart';
import 'package:resonate/features/shell/viewmodel/network_notifier.dart';
import 'package:resonate/features/theme/model/theme_list.dart';
import 'package:resonate/features/theme/model/theme_modes.dart';
import 'package:resonate/features/theme/viewmodel/theme_notifier.dart';
import 'package:resonate/features/settings/viewmodel/locale_notifier.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/l10n/raj_intl.dart';
import 'package:resonate/routes/app_router.dart';
import 'package:resonate/utils/constants.dart';
import 'package:resonate/utils/ui_sizes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0xFF0B1724),
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF050A17),
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarDividerColor: Color(0xFF050A17),
  ));

  await GetStorage.init();
  await Firebase.initializeApp();
  final storedLocale =
      await const FlutterSecureStorage().read(key: "languageLocale");
  languageLocale = (storedLocale == null || storedLocale == "en")
      ? "tr"
      : storedLocale;
  if (storedLocale == null || storedLocale == "en") {
    await const FlutterSecureStorage().write(
      key: "languageLocale",
      value: "tr",
    );
  }

  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(pipModeProvider)) UiSizes.init(context);
    ref.watch(networkProvider);
    ref.watch(myActivityStatusProvider);
    ref.watch(activityRecorderProvider);
    final themeModel = ThemeList.getThemeModel(
      ref.watch(appThemeProvider).name,
    );

    return MaterialApp.router(
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => BadgeCelebration(
        child: MiniplayerHost(child: child ?? const SizedBox.shrink()),
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        AppLocalizationsRaj.delegate,
      ],
      locale: ref.watch(appLocaleProvider),
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      title: 'ALPHA',
      theme: ThemeModes.setLightTheme(themeModel),
      darkTheme: ThemeModes.setDarkTheme(themeModel),
      themeMode: themeModel.themeMode,
    );
  }
}
