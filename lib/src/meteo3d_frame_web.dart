import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'meteo3d_bridge.dart';

var _listening = false;

/// Demandes de la page 3D (enneigement satellite, radar), reçues par
/// message et renvoyées au cadre qui les a faites.
void _listen() {
  if (_listening) return;
  _listening = true;
  web.window.addEventListener(
    'message',
    ((web.MessageEvent e) {
      final d = e.data.dartify();
      if (d is! Map || d['spot3d'] is! String) return;
      final src = e.source;
      meteo3dAnswer(d['spot3d'] as String).then((a) {
        if (src == null) return;
        (src as web.Window).postMessage({'spot3dReply': a}.jsify(), '*'.toJS);
      });
    }).toJS,
  );
}

/// Spot web : la page 3D du site (…/meteo3d/) dans un cadre, sans quitter
/// l'appli.
Widget meteo3dFrame(String url) {
  _listen();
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
