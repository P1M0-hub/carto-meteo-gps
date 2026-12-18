import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Météo en 3D autour d'un point : relief, nuages, pluie ou neige qui
/// tombe, vent et température selon l'altitude, avec le météogramme de 5
/// jours. La page est une page web embarquée (assets/meteo3d/meteo3d.html,
/// MapLibre GL inclus) affichée dans une vue web ; elle charge elle-même
/// les prévisions Open-Meteo et les tuiles de relief.

/// La vue web n'existe que sur Android et iOS.
bool get meteo3dAvailable =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Page web complète : MapLibre inséré dans la page, point de départ donné
/// par [start].
Future<String> meteo3dHtml(LatLng point, String? name) async {
  final html = await rootBundle.loadString('assets/meteo3d/meteo3d.html');
  final css = await rootBundle.loadString('assets/meteo3d/maplibre-gl.css');
  final js = await rootBundle.loadString('assets/meteo3d/maplibre-gl.js');
  final start = jsonEncode({
    'lat': point.latitude,
    'lon': point.longitude,
    'name': ?name,
  });
  return html
      .replaceFirst(
        '<!--MAPLIBRE_CSS-->',
        '<style>$css</style>\n<script>window.SPOT_START=$start;</script>',
      )
      .replaceFirst('<!--MAPLIBRE_JS-->', '<script>$js</script>');
}

class Meteo3dPage extends StatefulWidget {
  const Meteo3dPage({super.key, required this.point, this.name});
  final LatLng point;
  final String? name;

  @override
  State<Meteo3dPage> createState() => _Meteo3dPageState();
}

class _Meteo3dPageState extends State<Meteo3dPage> {
  static const _base = 'https://spot.local/';
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(const Color(0xFF0A2540))
    ..setNavigationDelegate(
      NavigationDelegate(
        // Liens des crédits : ouverts dans le navigateur.
        onNavigationRequest: (r) {
          if (r.url.startsWith(_base) || r.url == 'about:blank') {
            return NavigationDecision.navigate;
          }
          launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication);
          return NavigationDecision.prevent;
        },
      ),
    );

  @override
  void initState() {
    super.initState();
    meteo3dHtml(
      widget.point,
      widget.name,
    ).then((h) => _web.loadHtmlString(h, baseUrl: _base));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0A2540),
    body: Stack(
      children: [
        SafeArea(child: WebViewWidget(controller: _web)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: IconButton.filled(
              tooltip: 'Retour',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xDD0A2540),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back),
            ),
          ),
        ),
      ],
    ),
  );
}
