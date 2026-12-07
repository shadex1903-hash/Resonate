import 'package:flutter/material.dart';
import 'package:resonate/features/achievements/model/achievement_colors.dart';
import 'package:resonate/features/activity_status/model/activity_status_colors.dart';
import 'package:resonate/features/theme/model/theme_model.dart';
import 'package:resonate/utils/ui_sizes.dart';

/// Shared ALPHA design system. All standard Material screens inherit these
/// tokens so the app keeps one consistent premium visual language.
class ThemeModes {
  static const Color _ink = Color(0xFF142B40);
  static const Color _muted = Color(0xFF718797);
  static const Color _cyan = Color(0xFF13A9E8);
  static const Color _pale = Color(0xFFEAF7FC);
  static const Color _line = Color(0xFFE4EDF2);
  static const Color _gold = Color(0xFFE3A72F);

  static ThemeData setLightTheme(ThemeModel theme) {
    final scheme = ColorScheme.light(
      brightness: Brightness.light,
      primary: theme.primaryColor,
      onPrimary: theme.onPrimaryColor,
      primaryContainer: const Color(0xFFDDF4FC),
      onPrimaryContainer: const Color(0xFF124B68),
      secondary: theme.secondaryColor,
      onSecondary: theme.onSecondaryColor,
      secondaryContainer: const Color(0xFFE5F6FC),
      onSecondaryContainer: const Color(0xFF23465A),
      tertiary: _gold,
      onTertiary: const Color(0xFF382A0B),
      surface: const Color(0xFFF7FAFC),
      onSurface: _ink,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFFBFCFD),
      surfaceContainer: const Color(0xFFF3F8FA),
      surfaceContainerHigh: const Color(0xFFEDF4F7),
      surfaceContainerHighest: const Color(0xFFE7F0F4),
      onSurfaceVariant: _muted,
      outline: const Color(0xFFD2E1E8),
      outlineVariant: _line,
      error: const Color(0xFFD9485F),
      onError: Colors.white,
    );

