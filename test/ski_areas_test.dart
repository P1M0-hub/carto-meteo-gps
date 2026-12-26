import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/ski_areas.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  final areas = parseSkiAreas(
    utf8.decode(gzip.decode(File(skiAreasAsset).readAsBytesSync())),
  );

  test('points dans une station connue', () {
    for (final (name, lat, lon) in [
      ('Verbier', 46.087, 7.250),
      ('Isola 2000', 44.180, 7.150),
      ('Sestriere', 44.955, 6.880),
      ('Les Saisies', 45.757, 6.535),
    ]) {
      final a = skiAreaAt(areas, LatLng(lat, lon));
      expect(a?.name, contains(name));
    }
  });

  test('points hors station', () {
    for (final (name, lat, lon) in [
      ('Mont Blanc', 45.8326, 6.8652),
      ('Barre des Écrins', 44.9222, 6.3597),
      ('Grenoble', 45.188, 5.724),
      ('Dent de Crolles', 45.3083, 5.8556),
    ]) {
      expect(skiAreaAt(areas, LatLng(lat, lon)), isNull, reason: name);
    }
  });

  test('station nommée d\'abord, puis la plus petite', () {
    List<LatLng> box(double r) => [
      LatLng(45 - r, 6 - r),
      LatLng(45 - r, 6 + r),
      LatLng(45 + r, 6 + r),
      LatLng(45 + r, 6 - r),
    ];
    final list = [
      SkiArea('Grand domaine', [box(0.2)]),
      SkiArea('Village', [box(0.1)]),
      SkiArea('', [box(0.05)]),
    ];
    expect(skiAreaAt(list, const LatLng(45, 6))?.name, 'Village');
    expect(skiAreaAt(list, const LatLng(45.15, 6))?.name, 'Grand domaine');
    expect(skiAreaAt(list, const LatLng(45.3, 6)), isNull);
    expect(skiAreaNote(list[1]), startsWith('Station de ski Village :'));
    expect(skiAreaNote(list[2]), startsWith('Dans une station de ski :'));
  });
}
