import 'package:flutter/material.dart';
import 'package:resonate/features/theme/model/theme_model.dart';

class ThemeList {
  // ALPHA'nın marka teması tüm uygulamada sabittir.
  static const ThemeModel alphaTheme = ThemeModel(
    name: "ALPHA",
    primaryColor: Color(0xFF8B2BFF),
    onPrimaryColor: Colors.white,
    secondaryColor: Color(0xFF1B1230),
    onSecondaryColor: Color(0xFFA99BBE),
    surfaceColor: Color(0xFF080511),
    onSurfaceColor: Colors.white,
    themeMode: ThemeMode.dark,
  );

  static const List<ThemeModel> themesList = [alphaTheme];

  static ThemeModel getThemeModel(String themeName) => alphaTheme;
}