    final roundedShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
    );

    return ThemeData(
      fontFamily: 'Poppins',
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      extensions: const [ActivityStatusColors.light, AchievementColors.light],
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF7FAFC),
        foregroundColor: _ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: _ink,
          fontFamily: 'Poppins',
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
        ),
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(color: _ink, fontSize: 34, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -1),
        displayMedium: TextStyle(color: _ink, fontSize: 30, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.7),
        headlineLarge: TextStyle(color: _ink, fontSize: 26, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -0.5),
        headlineMedium: TextStyle(color: _ink, fontSize: 22, height: 1.25, fontWeight: FontWeight.w700, letterSpacing: -0.3),
        headlineSmall: TextStyle(color: _ink, fontSize: 20, height: 1.3, fontWeight: FontWeight.w700),
        titleLarge: TextStyle(color: _ink, fontSize: 18, height: 1.3, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: _ink, fontSize: 15, height: 1.35, fontWeight: FontWeight.w600),
        titleSmall: TextStyle(color: _ink, fontSize: 13, height: 1.35, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(color: _ink, fontSize: 15, height: 1.5),
        bodyMedium: TextStyle(color: Color(0xFF405B6D), fontSize: 13, height: 1.45),
        bodySmall: TextStyle(color: _muted, fontSize: 11, height: 1.4),
        labelLarge: TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w700),
        labelMedium: TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w600),
        labelSmall: TextStyle(color: _muted, fontSize: 10, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: const Color(0x12142B40),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: _line, width: 1),
        ),
      ),
      iconTheme: const IconThemeData(color: Color(0xFF587488), size: 22),
      dividerTheme: const DividerThemeData(color: _line, thickness: 1, space: 1),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: theme.primaryColor,
        unselectedItemColor: const Color(0xFF91A3AE),
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: const TextStyle(fontFamily: 'Poppins', fontSize: 10, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontFamily: 'Poppins', fontSize: 10, fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: _pale,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
          fontFamily: 'Poppins',
          color: states.contains(WidgetState.selected) ? theme.primaryColor : _muted,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        )),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? theme.primaryColor : _muted,
          size: 23,
        )),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: theme.primaryColor,
        foregroundColor: Colors.white,
        elevation: 5,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFFF0F5F7),
        selectedColor: _pale,
        secondarySelectedColor: _pale,
        disabledColor: const Color(0xFFF4F6F7),
        labelStyle: const TextStyle(color: Color(0xFF344F60), fontFamily: 'Poppins', fontSize: 11, fontWeight: FontWeight.w600),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        titleTextStyle: const TextStyle(color: _ink, fontFamily: 'Poppins', fontSize: 20, fontWeight: FontWeight.w700),
        contentTextStyle: const TextStyle(color: _muted, fontFamily: 'Poppins', fontSize: 13, height: 1.5),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Colors.white,
        showDragHandle: true,
        dragHandleColor: Color(0xFFD5E7EE),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: Color(0xFF587488),
        textColor: _ink,
        contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        minVerticalPadding: 8,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: theme.primaryColor,
        unselectedLabelColor: _muted,
        indicatorColor: theme.primaryColor,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: 13),
        unselectedLabelStyle: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w500, fontSize: 13),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: theme.primaryColor,
        linearTrackColor: const Color(0xFFE8ECF5),
        circularTrackColor: const Color(0xFFE8ECF5),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? Colors.white : const Color(0xFFEDF2F5)),
        trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? theme.primaryColor : const Color(0xFFDCE6EB)),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? theme.primaryColor : Colors.transparent),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStateProperty.all(theme.primaryColor)),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF173348),
        contentTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Poppins', fontSize: 12, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: theme.primaryColor,
          foregroundColor: theme.onPrimaryColor,
          elevation: 0,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: roundedShape,
          textStyle: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: UiSizes.size_14),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: theme.primaryColor,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: roundedShape,
          textStyle: const TextStyle(fontFamily: 'Poppins', fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: theme.primaryColor,
          side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.35)),
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: roundedShape,
          textStyle: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: theme.primaryColor,
          textStyle: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF0F6F8),
        hintStyle: const TextStyle(color: _muted, fontFamily: 'Poppins', fontSize: 13),
        labelStyle: const TextStyle(color: _muted, fontFamily: 'Poppins', fontSize: 13),
        floatingLabelStyle: TextStyle(color: theme.primaryColor, fontWeight: FontWeight.w600),
        prefixIconColor: _muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: theme.primaryColor, width: 1.4)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: Color(0xFFD9485F))),
      ),
    );
  }

  static ThemeData setDarkTheme(ThemeModel theme) {
    const background = Color(0xFF0B1724);
    const panel = Color(0xFF122638);
    const raised = Color(0xFF19354A);
    const muted = Color(0xFFADC3D0);
    const border = Color(0xFF29495D);
    const accent = Color(0xFF31B8EC);
    const gold = Color(0xFFFFC247);

    final scheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: accent,
      onPrimary: const Color(0xFF062333),
      primaryContainer: const Color(0xFF164D69),
      onPrimaryContainer: Colors.white,
      secondary: const Color(0xFF77D8F5),
      onSecondary: const Color(0xFF062333),
      secondaryContainer: raised,
      onSecondaryContainer: Colors.white,
      tertiary: gold,
      onTertiary: const Color(0xFF392400),
      surface: background,
      onSurface: Colors.white,
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: const Color(0xFF0D1D2B),
      surfaceContainerLow: panel,
      surfaceContainer: panel,
      surfaceContainerHigh: raised,
      surfaceContainerHighest: const Color(0xFF21445A),
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: const Color(0xFF203B4C),
      error: const Color(0xFFFF7185),
      onError: Colors.white,
    );

    return ThemeData(
      fontFamily: 'Poppins',
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      colorScheme: scheme,
      extensions: const [ActivityStatusColors.dark, AchievementColors.dark],
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(color: Colors.white, fontFamily: 'Poppins', fontSize: 19, fontWeight: FontWeight.w700),
      ),
      textTheme: const TextTheme(
        displayLarge: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800),
        headlineLarge: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700),
        headlineMedium: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
        titleLarge: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(color: Colors.white, fontSize: 14, height: 1.5),
        bodyMedium: TextStyle(color: muted, fontSize: 12, height: 1.45),
        bodySmall: TextStyle(color: muted, fontSize: 11),
        labelLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        labelMedium: TextStyle(color: muted, fontWeight: FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: border, width: 0.8)),
      ),
      iconTheme: const IconThemeData(color: muted),
      dividerTheme: const DividerThemeData(color: border, thickness: 0.7),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: panel,
        selectedItemColor: accent,
        unselectedItemColor: muted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: panel,
        indicatorColor: const Color(0xFF1B526C),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.all(const TextStyle(color: muted, fontSize: 10, fontWeight: FontWeight.w600)),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(color: states.contains(WidgetState.selected) ? Colors.white : muted)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: Color(0xFF062333),
        elevation: 6,
        shape: StadiumBorder(),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: raised,
        selectedColor: const Color(0xFF1B526C),
        disabledColor: panel,
        labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontFamily: 'Poppins'),
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: Colors.white,
        unselectedLabelColor: muted,
        indicatorColor: accent,
        dividerColor: Colors.transparent,
        labelStyle: TextStyle(fontWeight: FontWeight.w700),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Poppins', fontSize: 20, fontWeight: FontWeight.w700),
        contentTextStyle: const TextStyle(color: muted, fontFamily: 'Poppins', fontSize: 13),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: panel,
        modalBackgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: border,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      ),
      listTileTheme: const ListTileThemeData(iconColor: muted, textColor: Colors.white),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent, linearTrackColor: raised, circularTrackColor: raised),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? accent : raised),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: const Color(0xFF062333), elevation: 0, minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)), textStyle: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: const Color(0xFF062333), elevation: 0, minimumSize: const Size(0, 50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)), textStyle: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: border), minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: raised,
        hintStyle: const TextStyle(color: muted, fontFamily: 'Poppins'),
        labelStyle: const TextStyle(color: muted, fontFamily: 'Poppins'),
        prefixIconColor: muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: accent, width: 1.4)),
      ),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: raised, contentTextStyle: const TextStyle(color: Colors.white, fontFamily: 'Poppins'), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    );
  }
}
