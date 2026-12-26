import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'om_cache.dart';
import 'spot_server.dart';
import 'weather.dart';

/// Données du mode Neige : risque d'avalanche (EAWS), webcams (Windy),
/// ensoleillement journalier (Open-Meteo) et vues de la hauteur de neige.

Future<dynamic> _getJson(
  Uri uri, {
  Map<String, String>? headers,
  String source = 'Le serveur',
}) async {
  final res = await http
      .get(uri, headers: headers)
      .timeout(const Duration(seconds: 25));
  if (res.statusCode == 429) {
    throw Exception('$source : trop de demandes, réessayez plus tard');
  }
  if (res.statusCode != 200) {
    String reason = '';
    try {
      final j = jsonDecode(res.body);
      if (j is Map) reason = '${j['reason'] ?? j['message'] ?? ''}';
    } catch (_) {}
    throw Exception('$source a répondu ${res.statusCode} $reason'.trim());
  }
  return jsonDecode(utf8.decode(res.bodyBytes));
}

double _num(dynamic v) => v is num ? v.toDouble() : double.nan;

// ---------------------------------------------------------------------------
// Risque d'avalanche : bulletins officiels (Météo-France BRA et SLF) publiés
// au format commun EAWS. Données libres, sans clé :
// - niveaux : https://static.avalanche.report/eaws_bulletins/
// - contours des massifs : https://regions.avalanches.org/

class AvalancheRegion {
  AvalancheRegion(this.id, this.polygons);
  final String id;

  /// Chaque polygone : contour extérieur puis trous éventuels.
  final List<List<List<LatLng>>> polygons;

  bool contains(LatLng p) {
    for (final rings in polygons) {
      if (rings.isEmpty || !_inRing(p, rings.first)) continue;
      if (rings.skip(1).any((h) => _inRing(p, h))) continue;
      return true;
    }
    return false;
  }
}

bool _inRing(LatLng p, List<LatLng> ring) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
        p.longitude <
            (b.longitude - a.longitude) *
                    (p.latitude - a.latitude) /
                    (b.latitude - a.latitude) +
                a.longitude) {
      inside = !inside;
    }
  }
  return inside;
}

/// Niveaux d'un jour : clé = identifiant du massif, avec les suffixes EAWS
/// (":high", ":low", ":am", ":pm"…).
class AvalancheDay {
  AvalancheDay(this.date, this.ratings);
  final DateTime date;
  final Map<String, int> ratings;

  int level(String id) => ratings[id] ?? 0;
  bool get hasData => ratings.values.any((v) => v > 0);
}

class AvalancheData {
  AvalancheData(this.regions, this.names, this.days);
  final List<AvalancheRegion> regions;
  final Map<String, String> names;
  final List<AvalancheDay> days;

  AvalancheRegion? regionAt(LatLng p) {
    for (final r in regions) {
      if (r.contains(p)) return r;
    }
    return null;
  }
}

/// Couleurs officielles de l'échelle européenne du risque d'avalanche.
const avalancheLevelColors = {
  1: Color(0xFFCCFF66),
  2: Color(0xFFFFFF00),
  3: Color(0xFFFF9900),
  4: Color(0xFFFF0000),
  5: Color(0xFF8B0000),
};

const avalancheLevelNames = {
  1: 'faible',
  2: 'limité',
  3: 'marqué',
  4: 'fort',
  5: 'très fort',
};

/// Zone alpine couverte : France, Suisse, Italie (Alpes), Autriche,
/// Bavière et Slovénie. Chaque code est un fichier de contours EAWS.
const _avalancheRegionFiles = [
  'FR',
  'CH',
  'IT-21', // Piémont
  'IT-23', // Vallée d'Aoste
  'IT-25', // Lombardie
  'IT-32-BZ', // Haut-Adige
  'IT-32-TN', // Trentin
  'IT-34', // Vénétie
  'IT-36', // Frioul
  'AT-02', // Carinthie
  'AT-03', // Basse-Autriche
  'AT-04', // Haute-Autriche
  'AT-05', // Salzbourg
  'AT-06', // Styrie
  'AT-07', // Tyrol
  'AT-08', // Vorarlberg
  'DE-BY', // Bavière
  'SI', // Slovénie
];

/// Préfixes des massifs retenus dans les niveaux de danger.
bool _inAlpineZone(String id) =>
    _avalancheRegionFiles.any((c) => id == c || id.startsWith('$c-'));

