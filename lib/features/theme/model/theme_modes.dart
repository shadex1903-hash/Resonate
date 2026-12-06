import 'package:flutter/material.dart';
import 'package:resonate/features/achievements/model/achievement_colors.dart';
import 'package:resonate/features/activity_status/model/activity_status_colors.dart';
import 'package:resonate/features/theme/model/theme_model.dart';
import 'package:resonate/utils/ui_sizes.dart';

class ThemeModes {
  static ThemeData setLightTheme(ThemeModel theme) {
    return ThemeData(
      fontFamily: 'Poppins',
      scaffoldBackgroundColor: theme.surfaceColor,
      extensions: const [ActivityStatusColors.light, AchievementColors.light],
      useMaterial3: true,
      colorScheme: ColorScheme.light(
        brightness: Brightness.light,
        primary: theme.primaryColor,
        onPrimary: theme.onPrimaryColor,
        primaryContainer: const Color(0xFFDDF4FC),
        onPrimaryContainer: const Color(0xFF124B68),
        secondary: theme.secondaryColor,
        onSecondary: theme.onSecondaryColor,
        secondaryContainer: const Color(0xFFE5F6FC),
        onSecondaryContainer: const Color(0xFF23465A),
        tertiary: const Color(0xFFE2AD43),
        onTertiary: const Color(0xFF382A0B),
        surface: theme.surfaceColor,
        onSurface: theme.onSurfaceColor,
        surfaceTint: Colors.transparent,
        surfaceContainerHighest: const Color(0xFFEAF3F7),
        onSurfaceVariant: const Color(0xFF637B8B),
        outline: const Color(0xFFD5E5EC),
        outlineVariant: const Color(0xFFE6F0F4),
        error: const Color(0xFFD32F2F),
        onError: Colors.white,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 1,
        shadowColor: const Color(0x14182745),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFE9EDF5)),
        ),
      ),
      iconTheme: const IconThemeData(color: Color(0xFF587488)),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: theme.primaryColor,
        unselectedItemColor: const Color(0xFF8196A5),
        elevation: 0,
        type: BottomNavigationBarType.fixed,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: theme.primaryColor,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFFEAF3F7),
        selectedColor: const Color(0xFFDDF4FC),
        secondarySelectedColor: const Color(0xFFDDF4FC),
        labelStyle: const TextStyle(color: Color(0xFF344F60)),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(
          color: Color(0xFF172F42),
          fontFamily: 'Poppins',
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: const TextStyle(
          color: Color(0xFF607A8B),
          fontFamily: 'Poppins',
          fontSize: 14,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Colors.white,
        showDragHandle: true,
        dragHandleColor: Color(0xFFD5E7EE),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: Color(0xFF587488),
        textColor: Color(0xFF172F42),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: theme.primaryColor,
        unselectedLabelColor: const Color(0xFF8196A5),
        indicatorColor: theme.primaryColor,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFDDF4FC),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          TextStyle(
            color: states.contains(WidgetState.selected)
                ? theme.primaryColor
                : const Color(0xFF8196A5),
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: theme.primaryColor,
        linearTrackColor: const Color(0xFFE8ECF5),
        circularTrackColor: const Color(0xFFE8ECF5),
      ),
      appBarTheme: AppBarTheme(
        surfaceTintColor: Colors.transparent,
        backgroundColor: theme.surfaceColor,
        foregroundColor: theme.onSurfaceColor,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          color: Color(0xFF172F42),
          fontFamily: 'Poppins',
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Color(0xFF172F42)),
        titleMedium: TextStyle(color: Color(0xFF607A8B)),
      ),
      dividerTheme: const DividerThemeData(color: Color(0xFFD7EAF2), thickness: 0.8),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: theme.primaryColor,
          foregroundColor: theme.onPrimaryColor,
          fixedSize: const Size.fromHeight(48),
          textStyle: TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w500,
            fontSize: UiSizes.size_16,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: theme.primaryColor),
          fixedSize: const Size.fromHeight(48),
          textStyle: TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w500,
            fontSize: UiSizes.size_16,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: theme.primaryColor),
        ),
        fillColor: theme.secondaryColor,
        filled: true,
        prefixIconColor: theme.onSecondaryColor,
        hintStyle: TextStyle(color: theme.onSecondaryColor),
        labelStyle: TextStyle(color: theme.onSecondaryColor),
        floatingLabelStyle: TextStyle(color: theme.primaryColor),
        contentPadding: EdgeInsets.symmetric(
          horizontal: UiSizes.width_20,
          vertical: UiSizes.height_20,
        ),
      ),
    );
  }

  static ThemeData setDarkTheme(ThemeModel theme) {
    const background = Color(0xFF101D2C);
    const panel = Color(0xFF172B3C);
    const panelRaised = Color(0xFF203A4D);
    const muted = Color(0xFFB4CBD8);
    const border = Color(0xFF31566A);
    const violet = Color(0xFF13A9E8);
    const gold = Color(0xFFFFC247);

    final scheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: theme.primaryColor,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFF164D69),
      onPrimaryContainer: Colors.white,
      secondary: theme.secondaryColor,
      onSecondary: Colors.white,
      secondaryContainer: panelRaised,
      onSecondaryContainer: Colors.white,
      tertiary: gold,
      onTertiary: const Color(0xFF392400),
      surface: background,
      onSurface: Colors.white,
      surfaceTint: Colors.transparent,
      surfaceContainer: panel,
      surfaceContainerHigh: panelRaised,
      surfaceContainerHighest: const Color(0xFF294B60),
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: const Color(0xFF203B4C),
      error: const Color(0xFFFF5577),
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
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontFamily: 'Poppins',
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: panel,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: border, width: 0.8),
        ),
      ),
      iconTheme: const IconThemeData(color: muted),
      dividerTheme: const DividerThemeData(color: border, thickness: 0.7),
      textTheme: const TextTheme(
        displayLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        headlineMedium: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        titleLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(color: Colors.white),
        bodyMedium: TextStyle(color: muted),
        bodySmall: TextStyle(color: muted),
        labelLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        labelMedium: TextStyle(color: muted),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Color(0xFF142A3B),
        selectedItemColor: Color(0xFF51C9F0),
        unselectedItemColor: muted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF142A3B),
        indicatorColor: const Color(0xFF1B526C),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(color: muted, fontSize: 10, fontWeight: FontWeight.w600),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? Colors.white : muted,
        )),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: violet,
        foregroundColor: Colors.white,
        elevation: 8,
        shape: StadiumBorder(),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: panelRaised,
        selectedColor: violet,
        disabledColor: panel,
        labelStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        secondaryLabelStyle: const TextStyle(color: Colors.white),
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: Colors.white,
        unselectedLabelColor: muted,
        indicatorColor: violet,
        dividerColor: Colors.transparent,
        labelStyle: TextStyle(fontWeight: FontWeight.w700),
        unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w500),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
        contentTextStyle: const TextStyle(color: muted, fontSize: 14),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: panel,
        modalBackgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: border,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: muted,
        textColor: Colors.white,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: violet,
        linearTrackColor: panelRaised,
        circularTrackColor: panelRaised,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: violet,
          foregroundColor: Colors.white,
          elevation: 0,
          fixedSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: UiSizes.size_16),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: border),
          fixedSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w600, fontSize: UiSizes.size_16),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: panelRaised,
        hintStyle: const TextStyle(color: muted),
        labelStyle: const TextStyle(color: muted),
        prefixIconColor: muted,
        contentPadding: EdgeInsets.symmetric(horizontal: UiSizes.width_20, vertical: UiSizes.height_20),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: violet, width: 1.4)),
      ),
    );
  }
}
