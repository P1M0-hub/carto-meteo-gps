import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

/// Spot web : la page 3D du site (…/meteo3d/) dans un cadre, sans quitter
/// l'appli.
Widget meteo3dFrame(String url) {
  final type = 'spot-meteo3d-${url.hashCode}';
  ui_web.platformViewRegistry.registerViewFactory(
    type,
    (int _) => web.HTMLIFrameElement()
      ..src = url
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%'
      ..allow = 'fullscreen',
  );
  return HtmlElementView(viewType: type);
}