/// Fichier EAWS (contours et bulletins) qui contient le massif, sinon null.
String? avalancheRegionFile(String regionId) {
  for (final c in _avalancheRegionFiles) {
    if (regionId == c || regionId.startsWith('$c-')) return c;
  }
  return null;
}

/// Vrai pour les massifs publiés ensemble sur avalanche.report : Tyrol,
/// Haut-Adige, Trentin et, depuis l'hiver 2025-2026, Carinthie.
bool avalancheEuregio(String regionId) => const {
  'AT-02',
  'AT-07',
  'IT-32-BZ',
  'IT-32-TN',
}.contains(avalancheRegionFile(regionId));

/// Page du service officiel, ouverte sur le massif quand le site le permet
/// (Suisse et avalanche.report). Pour la France, voir aussi avalanchePdfUrl.
String avalancheBulletinUrl(String regionId) {
  bool p(String c) => regionId == c || regionId.startsWith('$c-');
  if (p('FR')) return 'https://meteofrance.com/meteo-montagne';
  if (p('CH')) {
    return 'https://whiterisk.ch/fr/conditions/bulletin?regionId=$regionId';
  }
  if (avalancheEuregio(regionId)) {
    return 'https://avalanche.report/bulletin/latest?region=$regionId';
  }
  if (p('AT-03')) return 'https://www.lawinenwarndienst-niederoesterreich.at';
  if (p('AT-04')) return 'https://oberoesterreich.avalanche-warnings.eu';
  if (p('AT-05')) return 'https://lawine.salzburg.at';
  if (p('AT-06')) return 'https://www.lawine-steiermark.at';
  if (p('AT-08')) return 'https://warnung.vorarlberg.at';
  if (p('IT')) return 'https://bollettini.aineva.it';
  if (p('DE-BY')) return 'https://lawinenwarndienst.bayern.de';
  if (p('SI')) {
    return 'https://meteo.arso.gov.si/met/en/weather/bulletin/mountain/avalanche/bulletin/';
  }
  return 'https://www.avalanches.org';
}

/// Nom du service qui publie le bulletin.
String avalancheProvider(String regionId) {
  bool p(String c) => regionId == c || regionId.startsWith('$c-');
  if (p('FR')) return 'Météo-France (BRA)';
  if (p('CH')) return 'SLF (whiterisk)';
  if (avalancheEuregio(regionId)) {
    return 'Euregio (avalanche.report)';
  }
  if (p('AT')) return 'service autrichien du Land';
  if (p('IT')) return 'AINEVA';
  if (p('DE-BY')) return 'Lawinenwarndienst Bayern';
  if (p('SI')) return 'ARSO';
  return 'EAWS';
}

List<AvalancheRegion>? _regionsCache;
Map<String, String>? _namesCache;

List<List<List<LatLng>>> _parseGeometry(Map<String, dynamic> g) {
  List<LatLng> ring(List r) => [
    for (final c in r) LatLng(_num(c[1]), _num(c[0])),
  ];
  List<List<LatLng>> poly(List p) => [for (final r in p) ring(r as List)];
  final coords = g['coordinates'] as List;
  return switch (g['type']) {
    'Polygon' => [poly(coords)],
    'MultiPolygon' => [for (final p in coords) poly(p as List)],
    _ => const [],
  };
}

