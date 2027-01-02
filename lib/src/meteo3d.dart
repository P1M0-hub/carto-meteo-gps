import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'country_grid.dart';
import 'meteo3d_bridge.dart';
import 'meteo3d_frame.dart'
    if (dart.library.js_interop) 'meteo3d_frame_web.dart';
import 'logos.dart';
import 'place_actions.dart';
import 'settings.dart' show SpotMode;
import 'satellite_snow.dart' show askSatelliteUpdate;
import 'weather.dart';

/// Météo en 3D autour d'un point : relief, nuages, pluie ou neige qui
/// tombe, vent et température selon l'altitude, avec le météogramme de 5
/// jours. La page est une page web embarquée (assets/meteo3d/meteo3d.html,
/// MapLibre GL inclus) affichée dans une vue web ; elle charge elle-même
/// les prévisions Open-Meteo et les tuiles de relief.

/// Android et iOS : vue web dans l'appli. Spot web : la page du site
/// (…/meteo3d/), hébergée avec l'appli, dans un cadre.
bool get meteo3dAvailable =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// Mode automatique de la vue 3D, hors des pays Pimotatique : un seul modèle,
/// celui qu'Open-Meteo juge le meilleur sur place. Environ 110 appels par
/// ouverture ; le mode Automatique de Spot, avec tous ses modèles, en
/// demanderait plus de 1 000, au-delà du quota de 600 à la minute.
const autoLight3d = WeatherModel(
  'auto_light',
  'Automatique léger',
  'Le meilleur modèle selon le lieu',
  chain: ['best_match'],
);

/// Choix proposés dans la vue 3D : les compilations de Spot, puis chaque
/// modèle seul (les modèles activés dans les réglages).
List<WeatherModel> get models3d => modelMode.value == ModelMode.raw
    ? enabledModels
    : [
        for (final c in modelCountries)
          if (enabledCountries.value.contains(c.code) ||
              modelMode.value == ModelMode.auto ||
              selectedModel.value.id == 'pimo_${c.code}')
            c.model,
        autoLight3d,
        for (final m in weatherModels)
          // best_match : c'est déjà « Automatique léger ».
          if (m.id != 'best_match' && enabledModelIds.value.contains(m.id)) m,
      ];

/// Choix de départ de la vue 3D : en France, Suisse, Italie, Autriche et
/// Norvège, le Pimotatique choisi dans Spot (celui du pays en mode
/// Automatique) ; ailleurs, [autoLight3d].
WeatherModel model3dAt(LatLng p) {
  if (modelMode.value == ModelMode.raw) return selectedModel.value;
  final country = pimoCountryAt(p);
  if (country == null) return autoLight3d;
  return modelMode.value == ModelMode.auto
      ? modelById('pimo_$country')
      : selectedModel.value;
}

/// Modèles proposés dans la page 3D (menu « Modèle ») : voir [models3d].
List<Map<String, Object>> meteo3dSources() => [
  for (final m in models3d)
    {
      'id': m.id,
      'name': m.name,
      if (modelMode.value != ModelMode.raw)
        'group': m.isCompiled ? 'Plusieurs modèles' : 'Un seul modèle',
      'models': m.requestModels,
      // Noms lisibles des modèles, pour la situation des sources.
      'names': [
        for (final id in m.requestModels)
          weatherModels.where((w) => w.id == id).firstOrNull?.name ?? id,
      ],
    },
];

/// Adresse de la page 3D dans Spot web, relative au site de l'appli.
String meteo3dWebUrl(LatLng point, String? name, SpotMode mode) => Uri(
  path: 'meteo3d/',
  queryParameters: {
    'lat': point.latitude.toStringAsFixed(4),
    'lon': point.longitude.toStringAsFixed(4),
    'nom': ?name,
    if (!mode.showsSnow) 'neige': '0',
    'modeles': model3dAt(point).requestModels.join(','),
    'source': model3dAt(point).id,
    'sources': base64Url.encode(utf8.encode(jsonEncode(meteo3dSources()))),
  },
).toString();

/// Page web complète : MapLibre inséré dans la page, point de départ donné
/// par [start]. Hors du mode Neige, la neige au sol n'est pas proposée.
Future<String> meteo3dHtml(LatLng point, String? name, SpotMode mode) async {
  final html = await rootBundle.loadString('assets/meteo3d/meteo3d.html');
  final css = await rootBundle.loadString('assets/meteo3d/maplibre-gl.css');
  final js = await rootBundle.loadString('assets/meteo3d/maplibre-gl.js');
  final start = jsonEncode({
    'lat': point.latitude,
    'lon': point.longitude,
    'name': ?name,
    'snow': mode.showsSnow,
    'models': model3dAt(point).requestModels,
    'source': model3dAt(point).id,
    'sources': meteo3dSources(),
  });
  return html
      .replaceFirst(
        '<!--MAPLIBRE_CSS-->',
        '<style>$css</style>\n<script>window.SPOT_START=$start;</script>',
      )
      .replaceFirst(
        '<!--SPOT_RULES-->',
        '<script>window.SPOT_RAIN_SNOW=${jsonEncode(rainSnowRule)};</script>',
      )
      .replaceFirst('<!--MAPLIBRE_JS-->', '<script>$js</script>');
}

class Meteo3dPage extends StatefulWidget {
  const Meteo3dPage({
    super.key,
    required this.point,
    required this.mode,
    this.name,
    this.onGram,
  });
  final LatLng point;
  final SpotMode mode;
  final String? name;

  /// Bouton météogramme à côté du retour. Absent : la 3D a été ouverte
  /// depuis le météogramme, le bouton y revient simplement.
  final VoidCallback? onGram;

  @override
  State<Meteo3dPage> createState() => _Meteo3dPageState();
}

class _Meteo3dPageState extends State<Meteo3dPage> {
  static const _base = 'https://spot.local/';
  // Créée seulement hors navigateur (pas de vue web dans Spot web).
  late final WebViewController _web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(const Color(0xFF0A2540))
    // Demandes de la page (enneigement satellite, radar) : Spot répond.
    ..addJavaScriptChannel(
      'SpotBridge',
      onMessageReceived: (m) async {
        final a = await meteo3dAnswer(
          m.message,
          askSnow: (checked) async =>
              mounted && await askSatelliteUpdate(context, checked),
        );
        if (!mounted) return;
        await _web.runJavaScript(
          'window.spotReply && spotReply(${jsonEncode(a)})',
        );
      },
    )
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
    if (kIsWeb) return;
    meteo3dHtml(
      widget.point,
      widget.name,
      widget.mode,
    ).then((h) => _web.loadHtmlString(h, baseUrl: _base));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF0A2540),
    body: Stack(
      children: [
        SafeArea(
          child: kIsWeb
              ? meteo3dFrame(
                  meteo3dWebUrl(widget.point, widget.name, widget.mode),
                )
              : WebViewWidget(controller: _web),
        ),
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
        // À côté du retour : le météogramme du même lieu.
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(62, 11, 8, 8),
            child: Tooltip(
              message: 'Météogramme',
              child: GestureDetector(
                onTap: widget.onGram ?? () => Navigator.of(context).maybePop(),
                child: const RoundBadge(
                  size: 42,
                  child: LogoIcon(ViewLogo.gram, size: 29),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
