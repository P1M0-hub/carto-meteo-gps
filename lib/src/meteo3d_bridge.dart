import 'dart:convert';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'radar_point.dart';
import 'satellite_snow.dart';

/// Demandes de la page 3D à Spot : ce que Spot sait déjà calculer et que la
/// page ne peut pas lire seule.
/// - `snow` (z, x, y) : enneigement Copernicus Sentinel-2 d'une tuile, une
///   case sur 2 bits (0 inconnu, 1 neige, 2 sans neige, 3 eau), en base64.
///   Une tuile gardée revient tout de suite, avec `next` si elle a plus de
///   24 h (voir [satelliteSnowTile]) ;
/// - `snowAsk` (checked) : demande à l'utilisateur s'il veut des données plus
///   récentes ;
/// - `radar` (points) : pluie (mm/h) du radar OPERA aux points de la grille,
///   image par image : trois heures mesurées puis 1 h 30 prolongée.
Future<Object?> meteo3dRequest(
  Map<String, dynamic> r, {
  Future<bool> Function(DateTime checked)? askSnow,
}) async {
  switch (r['type']) {
    case 'snow':
      final answer = await satelliteSnowTile(
        (r['z'] as num).toInt(),
        (r['x'] as num).toInt(),
        (r['y'] as num).toInt(),
        update: r['update'] == true,
      );
      if (answer == null) return null;
      final (t, next) = answer;
      return {
        'px': base64Encode(packSnowPixels(t.pixels)),
        if (t.oldest != null) 'oldest': t.oldest!.toIso8601String(),
        if (t.newest != null) 'newest': t.newest!.toIso8601String(),
        if (t.checked != null) 'checked': t.checked!.millisecondsSinceEpoch,
        'next': ?next,
      };
    case 'snowAsk':
      return await askSnow?.call(
            DateTime.fromMillisecondsSinceEpoch((r['checked'] as num).toInt()),
          ) ??
          false;
    case 'radar':
      final pts = [
        for (final p in r['points'] as List)
          LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
      ];
      return {'frames': await radarAtPoints(pts)};
  }
  throw ArgumentError('Demande inconnue : ${r['type']}');
}

/// Quatre cases par octet (2 bits chacune).
Uint8List packSnowPixels(Uint8List px) {
  final out = Uint8List((px.length + 3) ~/ 4);
  for (var k = 0; k < px.length; k++) {
    out[k >> 2] |= (px[k] & 3) << ((k & 3) * 2);
  }
  return out;
}

/// Radar mesuré puis prolongé aux points donnés : heure (UTC), estimation
/// ou non, et valeur de la case la plus proche (null hors de portée).
Future<List<Map<String, Object?>>> radarAtPoints(List<LatLng> pts) async => [
  for (final f in await radarTimeline(pts))
    {
      't': f.time.toIso8601String(),
      if (f.estimate) 'e': true,
      'v': [for (final v in f.values) v.isNaN ? null : v],
    },
];

/// Réponse prête à renvoyer à la page : {id, data} ou {id, err}.
Future<Map<String, Object?>> meteo3dAnswer(
  String message, {
  Future<bool> Function(DateTime checked)? askSnow,
}) async {
  Object? id;
  try {
    final r = jsonDecode(message) as Map<String, dynamic>;
    id = r['id'];
    return {'id': id, 'data': await meteo3dRequest(r, askSnow: askSnow)};
  } catch (e) {
    return {'id': id, 'err': '$e'};
  }
}