/// Massifs d'un fichier de contours EAWS. Les anciens découpages (avec une
/// date de fin passée) sont écartés.
List<AvalancheRegion> parseAvalancheRegions(dynamic j, {DateTime? now}) {
  if (j is! Map) return const [];
  final today = now ?? DateTime.now();
  return [
    for (final f in (j['features'] as List?) ?? const [])
      if (f is Map &&
          f['geometry'] is Map &&
          (DateTime.tryParse('${f['properties']?['end_date']}')
                  ?.isAfter(today) ??
              true))
        AvalancheRegion(
          '${f['properties']['id']}',
          _parseGeometry((f['geometry'] as Map).cast<String, dynamic>()),
        ),
  ];
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

Future<AvalancheDay?> _fetchDay(DateTime day) async {
  final d = _date(day);
  try {
    final j = await _getJson(
      Uri.https(
        'static.avalanche.report',
        '/eaws_bulletins/$d/$d.ratings.json',
      ),
      source: 'EAWS',
    );
    final m = (j as Map)['maxDangerRatings'] as Map? ?? const {};
    final ratings = <String, int>{
      for (final e in m.entries)
        if (_inAlpineZone('${e.key}'.split(':').first))
          '${e.key}': (e.value as num?)?.toInt() ?? 0,
    };
    final out = AvalancheDay(DateTime(day.year, day.month, day.day), ratings);
    return out.hasData ? out : null;
  } catch (_) {
    return null;
  }
}

/// Bulletins du jour et, s'ils sont déjà publiés (vers 16-17 h), du
/// lendemain.
Future<AvalancheData> fetchAvalanche() async {
  if (_regionsCache == null) {
    final files = await Future.wait([
      for (final c in _avalancheRegionFiles)
        _getJson(
          Uri.https(
            'regions.avalanches.org',
            '/micro-regions/${c}_micro-regions.geojson.json',
          ),
          source: 'EAWS',
        ).catchError((_) => null),
    ]);
    if (files.every((j) => j == null)) {
      throw Exception('Contours des massifs indisponibles (EAWS).');
    }
    _regionsCache = [for (final j in files) ...parseAvalancheRegions(j)];
  }
  if (_namesCache == null) {
    try {
      final j = await _getJson(
        Uri.https('regions.avalanches.org', '/micro-regions_names/fr.json'),
        source: 'EAWS',
      );
      _namesCache = {
        for (final e in (j as Map).entries) '${e.key}': '${e.value}',
      };
    } catch (_) {
      _namesCache = const {};
    }
  }
  final today = DateTime.now();
  final results = await Future.wait([
    _fetchDay(today.subtract(const Duration(days: 1))),
    _fetchDay(today),
    _fetchDay(today.add(const Duration(days: 1))),
  ]);
  // Hier ne sert que si le bulletin du jour n'est pas encore là.
  final days = <AvalancheDay>[
    if (results[1] == null && results[0] != null) results[0]!,
    if (results[1] != null) results[1]!,
    if (results[2] != null) results[2]!,
  ];
  if (days.isEmpty) {
    throw Exception('Aucun bulletin d\'avalanche disponible pour l\'instant.');
  }
  return AvalancheData(_regionsCache!, _namesCache!, days);
}

// ---------------------------------------------------------------------------
// Webcams : API Windy Webcams v3 (clé gratuite).

class Webcam {
  Webcam({
    required this.id,
    required this.title,
    required this.position,
    this.preview,
    this.thumbnail,
    this.updated,
    String? pageUrl,
    this.providerUrl,
  }) : pageUrl = pageUrl ?? 'https://www.windy.com/webcams/$id';
  final String id;
  final String title;
  final LatLng position;

  /// Page de la webcam sur Windy.
  final String pageUrl;

  /// Site de l'exploitant de la webcam, quand Windy le connaît.
  final String? providerUrl;
  final String? preview;
  final String? thumbnail;
  final DateTime? updated;
}

/// Dernière erreur de clé, pour afficher un message clair.
class WindyKeyMissing implements Exception {
  @override
  String toString() => 'Clé Windy manquante';
}

String? _str(dynamic v) => v is String && v.isNotEmpty ? v : null;

/// Lien web (http ou https) ; toute autre adresse est ignorée.
String? _webUrl(dynamic v) {
  final u = Uri.tryParse(_str(v)?.trim() ?? '');
  if (u == null || u.host.isEmpty) return null;
  return u.isScheme('https') || u.isScheme('http') ? '$u' : null;
}

Webcam? parseWebcam(Map j) {
  final loc = j['location'] as Map?;
  if (loc == null) return null;
  final lat = _num(loc['latitude']), lon = _num(loc['longitude']);
  if (lat.isNaN || lon.isNaN) return null;
  final cur = (j['images'] as Map?)?['current'] as Map?;
  final day = (j['images'] as Map?)?['daylight'] as Map?;
  final urls = j['urls'] as Map?;
  final upd = j['lastUpdatedOn'];
  return Webcam(
    id: '${j['webcamId'] ?? j['id']}',
    title: '${j['title'] ?? 'Webcam'}',
    position: LatLng(lat, lon),
    preview: _str(cur?['preview']) ?? _str(day?['preview']),
    thumbnail: _str(cur?['thumbnail']) ?? _str(day?['thumbnail']),
    updated: upd is String ? DateTime.tryParse(upd)?.toLocal() : null,
    pageUrl: _webUrl(urls?['detail']),
    providerUrl: _webUrl(urls?['provider']),
  );
}

/// Webcams de la zone visible (50 au plus, les plus populaires d'abord).
Future<List<Webcam>> fetchWebcams({
  required LatLng southWest,
  required LatLng northEast,
  required String apiKey,
}) async {
  // Sans clé personnelle : via le serveur Spot (version web), qui a la sienne.
  final viaServer = apiKey.isEmpty && serverHas('webcams');
  if (apiKey.isEmpty && !viaServer) throw WindyKeyMissing();
  String f(double v) => v.toStringAsFixed(4);
  final bbox =
      '${f(northEast.latitude)},${f(northEast.longitude)},'
      '${f(southWest.latitude)},${f(southWest.longitude)}';
  final uri = viaServer
      ? serverUri('windy', {'bbox': bbox})
      : Uri.https('api.windy.com', '/webcams/api/v3/webcams', {
          'bbox': bbox,
          'limit': '50',
          'include': 'images,location,urls',
          'lang': 'fr',
        });
  final j = await _getJson(
    uri,
    headers: viaServer ? null : {'x-windy-api-key': apiKey},
    source: 'Windy',
  );
  final list = j is List ? j : ((j as Map)['webcams'] as List? ?? const []);
  return [for (final w in list.whereType<Map>()) ?parseWebcam(w)];
}

// ---------------------------------------------------------------------------
// Hauteur de neige : la vue choisie dans le bandeau (snow_maps.dart et
// satellite_snow.dart).

enum SnowView {
  depth('hauteur', 'Hauteur de neige'),
  zones('zones', 'Neige par zone'),
  relative('relative', 'Hauteur relative'),
  satellite('copernicus', 'Vue satellite Copernicus');

  const SnowView(this.id, this.label);

  /// Identifiant gardé dans les préférences.
  final String id;
  final String label;

  /// Les anciennes sources (modèles d'Open-Meteo) deviennent [depth].
  static SnowView of(String? id) => id == null
      ? satellite
      : values.firstWhere((v) => v.id == id, orElse: () => depth);
}

// ---------------------------------------------------------------------------
// Ensoleillement journalier : durée d'ensoleillement / durée du jour.

const sunshineModel = WeatherModel(
  'best_match',
  'Open-Meteo',
  'Meilleur modèle disponible',
);

Future<WeatherGrid> fetchSunshineGrid({
  required LatLng southWest,
  required LatLng northEast,
}) => fetchDailyGrid(
  southWest: southWest,
  northEast: northEast,
  field: WeatherField.sunshine,
);

/// Grille journalière : ensoleillement (%) ou neige fraîche (cm/jour, avec
/// les 2 jours passés).
Future<WeatherGrid> fetchDailyGrid({
  required LatLng southWest,
  required LatLng northEast,
  required WeatherField field,
  WeatherModel? model,
  int cols = 12,
  int rows = 10,
}) async {
  final sun = field == WeatherField.sunshine;
  final m = model ?? sunshineModel;
  final g = gridLattice(southWest, northEast, cols: cols, rows: rows);
  final centers = g.centers;
  final dLat = g.dLat, dLon = g.dLon;
  final models = m.requestModels;
  final list = await omFetch(
    points: centers,
    params: {
      'daily': sun ? 'sunshine_duration,daylight_duration' : 'snowfall_sum',
      'timezone': 'Europe/Paris',
      'forecast_days': sun ? '7' : '5',
      if (!sun) 'past_days': '2',
    },
    models: models,
  );
  List<DateTime>? times;
  final cells = <GridCell>[];
  for (var n = 0; n < list.length && n < centers.length; n++) {
    final d = (list[n]['daily'] as Map?)?.cast<String, dynamic>() ?? const {};
    final t = (d['time'] as List?)?.cast<String>() ?? const [];
    times ??= [for (final s in t) DateTime.parse(s)];
    if (sun) {
      final sd = pickSeries(d, 'sunshine_duration', models);
      final day = pickSeries(d, 'daylight_duration', models);
      cells.add(
        GridCell(centers[n], [
          for (var k = 0; k < t.length; k++)
            if (k < sd.length && k < day.length && !sd[k].isNaN && day[k] > 0)
              math.min(100.0, sd[k] / day[k] * 100)
            else
              double.nan,
        ], const []),
      );
    } else {
      final sf = pickSeries(d, 'snowfall_sum', models);
      cells.add(
        GridCell(centers[n], [
          for (var k = 0; k < t.length; k++) k < sf.length ? sf[k] : double.nan,
        ], const []),
      );
    }
  }
  var last = (times ?? const []).length;
  while (last > 0 && cells.every((c) => c.values[last - 1].isNaN)) {
    last--;
  }
  return WeatherGrid(
    field: field,
    model: m,
    times: (times ?? const <DateTime>[]).sublist(0, last),
    cells: [
      for (final c in cells)
        GridCell(c.center, c.values.sublist(0, last), const []),
    ],
    dLat: dLat,
    dLon: dLon,
  );
}
