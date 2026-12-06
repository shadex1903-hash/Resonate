import 'package:flutter/material.dart';
import 'package:resonate/features/theme/model/theme_model.dart';

class ThemeList {
  // BlindID referansli ALPHA renkleri: mavi/turkuaz, beyaz ve lacivert.
  static const ThemeModel alphaTheme = ThemeModel(
    name: "ALPHA",
    primaryColor: Color(0xFF13A9E8),
    onPrimaryColor: Colors.white,
    secondaryColor: Color(0xFFEAF7FC),
    onSecondaryColor: Color(0xFF52677A),
    surfaceColor: Colors.white,
    onSurfaceColor: Color(0xFF17243A),
    themeMode: ThemeMode.light,
  );

  static const List<ThemeModel> themesList = [alphaTheme];

  static ThemeModel getThemeModel(String themeName) => alphaTheme;
}
