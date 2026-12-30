import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'v3.dart';

/// Face en 3D autour d'un point nommé ou touché sur la carte : relief précis
/// de l'IGN, neige simulée, pentes en couleur, ligne de descente. Aucune
/// trace GPS n'est nécessaire. La page (assets/faces3d) est fabriquée depuis
/// tool/faces3d ; elle charge elle-même le relief et la photo.

/// À l'essai : Spot V3 test seulement, sur Android.
bool get faces3dAvailable =>
    isV3 && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Page web complète, avec le point de départ.
Future<String> faces3dHtml(LatLng point, String? name) async {
  final html = await rootBundle.loadString('assets/faces3d/faces3d.html');
  final js = await rootBundle.loadString('assets/faces3d/faces3d.js');
  // « < » échappé : un nom de lieu ne peut pas fermer la balise script.
  final start = jsonEncode({
    'lat': point.latitude,
    'lon': point.longitude,
    'name': ?name,
  }).replaceAll('<', r'\u003c');
  return html.replaceFirst(
    '<!--FACES_JS-->',
    '<script>window.SPOT_START=$start;</script>\n'
        '<script>${js.replaceAll('</script', r'<\/script')}</script>',
  );
}

/// Ouvre la face en 3D du point.
void openFaces3d(BuildContext context, LatLng point, String? name) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Faces3dPage(point: point, name: name),
      ),
    );

class Faces3dPage extends StatefulWidget {
  const Faces3dPage({super.key, required this.point, this.name});
  final LatLng point;
  final String? name;

  @override
  State<Faces3dPage> createState() => _Faces3dPageState();
}

class _Faces3dPageState extends State<Faces3dPage> {
  static const _base = 'https://spot.local/';
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(const Color(0xFF0A2540))
    ..setNavigationDelegate(
      NavigationDelegate(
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
    faces3dHtml(widget.point, widget.name).then((h) {
      if (mounted) _web.loadHtmlString(h, baseUrl: _base);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0A2540),
    body: SafeArea(
      child: Stack(
        children: [
          WebViewWidget(controller: _web),
          Padding(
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
        ],
      ),
    ),
  );
}
