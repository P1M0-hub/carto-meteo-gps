import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Itinéraires de ski de rando de la Fondation Petzl et de Skitourenguru,
/// diffusés par l'IGN (Licence Ouverte), en France seulement. Ce sont des
/// itinéraires dessinés, pas des sorties enregistrées.

const _layer = 'TRACES.RANDO.HIVERNALE';
const skiRoutesCredit = 'Traces : Fondation Petzl, Skitourenguru, IGN';

/// La carte entière en images, toutes d'une couleur : vue de loin.
const skiRouteTiles =
    'https://data.geopf.fr/wmts?SERVICE=WMTS&REQUEST=GetTile&VERSION=1.0.0'
    '&LAYER=$_layer&STYLE=normal&TILEMATRIXSET=PM_6_16&FORMAT=image/png'
    '&TILEMATRIX={z}&TILEROW={y}&TILECOL={x}';
const skiRouteTilesMinZoom = 6, skiRouteTilesMaxZoom = 16;

/// À partir de ce zoom, les tracés eux-mêmes, avec les passages délicats.
const skiRoutesMinZoom = 12.0;

/// Un tronçon, et les itinéraires qui y passent.
class SkiRoute {
  SkiRoute(this.points, {required this.hard, required this.names});
  final List<LatLng> points;

  /// Passage délicat.
  final bool hard;
  final Set<String> names;
}

/// Lit la réponse du serveur. Un tronçon commun à plusieurs itinéraires y est
/// répété : il n'est gardé qu'une fois.
List<SkiRoute> parseSkiRoutes(String body) {
  final out = <String, SkiRoute>{};
  for (final f in (jsonDecode(body) as Map)['features'] as List) {
    final g = (f as Map)['geometry'] as Map?;
    final p = f['properties'] as Map? ?? const {};
    final lines = switch (g?['type']) {
      'LineString' => [g!['coordinates'] as List],
      'MultiLineString' => (g!['coordinates'] as List).cast<List>(),
      _ => const <List>[],
    };
    final name = '${p['nom_de_la_trace'] ?? ''}'.trim();
    for (final line in lines) {
      if (line.length < 2) continue;
      final hard = p['passage_delicat'] == true;
      final key = '$hard ${line.length} ${line.first} ${line[1]} ${line.last}';
      final route = out[key] ??= SkiRoute(
        [
          for (final c in line.cast<List>())
            LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
        ],
        hard: hard,
        names: {},
      );
      if (name.isNotEmpty) route.names.add(name);
    }
  }
  return out.values.toList();
}

Future<List<SkiRoute>> fetchSkiRoutes(LatLngBounds b) async {
  final box = [
    b.south,
    b.west,
    b.north,
    b.east,
  ].map((v) => v.toStringAsFixed(5));
  final r = await http
      .get(
        Uri.https('data.geopf.fr', '/wfs/ows', {
          'SERVICE': 'WFS',
          'VERSION': '2.0.0',
          'REQUEST': 'GetFeature',
          'TYPENAMES': '$_layer:traces_rando_hivernale',
          'OUTPUTFORMAT': 'application/json',
          'SRSNAME': 'EPSG:4326',
          'COUNT': '5000',
          'BBOX': '${box.join(',')},urn:ogc:def:crs:EPSG::4326',
        }),
      )
      .timeout(const Duration(seconds: 25));
  if (r.statusCode != 200) throw Exception('IGN a répondu ${r.statusCode}');
  return compute(parseSkiRoutes, utf8.decode(r.bodyBytes));
}

/// Tronçons à moins de [within] mètres de [p], le plus proche d'abord.
List<SkiRoute> skiRoutesNear(List<SkiRoute> routes, LatLng p, double within) {
  // À cette échelle, la Terre est plate autour du point touché.
  const perDegree = 111320.0;
  final perLon = perDegree * math.cos(p.latitude * math.pi / 180);
  (double, double) at(LatLng q) => (
    (q.longitude - p.longitude) * perLon,
    (q.latitude - p.latitude) * perDegree,
  );
  final found = <(double, SkiRoute)>[];
  for (final r in routes) {
    var best = double.infinity;
    var (ax, ay) = at(r.points.first);
    for (final q in r.points.skip(1)) {
      final (bx, by) = at(q);
      final dx = bx - ax, dy = by - ay, l = dx * dx + dy * dy;
      final t = l == 0 ? 0.0 : (-(ax * dx + ay * dy) / l).clamp(0.0, 1.0);
      final x = ax + t * dx, y = ay + t * dy;
      best = math.min(best, x * x + y * y);
      (ax, ay) = (bx, by);
    }
    if (best <= within * within) found.add((best, r));
  }
  found.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, r) in found) r];
}
