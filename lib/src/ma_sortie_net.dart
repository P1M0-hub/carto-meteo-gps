import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'outings.dart' show outingsUserAgent;

/// Sommet proposé par Camptocamp.
class Summit {
  Summit({
    required this.name,
    required this.position,
    this.elevation,
    this.massif,
    this.distance,
  });
  final String name;
  final LatLng position;
  final int? elevation;
  final String? massif;

  /// Distance au point cherché, en mètres.
  final double? distance;

  @override
  String toString() => [
    name,
    if (elevation != null) '$elevation m',
    if (massif != null) massif,
  ].join(' · ');
}

const _c2c = 'https://api.camptocamp.org';

/// Coordonnées Web Mercator (EPSG:3857) utilisées par Camptocamp.
(double, double) toMercator(LatLng p) {
  const r = 6378137.0;
  final x = p.longitudeInRad * r;
  final y = log(tan(pi / 4 + p.latitudeInRad / 2)) * r;
  return (x, y);
}

LatLng fromMercator(double x, double y) {
  const r = 6378137.0;
  return LatLng((2 * atan(exp(y / r)) - pi / 2) * 180 / pi, x / r * 180 / pi);
}

/// Sommets (et cols) Camptocamp les plus proches de [p], du plus proche au
/// plus lointain. Cherche dans un carré de 2 × [radius] mètres.
Future<List<Summit>> nearbySummits(
  LatLng p, {
  double radius = 1500,
  http.Client? client,
}) async {
  final (x, y) = toMercator(p);
  // La projection étire les distances : 1 m au sol = 1/cos(lat) m en 3857.
  final r = radius / cos(p.latitudeInRad);
  final bbox = [x - r, y - r, x + r, y + r].map((v) => v.round()).join(',');
  final list = await _waypoints({
    'wtyp': 'summit,pass',
    'bbox': bbox,
    'limit': '30',
  }, client);
  const d = Distance();
  final out = [
    for (final s in list)
      Summit(
        name: s.name,
        position: s.position,
        elevation: s.elevation,
        massif: s.massif,
        distance: d(p, s.position),
      ),
  ]..sort((a, b) => a.distance!.compareTo(b.distance!));
  return out;
}

/// Recherche de sommets par leur nom (sortie sans trace).
Future<List<Summit>> searchSummits(String q, {http.Client? client}) =>
    _waypoints({'q': q, 'wtyp': 'summit,pass', 'limit': '15'}, client);

Future<List<Summit>> _waypoints(
  Map<String, String> q,
  http.Client? client,
) async {
  final c = client ?? http.Client();
  final res = await c
      .get(
        Uri.parse('$_c2c/waypoints')
            .replace(queryParameters: {...q, 'pl': 'fr'}),
        headers: {'User-Agent': outingsUserAgent},
      )
      .timeout(const Duration(seconds: 15));
  if (res.statusCode != 200) {
    throw Exception('Camptocamp ne répond pas (${res.statusCode})');
  }
  return parseWaypoints(jsonDecode(utf8.decode(res.bodyBytes)));
}

/// Lit la réponse de /waypoints de Camptocamp.
List<Summit> parseWaypoints(Object? json) {
  final docs = (json is Map ? json['documents'] : null) as List? ?? const [];
  final out = <Summit>[];
  for (final w in docs) {
    if (w is! Map) continue;
    final locales = w['locales'] as List? ?? const [];
    final name = locales.isEmpty ? null : (locales.first as Map)['title'];
    final geom = (w['geometry'] as Map?)?['geom'];
    if (name is! String || geom is! String) continue;
    final c = (jsonDecode(geom) as Map)['coordinates'] as List;
    String? massif;
    for (final a in (w['areas'] as List? ?? const [])) {
      if (a is Map && a['area_type'] == 'range') {
        final l = a['locales'] as List? ?? const [];
        if (l.isNotEmpty) massif = (l.first as Map)['title'] as String?;
      }
    }
    out.add(
      Summit(
        name: name,
        position: fromMercator(
          (c[0] as num).toDouble(),
          (c[1] as num).toDouble(),
        ),
        elevation: (w['elevation'] as num?)?.toInt(),
        massif: massif,
      ),
    );
  }
  return out;
}

/// Altitudes (m) des points, par le modèle de terrain d'Open-Meteo.
/// Null pour un point sans réponse ; liste de null sans réseau.
Future<List<int?>> elevations(List<LatLng> pts, {http.Client? client}) async {
  if (pts.isEmpty) return const [];
  try {
    final c = client ?? http.Client();
    final res = await c
        .get(
          Uri.parse('https://api.open-meteo.com/v1/elevation').replace(
            queryParameters: {
              'latitude': pts
                  .map((p) => p.latitude.toStringAsFixed(5))
                  .join(','),
              'longitude': pts
                  .map((p) => p.longitude.toStringAsFixed(5))
                  .join(','),
            },
          ),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return List.filled(pts.length, null);
    final e = (jsonDecode(res.body) as Map)['elevation'] as List;
    return [
      for (var i = 0; i < pts.length; i++)
        i < e.length && e[i] is num ? (e[i] as num).round() : null,
    ];
  } catch (_) {
    return List.filled(pts.length, null);
  }
}

/// Prévision du jour en un texte court, mémorisée au départ de la sortie
/// (case « Spot avait raison »). Null sans réseau.
/// Avec [day] : la météo de ce jour-là (sortie entrée après coup).
Future<String?> forecastSummary(
  LatLng p, {
  DateTime? day,
  http.Client? client,
}) async {
  String ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  try {
    final c = client ?? http.Client();
    final res = await c
        .get(
          Uri.parse('https://api.open-meteo.com/v1/forecast').replace(
            queryParameters: {
              'latitude': p.latitude.toStringAsFixed(3),
              'longitude': p.longitude.toStringAsFixed(3),
              'daily':
                  'weather_code,temperature_2m_min,temperature_2m_max,'
                  'precipitation_sum,snowfall_sum,wind_speed_10m_max',
              'timezone': 'auto',
              if (day == null)
                'forecast_days': '1'
              else ...{
                'start_date': ymd(day),
                'end_date': ymd(day),
              },
            },
          ),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return null;
    final d = (jsonDecode(res.body) as Map)['daily'] as Map;
    num v(String k) => ((d[k] as List).first as num?) ?? 0;
    final code = v('weather_code').toInt();
    final parts = [
      weatherWord(code),
      '${v('temperature_2m_min').round()} / ${v('temperature_2m_max').round()} °C',
      'vent ${v('wind_speed_10m_max').round()} km/h',
      if (v('snowfall_sum') > 0)
        'neige ${v('snowfall_sum').toStringAsFixed(0)} cm'
      else if (v('precipitation_sum') > 0)
        'pluie ${v('precipitation_sum').toStringAsFixed(1)} mm',
    ];
    return parts.join(', ');
  } catch (_) {
    return null;
  }
}

/// Code météo WMO en un mot.
String weatherWord(int code) => switch (code) {
  0 => 'Grand beau',
  1 || 2 => 'Éclaircies',
  3 => 'Couvert',
  45 || 48 => 'Brouillard',
  >= 51 && <= 57 => 'Bruine',
  >= 61 && <= 67 => 'Pluie',
  >= 71 && <= 77 => 'Neige',
  >= 80 && <= 82 => 'Averses',
  85 || 86 => 'Averses de neige',
  >= 95 => 'Orages',
  _ => 'Variable',
};
