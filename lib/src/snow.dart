import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'spot_server.dart';
import 'weather.dart';

/// Données du mode Neige : risque d'avalanche (EAWS), webcams (Windy),
/// hauteur de neige en maille fine et ensoleillement journalier
/// (Open-Meteo).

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

/// Site du service qui publie le bulletin complet d'un massif.
String avalancheBulletinUrl(String regionId) {
  bool p(String c) => regionId == c || regionId.startsWith('$c-');
  if (p('FR')) return 'https://meteofrance.com/meteo-montagne';
  if (p('CH')) return 'https://whiterisk.ch/fr/conditions';
  if (p('AT-07') || p('IT-32-BZ') || p('IT-32-TN')) {
    return 'https://avalanche.report/bulletin/latest';
  }
  if (p('AT-02')) return 'https://lawinenwarndienst.ktn.gv.at';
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
  if (p('AT-07') || p('IT-32-BZ') || p('IT-32-TN')) {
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
  });
  final String id;
  final String title;
  final LatLng position;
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

Webcam? parseWebcam(Map j) {
  final loc = j['location'] as Map?;
  if (loc == null) return null;
  final lat = _num(loc['latitude']), lon = _num(loc['longitude']);
  if (lat.isNaN || lon.isNaN) return null;
  final cur = (j['images'] as Map?)?['current'] as Map?;
  final day = (j['images'] as Map?)?['daylight'] as Map?;
  final upd = j['lastUpdatedOn'];
  return Webcam(
    id: '${j['webcamId'] ?? j['id']}',
    title: '${j['title'] ?? 'Webcam'}',
    position: LatLng(lat, lon),
    preview: _str(cur?['preview']) ?? _str(day?['preview']),
    thumbnail: _str(cur?['thumbnail']) ?? _str(day?['thumbnail']),
    updated: upd is String ? DateTime.tryParse(upd)?.toLocal() : null,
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
          'include': 'images,location',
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
// Hauteur de neige en maille fine.
//
// Points espacés d'environ 1 km. Pour chaque point on prend le modèle le plus
// fin qui fournit la hauteur de neige : ICON-CH1 (MétéoSuisse, 1 km), puis
// ICON-D2 (DWD, 2 km), puis le meilleur modèle d'Open-Meteo.

const snowLatStep = 0.01; // ≈ 1,1 km
const snowLonStep = 0.014; // ≈ 1,1 km à 46° N
const snowMaxPoints = 300;

/// Pour couvrir une grande zone, les points s'espacent (×1, ×2, ×4…) : la
/// maille la plus fine possible pour au plus [snowMaxPoints] points.
const snowSteps = [1, 2, 4, 8, 16, 32];
const _autoSnowModels = ['meteoswiss_icon_ch1', 'icon_d2', 'best_match'];

/// Sources proposées pour la hauteur de neige (identifiant, nom, détail).
const snowSources = <(String, String, String)>[
  ('auto', 'Auto', 'ICON-CH1, sinon ICON-D2, sinon le meilleur modèle'),
  ('meteoswiss_icon_ch1', 'ICON-CH1', 'MétéoSuisse · 1 km · environ 33 h'),
  ('meteoswiss_icon_ch2', 'ICON-CH2', 'MétéoSuisse · 2 km · environ 5 jours'),
  ('icon_d2', 'ICON-D2', 'DWD · 2 km · environ 2 jours'),
  ('geosphere_seamless', 'GeoSphere', 'GeoSphere Austria · 1 km puis ECMWF'),
  ('ecmwf_ifs', 'ECMWF IFS', 'Centre européen · 9 km'),
];

String _snowSource = 'auto';
String get snowSource => _snowSource;

/// Change la source de la hauteur de neige (vide le cache).
void setSnowSource(String id) {
  if (id == _snowSource) return;
  _snowSource = id;
  _snowCache.clear();
  _snowTimes = null;
  _snowFetchedAt = null;
}

List<String> get _snowModels =>
    _snowSource == 'auto' ? _autoSnowModels : [_snowSource];

const fineSnowModel = WeatherModel(
  'fine',
  'maille ~1 km',
  'ICON-CH1 (1 km) ou ICON-D2 (2 km) selon la zone',
);

class _SnowCacheEntry {
  _SnowCacheEntry(this.values);
  final List<double> values;
}

final _snowCache = <String, _SnowCacheEntry>{};
List<DateTime>? _snowTimes;
DateTime? _snowFetchedAt;

/// Nombre de points nécessaires pour couvrir la zone.
int snowPointsFor(LatLng sw, LatLng ne, {int k = 1}) {
  final la = snowLatStep * k, lo = snowLonStep * k;
  final rows = (ne.latitude / la).floor() - (sw.latitude / la).floor() + 1;
  final cols = (ne.longitude / lo).floor() - (sw.longitude / lo).floor() + 1;
  return rows * cols;
}

/// Espacement retenu pour la zone, ou null si elle est trop grande.
int? snowStepFor(LatLng sw, LatLng ne) {
  for (final k in snowSteps) {
    if (snowPointsFor(sw, ne, k: k) <= snowMaxPoints) return k;
  }
  return null;
}

class TooManyPoints implements Exception {
  @override
  String toString() => 'Zoomez pour afficher la hauteur de neige.';
}

Map<String, dynamic> _hourly(dynamic item) =>
    ((item as Map)['hourly'] as Map?)?.cast<String, dynamic>() ?? const {};

Future<WeatherGrid> fetchFineSnowGrid({
  required LatLng southWest,
  required LatLng northEast,
}) async {
  final k = snowStepFor(southWest, northEast);
  if (k == null) throw TooManyPoints();
  final la = snowLatStep * k, lo = snowLonStep * k;
  // Données rafraîchies toutes les heures.
  if (_snowFetchedAt == null ||
      DateTime.now().difference(_snowFetchedAt!) > const Duration(hours: 1)) {
    _snowCache.clear();
    _snowTimes = null;
    _snowFetchedAt = null;
  }
  final i0 = (southWest.latitude / la).floor();
  final i1 = (northEast.latitude / la).floor();
  final j0 = (southWest.longitude / lo).floor();
  final j1 = (northEast.longitude / lo).floor();
  final keys = <String>[];
  final centers = <String, LatLng>{};
  for (var i = i0; i <= i1; i++) {
    for (var j = j0; j <= j1; j++) {
      final key = '$k:$i,$j';
      keys.add(key);
      centers[key] = LatLng((i + 0.5) * la, (j + 0.5) * lo);
    }
  }
  final missing = keys.where((k) => !_snowCache.containsKey(k)).toList();
  const batch = 100;
  final futures = <Future<void>>[];
  for (var s = 0; s < missing.length; s += batch) {
    final part = missing.sublist(s, math.min(s + batch, missing.length));
    futures.add(_fetchSnowBatch(part, centers));
  }
  await Future.wait(futures);
  _snowFetchedAt ??= DateTime.now();

  final allTimes = _snowTimes ?? const <DateTime>[];
  final now = DateTime.now().subtract(const Duration(hours: 1));
  final keep = [
    for (var k = 0; k < allTimes.length; k++)
      if (!allTimes[k].isBefore(now)) k,
  ];
  final cells = <GridCell>[
    for (final k in keys)
      if (_snowCache[k] case final e?)
        GridCell(centers[k]!, [
          for (final t in keep) t < e.values.length ? e.values[t] : double.nan,
        ], const []),
  ];
  var last = keep.length;
  while (last > 0 && cells.every((c) => c.values[last - 1].isNaN)) {
    last--;
  }
  return WeatherGrid(
    field: WeatherField.snowDepth,
    model: WeatherModel(
      'fine',
      k == 1 ? 'ICON-CH1 1 km / ICON-D2 2 km' : 'ICON-CH1 / ICON-D2',
      k == 1
          ? 'maille la plus fine'
          : 'un point tous les ~${(1.1 * k).round()} km',
    ),
    times: [for (final t in keep.take(last)) allTimes[t]],
    cells: [
      for (final c in cells)
        GridCell(c.center, c.values.sublist(0, last), const []),
    ],
    dLat: la,
    dLon: lo,
  );
}

/// Hauteurs de neige (cm) heure par heure : pour chaque heure, la valeur du
/// premier modèle (le plus fin) qui en fournit une.
List<double> parseSnowDepths(Map<String, dynamic> hourly) {
  final n = (hourly['time'] as List?)?.length ?? 0;
  final series = [
    for (final m in _snowModels)
      (hourly['snow_depth_$m'] as List?) ?? const <dynamic>[],
    (hourly['snow_depth'] as List?) ?? const <dynamic>[],
  ];
  return [
    for (var k = 0; k < n; k++)
      () {
        for (final s in series) {
          if (k < s.length && s[k] is num) return (s[k] as num) * 100.0;
        }
        return double.nan;
      }(),
  ];
}

Future<void> _fetchSnowBatch(
  List<String> keys,
  Map<String, LatLng> centers,
) async {
  final pts = [for (final k in keys) centers[k]!];
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': pts.map((p) => p.latitude.toStringAsFixed(4)).join(','),
    'longitude': pts.map((p) => p.longitude.toStringAsFixed(4)).join(','),
    'hourly': 'snow_depth',
    'models': _snowModels.join(','),
    'timezone': 'Europe/Paris',
    'forecast_days': '2',
  });
  final j = await _getJson(uri, source: 'Open-Meteo');
  final list = j is List ? j : [j];
  for (var n = 0; n < list.length && n < keys.length; n++) {
    final h = _hourly(list[n]);
    final t = (h['time'] as List?)?.cast<String>() ?? const [];
    _snowTimes ??= [for (final s in t) DateTime.parse(s)];
    _snowCache[keys[n]] = _SnowCacheEntry(parseSnowDepths(h));
  }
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
  final dLat = (northEast.latitude - southWest.latitude) / rows;
  final dLon = (northEast.longitude - southWest.longitude) / cols;
  final centers = <LatLng>[
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < cols; c++)
        LatLng(
          southWest.latitude + dLat * (r + 0.5),
          southWest.longitude + dLon * (c + 0.5),
        ),
  ];
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': centers.map((p) => p.latitude.toStringAsFixed(3)).join(','),
    'longitude': centers.map((p) => p.longitude.toStringAsFixed(3)).join(','),
    'daily': sun ? 'sunshine_duration,daylight_duration' : 'snowfall_sum',
    'timezone': 'Europe/Paris',
    'models': m.id,
    'forecast_days': sun ? '7' : '5',
    if (!sun) 'past_days': '2',
  });
  final j = await _getJson(uri, source: 'Open-Meteo');
  final list = j is List ? j : [j];
  List<DateTime>? times;
  final cells = <GridCell>[];
  for (var n = 0; n < list.length && n < centers.length; n++) {
    final d = ((list[n] as Map)['daily'] as Map?) ?? const {};
    final t = (d['time'] as List?)?.cast<String>() ?? const [];
    times ??= [for (final s in t) DateTime.parse(s)];
    if (sun) {
      final sd = (d['sunshine_duration'] as List?) ?? const [];
      final day = (d['daylight_duration'] as List?) ?? const [];
      cells.add(
        GridCell(centers[n], [
          for (var k = 0; k < t.length; k++)
            if (k < sd.length &&
                k < day.length &&
                sd[k] is num &&
                day[k] is num &&
                (day[k] as num) > 0)
              math.min(100.0, (sd[k] as num) / (day[k] as num) * 100)
            else
              double.nan,
        ], const []),
      );
    } else {
      final sf = (d['snowfall_sum'] as List?) ?? const [];
      cells.add(
        GridCell(centers[n], [
          for (var k = 0; k < t.length; k++)
            k < sf.length && sf[k] is num
                ? (sf[k] as num).toDouble()
                : double.nan,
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

// ---------------------------------------------------------------------------
// Hauteur de neige relative : hauteur du jour comparée à la normale du même
// jour, comme la carte du SLF.
//
// - En Suisse : carte officielle du SLF (voir slf_relative.dart).
// - Ailleurs, même principe avec ce qui est ouvert :
//   - hauteur du jour : ICON-CH2 (2 km), à défaut ICON-D2 (2,2 km), à défaut
//     le meilleur modèle d'Open-Meteo, à l'heure en cours ;
//   - normale : réanalyse ERA5-Land, à midi, le même jour sur 10 hivers
//     répartis sur 1991–2020 (la période de référence du SLF) ;
//   - comme le SLF : pas de couleur où la normale est sous 10 cm, 0 % (rouge)
//     là où il n'y a plus de neige.
//   Comparé à la carte SLF sur le Valais le 14/12/2026 : 69 % des cases dans
//   la bonne classe ou la voisine, contre 41 % avec l'ancienne méthode
//   (ECMWF IFS 9 km / ERA5-Land 10 dernières années). CERRA (5,5 km) comme
//   normale donnait 45 % : écarté.

/// Hivers de la normale : 1992, 1995, … 2019.
const relativeSnowYears = [
  1992,
  1995,
  1998,
  2001,
  2004,
  2007,
  2010,
  2013,
  2016,
  2019,
];
const _relStep = 0.05; // un point tous les ~5 km
const _relMaxPoints = 120;
const _relSteps = [1, 2, 4, 8, 16];
const _relNowModels = ['meteoswiss_icon_ch2', 'icon_d2', 'best_match'];

const relativeSnowModel = WeatherModel(
  'relative',
  'SLF (Suisse) · ICON / ERA5-Land ailleurs',
  'hauteur du jour / moyenne 1991–2020 du même jour',
);

/// Pourcentage de la normale, ou NaN si rien à dessiner : comme le SLF, pas
/// de valeur quand la normale est sous 10 cm.
double relativeSnowPercent(double nowM, double normalM) {
  if (nowM.isNaN || normalM.isNaN) return double.nan;
  if (normalM < 0.10) return double.nan;
  return math.max(0, nowM) / normalM * 100;
}

final _relCache = <String, double>{};
String? _relCacheHour;

/// Normales déjà lues, gardées sur le téléphone (elles ne changent pas) :
/// clé « case|période de 5 jours ».
Map<String, double>? _normals;
const _normalsKey = 'relativeSnowNormals';

Future<Map<String, double>> _loadNormals() async {
  if (_normals != null) return _normals!;
  final m = <String, double>{};
  try {
    final p = await SharedPreferences.getInstance();
    final j = jsonDecode(p.getString(_normalsKey) ?? '{}');
    if (j is Map) {
      for (final e in j.entries) {
        if (e.value is num) m['${e.key}'] = (e.value as num).toDouble();
      }
    }
  } catch (_) {}
  return _normals = m;
}

Future<void> _saveNormals() async {
  final m = _normals;
  if (m == null) return;
  // Garde au plus 20 000 valeurs (~600 Ko) : on oublie les plus anciennes.
  while (m.length > 20000) {
    m.remove(m.keys.first);
  }
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_normalsKey, jsonEncode(m));
  } catch (_) {}
}

/// Hauteur actuelle (m) : pour chaque point, le premier modèle qui répond.
Future<List<double>> _snowNow(List<LatLng> pts) async {
  final j = await _getJson(
    Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': pts.map((p) => p.latitude.toStringAsFixed(3)).join(','),
      'longitude': pts.map((p) => p.longitude.toStringAsFixed(3)).join(','),
      'hourly': 'snow_depth',
      'models': _relNowModels.join(','),
      'timezone': 'Europe/Paris',
      'forecast_days': '1',
    }),
    source: 'Open-Meteo',
  );
  final list = j is List ? j : [j];
  final hour = DateTime.now().hour;
  return [
    for (final item in list)
      () {
        final h = _hourly(item);
        for (final m in _relNowModels) {
          final v = (h['snow_depth_$m'] as List?) ?? const [];
          // Valeur de l'heure en cours, sinon la plus proche disponible.
          for (var d = 0; d < 24; d++) {
            for (final k in [hour - d, hour + d]) {
              if (k >= 0 && k < v.length && v[k] is num) {
                return (v[k] as num).toDouble();
              }
            }
          }
        }
        return double.nan;
      }(),
  ];
}

/// Moyenne ERA5-Land à midi, le jour [day] de chacune des
/// [relativeSnowYears].
Future<List<double>> _snowNormal(List<LatLng> pts, DateTime day) async {
  final sums = List<double>.filled(pts.length, 0);
  final counts = List<int>.filled(pts.length, 0);
  Object? firstError;
  final years = await Future.wait([
    for (final y in relativeSnowYears)
      () async {
        // Hiver « 1992 » = novembre 1992 à juin 1993.
        final d = DateTime(day.month >= 7 ? y : y + 1, day.month, day.day);
        try {
          final j = await _getJson(
            Uri.https('archive-api.open-meteo.com', '/v1/archive', {
              'latitude': pts
                  .map((p) => p.latitude.toStringAsFixed(3))
                  .join(','),
              'longitude': pts
                  .map((p) => p.longitude.toStringAsFixed(3))
                  .join(','),
              'start_date': _date(d),
              'end_date': _date(d),
              'hourly': 'snow_depth',
              'models': 'era5_land',
              'timezone': 'Europe/Paris',
            }),
            source: 'Open-Meteo (archives)',
          );
          return j is List ? j : [j];
        } catch (e) {
          firstError ??= e;
          return null;
        }
      }(),
  ]);
  if (years.every((y) => y == null)) {
    // On donne la vraie raison (souvent : quota gratuit d'Open-Meteo atteint,
    // chaque point × 10 hivers compte comme une demande).
    final why = '$firstError'.replaceFirst('Exception: ', '');
    throw Exception('Archives Open-Meteo indisponibles ($why).');
  }
  for (final list in years) {
    if (list == null) continue;
    for (var n = 0; n < list.length && n < pts.length; n++) {
      final v = (_hourly(list[n])['snow_depth'] as List?) ?? const [];
      if (v.length > 12 && v[12] is num) {
        sums[n] += (v[12] as num).toDouble();
        counts[n]++;
      }
    }
  }
  return [
    for (var n = 0; n < pts.length; n++)
      counts[n] >= relativeSnowYears.length ~/ 2
          ? sums[n] / counts[n]
          : double.nan,
  ];
}

/// Milieu de la période de 5 jours qui contient [d] (les normales changent
/// peu d'un jour à l'autre : une lecture sert 5 jours).
DateTime _pentad(DateTime d) {
  final doy = d.difference(DateTime(d.year)).inDays;
  final mid = (doy ~/ 5) * 5 + 2;
  final r = DateTime(2001).add(Duration(days: mid.clamp(0, 364)));
  return DateTime(2001, r.month, r.day == 29 && r.month == 2 ? 28 : r.day);
}

/// Grille hors Suisse. [skip] : cases à laisser vides (la Suisse, couverte
/// par la carte du SLF).
Future<WeatherGrid> fetchRelativeSnowGrid({
  required LatLng southWest,
  required LatLng northEast,
  bool Function(LatLng)? skip,
}) async {
  int? step;
  final today = DateTime.now();
  for (final k in _relSteps) {
    final s = _relStep * k;
    var n = 0;
    for (
      var i = (southWest.latitude / s).floor();
      i <= (northEast.latitude / s).floor();
      i++
    ) {
      for (
        var j = (southWest.longitude / s).floor();
        j <= (northEast.longitude / s).floor();
        j++
      ) {
        if (skip == null || !skip(LatLng((i + 0.5) * s, (j + 0.5) * s))) n++;
      }
    }
    if (n <= _relMaxPoints) {
      step = k;
      break;
    }
  }
  if (step == null) throw TooManyPoints();
  final s = _relStep * step;
  // La hauteur du jour est relue toutes les heures.
  final hourKey = '${_date(today)} ${today.hour}';
  if (_relCacheHour != hourKey) {
    _relCache.clear();
    _relCacheHour = hourKey;
  }
  final period = _date(_pentad(today)).substring(5);
  final keys = <String>[];
  final centers = <String, LatLng>{};
  for (
    var i = (southWest.latitude / s).floor();
    i <= (northEast.latitude / s).floor();
    i++
  ) {
    for (
      var j = (southWest.longitude / s).floor();
      j <= (northEast.longitude / s).floor();
      j++
    ) {
      final c = LatLng((i + 0.5) * s, (j + 0.5) * s);
      if (skip != null && skip(c)) continue;
      final key = '$step:$i,$j';
      keys.add(key);
      centers[key] = c;
    }
  }
  final missing = keys.where((k) => !_relCache.containsKey(k)).toList();
  if (missing.isNotEmpty) {
    final normals = await _loadNormals();
    final needNormal = [
      for (final k in missing)
        if (!normals.containsKey('$k|$period')) k,
    ];
    const batch = 100;
    Future<void> fetchNormals() async {
      for (var b = 0; b < needNormal.length; b += batch) {
        final part = needNormal.sublist(
          b,
          math.min(b + batch, needNormal.length),
        );
        final v = await _snowNormal([
          for (final k in part) centers[k]!,
        ], _pentad(today));
        for (var n = 0; n < part.length; n++) {
          // NaN n'est pas gardé en JSON : -1 = pas de normale.
          normals['${part[n]}|$period'] = v[n].isNaN ? -1 : v[n];
        }
      }
      if (needNormal.isNotEmpty) await _saveNormals();
    }

    final nowValues = <String, double>{};
    Future<void> fetchNow() async {
      for (var b = 0; b < missing.length; b += batch) {
        final part = missing.sublist(b, math.min(b + batch, missing.length));
        final v = await _snowNow([for (final k in part) centers[k]!]);
        for (var n = 0; n < part.length; n++) {
          nowValues[part[n]] = n < v.length ? v[n] : double.nan;
        }
      }
    }

    await Future.wait([fetchNow(), fetchNormals()]);
    for (final k in missing) {
      final nm = normals['$k|$period'] ?? double.nan;
      _relCache[k] = relativeSnowPercent(
        nowValues[k] ?? double.nan,
        nm < 0 ? double.nan : nm,
      );
    }
  }
  return WeatherGrid(
    field: WeatherField.relativeSnow,
    model: relativeSnowModel,
    times: [DateTime(today.year, today.month, today.day)],
    cells: [
      for (final k in keys) GridCell(centers[k]!, [_relCache[k]!], const []),
    ],
    dLat: s,
    dLon: s,
  );
}
