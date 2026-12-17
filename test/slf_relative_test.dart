import 'dart:ui' show Color;

import 'package:carto_meteo_gps/src/slf_relative.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('carte SLF : classes emboîtées, trous', () {
    List<List<double>> square(double x0, double y0, double x1, double y1) => [
      [x0, y0],
      [x1, y0],
      [x1, y1],
      [x0, y1],
      [x0, y0],
    ];
    final m = parseSlfRelative({
      'type': 'FeatureCollection',
      'validAt': '2026-12-14T06:00:00Z',
      'features': [
        {
          'type': 'Feature',
          'properties': {'value': 30, 'fill': '#FB6723', 'zIndex': 2},
          'geometry': {
            'type': 'MultiPolygon',
            'coordinates': [
              [square(7.2, 46.2, 7.8, 46.8), square(7.4, 46.4, 7.6, 46.6)],
            ],
          },
        },
        {
          'type': 'Feature',
          'properties': {'value': 0, 'fill': '#AC2720', 'zIndex': 1},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [square(7.0, 46.0, 8.0, 47.0)],
          },
        },
      ],
    });
    expect(m.bands.map((b) => b.value), [0, 30]);
    expect(m.bands.last.color, const Color(0xFFFB6723));
    expect(m.validAt, DateTime.utc(2026, 12, 14, 6));
    expect(m.valueAt(const LatLng(46.3, 7.3)), 30);
    expect(m.valueAt(const LatLng(46.5, 7.5)), 0); // dans le trou
    expect(m.valueAt(const LatLng(46.1, 7.1)), 0);
    expect(m.valueAt(const LatLng(45.0, 7.1)), isNull);
  });

  test('frontière suisse', () {
    expect(inSwitzerland(const LatLng(46.95, 7.45)), isTrue); // Berne
    expect(inSwitzerland(const LatLng(46.02, 7.75)), isTrue); // Zermatt
    expect(inSwitzerland(const LatLng(46.80, 9.84)), isTrue); // Davos
    expect(inSwitzerland(const LatLng(45.92, 6.87)), isFalse); // Chamonix
    expect(inSwitzerland(const LatLng(45.74, 7.32)), isFalse); // Aoste
    expect(inSwitzerland(const LatLng(47.27, 11.39)), isFalse); // Innsbruck
    expect(inSwitzerland(const LatLng(46.20, 6.15)), isTrue); // Genève
  });
}
