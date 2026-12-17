import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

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
  if (apiKey.isEmpty) throw WindyKeyMissing();
  String f(double v) => v.toStringAsFixed(4);
  final uri = Uri.https('api.windy.com', '/webcams/api/v3/webcams', {
    'bbox':
        '${f(northEast.latitude)},${f(northEast.longitude)},'
        '${f(southWest.latitude)},${f(southWest.longitude)}',
    'limit': '50',
    'include': 'images,location',
    'lang': 'fr',
  });
  final j = await _getJson(
    uri,
    headers: {'x-windy-api-key': apiKey},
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
// Hauteur de neige relative : hauteur du jour comparée à la moyenne des
// 10 dernières années à la même date.
//
// - Hauteur du jour : ECMWF IFS (9 km), à défaut le meilleur modèle
//   d'Open-Meteo.
// - Moyenne : réanalyse ERA5-Land (9 km), même date, à midi, sur 10 ans
//   (archive Open-Meteo). Les deux sources ont une maille proche : leurs
//   altitudes de terrain se ressemblent, la comparaison reste cohérente.

const relativeSnowYears = 10;
const _relStep = 0.1; // ≈ maille d'ERA5-Land
const _relMaxPoints = 30;
const _relSteps = [1, 2, 4, 8, 16, 32];

const relativeSnowModel = WeatherModel(
  'relative',
  'ECMWF IFS / ERA5-Land',
  'hauteur du jour / moyenne des 10 dernières années',
);

/// Pourcentage de la normale. NaN quand il n'y a de neige ni aujourd'hui ni
/// d'habitude (rien à dessiner).
double relativeSnowPercent(double nowM, double normalM) {
  if (nowM.isNaN || normalM.isNaN) return double.nan;
  // Pas de neige aujourd'hui : pas de couleur (le rouge est réservé aux
  // petits pourcentages).
  if (nowM < 0.01) return double.nan;
  if (normalM < 0.05) return 200;
  return nowM / normalM * 100;
}

final _relCache = <String, double>{};
String? _relCacheDay;

Future<List<double>> _snowNow(List<LatLng> pts, String model) async {
  final j = await _getJson(
    Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': pts.map((p) => p.latitude.toStringAsFixed(3)).join(','),
      'longitude': pts.map((p) => p.longitude.toStringAsFixed(3)).join(','),
      'hourly': 'snow_depth',
      'models': model,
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
        final v = (_hourly(item)['snow_depth'] as List?) ?? const [];
        // Valeur de l'heure en cours, sinon la plus proche disponible.
        for (var d = 0; d < 24; d++) {
          for (final k in [hour - d, hour + d]) {
            if (k >= 0 && k < v.length && v[k] is num) {
              return (v[k] as num).toDouble();
            }
          }
        }
        return double.nan;
      }(),
  ];
}

/// Moyenne ERA5-Land à midi, à la même date, sur [relativeSnowYears] ans.
Future<List<double>> _snowNormal(List<LatLng> pts, DateTime day) async {
  final sums = List<double>.filled(pts.length, 0);
  final counts = List<int>.filled(pts.length, 0);
  final years = await Future.wait([
    for (var y = 1; y <= relativeSnowYears; y++)
      () async {
        final d = DateTime(
          day.year - y,
          day.month,
          day.month == 2 && day.day == 29 ? 28 : day.day,
        );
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
        } catch (_) {
          return null;
        }
      }(),
  ]);
  if (years.every((y) => y == null)) {
    throw Exception('Archives Open-Meteo indisponibles.');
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
      counts[n] >= relativeSnowYears ~/ 2 ? sums[n] / counts[n] : double.nan,
  ];
}

Future<WeatherGrid> fetchRelativeSnowGrid({
  required LatLng southWest,
  required LatLng northEast,
}) async {
  int? step;
  for (final k in _relSteps) {
    final s = _relStep * k;
    final rows =
        (northEast.latitude / s).floor() - (southWest.latitude / s).floor() + 1;
    final cols =
        (northEast.longitude / s).floor() -
        (southWest.longitude / s).floor() +
        1;
    if (rows * cols <= _relMaxPoints) {
      step = k;
      break;
    }
  }
  if (step == null) throw TooManyPoints();
  final s = _relStep * step;
  final today = DateTime.now();
  final day = _date(today);
  if (_relCacheDay != day) {
    _relCache.clear();
    _relCacheDay = day;
  }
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
      final key = '$step:$i,$j';
      keys.add(key);
      centers[key] = LatLng((i + 0.5) * s, (j + 0.5) * s);
    }
  }
  final missing = keys.where((k) => !_relCache.containsKey(k)).toList();
  if (missing.isNotEmpty) {
    final pts = [for (final k in missing) centers[k]!];
    final results = await Future.wait([
      _snowNow(pts, 'ecmwf_ifs').catchError((_) => <double>[]),
      _snowNormal(pts, today),
    ]);
    var now = results[0];
    if (now.length < pts.length || now.every((v) => v.isNaN)) {
      now = await _snowNow(pts, 'best_match');
    }
    final normal = results[1];
    for (var n = 0; n < missing.length; n++) {
      _relCache[missing[n]] = relativeSnowPercent(
        n < now.length ? now[n] : double.nan,
        normal[n],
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
