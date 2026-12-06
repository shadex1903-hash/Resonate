import 'package:flutter/material.dart';
import 'package:resonate/features/theme/model/theme_model.dart';

class ThemeList {
  // ALPHA'nin mavi/turkuaz kimligi korunurken mevcut tema secenekleri sunulur.
  static const List<ThemeModel> themesList = [
    ThemeModel(
      name: "Classic",
      primaryColor: Color(0xFF13A9E8),
      onPrimaryColor: Colors.white,
      secondaryColor: Color(0xFFEAF7FC),
      onSecondaryColor: Color(0xFF52677A),
      surfaceColor: Colors.white,
      onSurfaceColor: Color(0xFF17243A),
      themeMode: ThemeMode.light,
    ),
    ThemeModel(
      name: "Time",
      primaryColor: Color(0xFF24BDEB),
      onPrimaryColor: Colors.white,
      secondaryColor: Color(0xFF164D69),
      onSecondaryColor: Colors.white70,
      surfaceColor: Color(0xFF101D2C),
      onSurfaceColor: Colors.white,
      themeMode: ThemeMode.dark,
    ),
    ThemeModel(
      name: "Vintage",
      primaryColor: Color(0xFF1688B8),
      onPrimaryColor: Colors.white,
      secondaryColor: Color(0xFFE5F3F8),
      onSecondaryColor: Color(0xFF405A6B),
      surfaceColor: Colors.white,
      onSurfaceColor: Color(0xFF17243A),
      themeMode: ThemeMode.light,
    ),
    ThemeModel(
      name: "Amber",
      primaryColor: Color(0xFFFFB547),
      onPrimaryColor: Color(0xFF382A0B),
      secondaryColor: Color(0xFF203A4D),
      onSecondaryColor: Colors.white70,
      surfaceColor: Color(0xFF101D2C),
      onSurfaceColor: Colors.white,
      themeMode: ThemeMode.dark,
    ),
    ThemeModel(
      name: "Forest",
      primaryColor: Color(0xFF16A6A0),
      onPrimaryColor: Colors.white,
      secondaryColor: Color(0xFFE4F5F2),
      onSecondaryColor: Color(0xFF365E5A),
      surfaceColor: Colors.white,
      onSurfaceColor: Color(0xFF17243A),
      themeMode: ThemeMode.light,
    ),
    ThemeModel(
      name: "Cream",
      primaryColor: Color(0xFF52B9D5),
      onPrimaryColor: Colors.white,
      secondaryColor: Color(0xFF294B60),
      onSecondaryColor: Colors.white70,
      surfaceColor: Color(0xFF172B3C),
      onSurfaceColor: Colors.white,
      themeMode: ThemeMode.dark,
    ),
  ];

  static ThemeModel getThemeModel(String themeName) {
    for (final themeModel in themesList) {
      if (themeModel.name.toLowerCase() == themeName.toLowerCase()) {
        return themeModel;
      }
    }
    return themesList.first;
  }
}
