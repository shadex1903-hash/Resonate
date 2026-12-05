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
        primaryContainer: const Color(0xFFE7ECFF),
        onPrimaryContainer: const Color(0xFF1C2D73),
        secondary: theme.secondaryColor,
        onSecondary: theme.onSecondaryColor,
        secondaryContainer: const Color(0xFFE8EDFA),
        onSecondaryContainer: const Color(0xFF273451),
        tertiary: const Color(0xFFE2AD43),
        onTertiary: const Color(0xFF382A0B),
        surface: theme.surfaceColor,
        onSurface: theme.onSurfaceColor,
        surfaceTint: Colors.transparent,
        surfaceContainerHighest: const Color(0xFFE9EDF6),
        onSurfaceVariant: const Color(0xFF66718A),
        outline: const Color(0xFFD9DFEC),
        outlineVariant: const Color(0xFFE8ECF4),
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
      iconTheme: const IconThemeData(color: Color(0xFF596783)),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: theme.primaryColor,
        unselectedItemColor: const Color(0xFF8993A8),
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
        backgroundColor: const Color(0xFFEEF1FA),
        selectedColor: const Color(0xFFE7ECFF),
        secondarySelectedColor: const Color(0xFFE7ECFF),
        labelStyle: const TextStyle(color: Color(0xFF34415E)),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: const TextStyle(
          color: Color(0xFF18213A),
          fontFamily: 'Poppins',
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: const TextStyle(
          color: Color(0xFF65708A),
          fontFamily: 'Poppins',
          fontSize: 14,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: Colors.white,
        showDragHandle: true,
        dragHandleColor: Color(0xFFD5DCEC),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: Color(0xFF596783),
        textColor: Color(0xFF18213A),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: theme.primaryColor,
        unselectedLabelColor: const Color(0xFF8993A8),
        indicatorColor: theme.primaryColor,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFE7ECFF),
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          TextStyle(
            color: states.contains(WidgetState.selected)
                ? theme.primaryColor
                : const Color(0xFF8993A8),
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
          color: Color(0xFF18213A),
          fontFamily: 'Poppins',
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Colors.black),
        titleMedium: TextStyle(color: Colors.black54),
      ),
      dividerTheme: const DividerThemeData(color: Colors.black54),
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
    const background = Color(0xFF050719);
    const panel = Color(0xFF101633);
    const panelRaised = Color(0xFF171F43);
    const muted = Color(0xFF9AA6D0);
    const border = Color(0xFF293565);
    const violet = Color(0xFF7138FF);
    const gold = Color(0xFFFFC64A);

    final scheme = ColorScheme.dark(
      brightness: Brightness.dark,
      primary: theme.primaryColor,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFF392078),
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
      surfaceContainerHighest: const Color(0xFF202B58),
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: const Color(0xFF1D2853),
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
        backgroundColor: Color(0xFF090D25),
        selectedItemColor: Color(0xFFB68CFF),
        unselectedItemColor: muted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF090D25),
        indicatorColor: const Color(0xFF30205F),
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
