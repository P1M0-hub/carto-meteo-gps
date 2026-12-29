import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Navigateur de la version web. `installed` : Spot est ouvert depuis son
/// icône sur l'écran d'accueil, et non dans un onglet.
({String userAgent, int touchPoints, bool installed})? browserInfo() {
  final nav = web.window.navigator;
  // Propriété propre à Safari sur iPhone et iPad.
  final ios = (nav as JSObject).getProperty<JSAny?>('standalone'.toJS);
  return (
    userAgent: nav.userAgent,
    touchPoints: nav.maxTouchPoints,
    installed:
        ios.dartify() == true ||
        web.window.matchMedia('(display-mode: standalone)').matches,
  );
}
