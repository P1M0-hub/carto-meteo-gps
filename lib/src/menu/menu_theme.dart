import 'package:material_ui/material_ui.dart';

import '../spot_brand.dart';

/// Noir et jaune : le menu, les réglages et les pages qu'ils ouvrent.
ThemeData menuTheme() => ThemeData(
  brightness: Brightness.dark,
  colorScheme: ColorScheme.fromSeed(
    seedColor: spotYellow,
    brightness: Brightness.dark,
  ).copyWith(primary: spotYellow, onPrimary: Colors.black),
  scaffoldBackgroundColor: Colors.black,
);
