import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart';

/// Contours des stations de ski, embarqués (OpenSkiMap, licence ODbL, voir
/// `assets/stations/LICENCE.txt`). Construits par `tool/build_ski_areas.py`.
const skiAreasAsset = 'assets/stations/stations.tsv.gz';

/// Mention demandée par la licence.
const skiAreasCredit =
    'Contours des stations : OpenSkiData / OpenSkiMap.org, © contributeurs '
    'd\'OpenStreetMap, Skimap.org (ODbL)';

/// Station de ski : nom (vide si inconnu) et contours, à 250 m autour des
/// pistes de descente.
class SkiArea {
  SkiArea(this.name, this.rings) {
    for (final p in rings.expand((r) => r)) {
      if (p.latitude < south) south = p.latitude;
      if (p.latitude > north) north = p.latitude;
      if (p.longitude < west) west = p.longitude;
      if (p.longitude > east) east = p.longitude;
    }
  }
  final String name;
  final List<List<LatLng>> rings;
  double south = 90, north = -90, west = 180, east = -180;

  /// Étendue approchée, pour préférer la plus petite station.
  double get extent => (north - south) * (east - west);

  bool contains(LatLng p) =>
      p.latitude >= south &&
      p.latitude <= north &&
      p.longitude >= west &&
      p.longitude <= east &&
      rings.any((r) => _inRing(p, r));
}

bool _inRing(LatLng p, List<LatLng> r) {
  var inside = false;
  for (var i = 0, j = r.length - 1; i < r.length; j = i++) {
    final a = r[i], b = r[j];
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

/// « Encoded polyline » à 4 décimales.
List<LatLng> _decodeRing(String s) {
  final out = <LatLng>[];
  var i = 0, lat = 0, lon = 0;
  int next() {
    var v = 0, shift = 0, c = 0;
    do {
      c = s.codeUnitAt(i++) - 63;
      v |= (c & 31) << shift;
      shift += 5;
    } while (c >= 32);
    return v.isOdd ? -(v >> 1) - 1 : v >> 1;
  }

  while (i < s.length) {
    lat += next();
    lon += next();
    out.add(LatLng(lat / 1e4, lon / 1e4));
  }
  return out;
}

/// Une station par ligne : nom, tabulation, contours séparés par un espace.
List<SkiArea> parseSkiAreas(String tsv) => [
  for (final line in const LineSplitter().convert(tsv))
    if (line.split('\t') case [final name, final rings])
      SkiArea(name, [for (final r in rings.split(' ')) _decodeRing(r)]),
];

List<SkiArea> _parseGz(Uint8List gz) =>
    parseSkiAreas(utf8.decode(const GZipDecoder().decodeBytes(gz)));

Future<List<SkiArea>>? _loading;

/// Charge les contours une seule fois.
Future<List<SkiArea>> loadSkiAreas() => _loading ??= () async {
  final data = await rootBundle.load(skiAreasAsset);
  return compute(
    _parseGz,
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
  );
}();

/// Station où se trouve [p], null s'il est hors station. Si plusieurs se
/// recouvrent : une station nommée d'abord, puis la plus petite.
SkiArea? skiAreaAt(List<SkiArea> areas, LatLng p) {
  SkiArea? best;
  for (final a in areas) {
    if (!a.contains(p)) continue;
    if (best == null ||
        (best.name.isEmpty && a.name.isNotEmpty) ||
        (best.name.isEmpty == a.name.isEmpty && a.extent < best.extent)) {
      best = a;
    }
  }
  return best;
}

/// Message de la fiche d'un point situé dans la station [a]. Les contours
/// ne disent pas si le point est sur une piste.
String skiAreaNote(SkiArea a) =>
    '${a.name.isEmpty ? 'Dans une station de ski' : 'Station de ski ${a.name}'}'
    ' : damé sur les pistes, souvent trafolée à côté.';
