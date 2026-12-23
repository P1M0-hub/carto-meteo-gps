import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'radar.dart';
import 'satellite_snow.dart';

/// Demandes de la page 3D à Spot : ce que Spot sait déjà calculer et que la
/// page ne peut pas lire seule.
/// - `snow` (z, x, y) : enneigement Copernicus Sentinel-2 d'une tuile, une
///   case sur 2 bits (0 inconnu, 1 neige, 2 sans neige, 3 eau), en base64 ;
/// - `radar` (points) : pluie mesurée (mm/h) par le radar OPERA aux points de
///   la grille, image par image, sur les trois dernières heures.
Future<Object?> meteo3dRequest(Map<String, dynamic> r) async {
  switch (r['type']) {
    case 'snow':
      final t = await satelliteSnowTile(
        (r['z'] as num).toInt(),
        (r['x'] as num).toInt(),
        (r['y'] as num).toInt(),
      );
      if (t == null) return null;
      return {
        'px': base64Encode(packSnowPixels(t.pixels)),
        if (t.oldest != null) 'oldest': t.oldest!.toIso8601String(),
        if (t.newest != null) 'newest': t.newest!.toIso8601String(),
      };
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

/// Images radar des trois dernières heures aux points donnés : heure (UTC)
/// et valeur de la case la plus proche (null hors de portée des radars).
Future<List<Map<String, Object?>>> radarAtPoints(List<LatLng> pts) async {
  var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
  for (final p in pts) {
    if (p.latitude < s) s = p.latitude;
    if (p.latitude > n) n = p.latitude;
    if (p.longitude < w) w = p.longitude;
    if (p.longitude > e) e = p.longitude;
  }
  final frames = await fetchRadar(
    LatLngBounds(LatLng(s - 0.02, w - 0.03), LatLng(n + 0.02, e + 0.03)),
    snowShare: (_) => 0,
  );
  if (frames.isEmpty) return const [];
  // Même grille pour toutes les images : case la plus proche de chaque point.
  final cells = frames.first.cells;
  final nearest = [
    for (final p in pts)
      () {
        var best = 0, d = double.infinity;
        for (var i = 0; i < cells.length; i++) {
          final dy = cells[i].center.latitude - p.latitude;
          final dx = cells[i].center.longitude - p.longitude;
          final q = dx * dx + dy * dy;
          if (q < d) {
            d = q;
            best = i;
          }
        }
        return best;
      }(),
  ];
  return [
    for (final f in frames)
      {
        't': f.times.first.toUtc().toIso8601String(),
        'v': [
          for (final i in nearest)
            f.cells[i].values[0].isNaN ? null : f.cells[i].values[0],
        ],
      },
  ];
}

/// Réponse prête à renvoyer à la page : {id, data} ou {id, err}.
Future<Map<String, Object?>> meteo3dAnswer(String message) async {
  Object? id;
  try {
    final r = jsonDecode(message) as Map<String, dynamic>;
    id = r['id'];
    return {'id': id, 'data': await meteo3dRequest(r)};
  } catch (e) {
    return {'id': id, 'err': '$e'};
  }
}
