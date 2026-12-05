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
    return ThemeData(
      fontFamily: 'Poppins',
      scaffoldBackgroundColor: theme.surfaceColor,
      extensions: const [ActivityStatusColors.dark, AchievementColors.dark],
      colorScheme: ColorScheme.dark(
        brightness: Brightness.dark,
        primary: theme.primaryColor,
        onPrimary: theme.onPrimaryColor,
        secondary: theme.secondaryColor,
        onSecondary: theme.onSecondaryColor,
        surface: theme.surfaceColor,
        onSurface: theme.onSurfaceColor,
        surfaceTint: Colors.transparent,

        surfaceContainerHighest: const Color(0xFF424242),
        onSurfaceVariant: const Color(0xFFBDBDBD),
        error: const Color(0xFFE53935),
        onError: Colors.white,

        secondaryContainer: const Color(0xFF616161),
      ),
      appBarTheme: AppBarTheme(
        surfaceTintColor: Colors.transparent,
        backgroundColor: theme.surfaceColor,
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Colors.white),
        titleMedium: TextStyle(color: Colors.white54),
      ),
      dividerTheme: const DividerThemeData(color: Colors.white54),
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
}
