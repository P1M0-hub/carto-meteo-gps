import 'dart:io';
import 'dart:math' as math;

import 'package:carto_meteo_gps/src/radar.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

WeatherGrid _grid(List<DateTime> times, {double mm = 0, double snow = 0}) =>
    WeatherGrid(
      field: WeatherField.precipitation,
      model: const WeatherModel('x', 'x', 'x'),
      times: times,
      cells: [
        GridCell(
          const LatLng(46, 7),
          [for (final _ in times) mm],
          const [],
          layers: [
            [for (final _ in times) snow],
          ],
        ),
      ],
      dLat: 0.1,
      dLon: 0.1,
    );

/// Serveur de fichiers avec lecture partielle.
http.Client _server(List<int>? Function(Uri) file) => MockClient((req) async {
  final f = file(req.url);
  if (f == null) return http.Response('', 404);
  final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(req.headers['Range']!)!;
  final a = int.parse(m[1]!), b = int.parse(m[2]!) + 1;
  return http.Response.bytes(f.sublist(a, math.min(b, f.length)), 206);
});

void main() {
  test('adresse et heures des images', () {
    final now = DateTime.utc(2026, 12, 22, 0, 20);
    final s = radarSlots(now);
    expect(s.length, 13);
    expect(s.last, DateTime.utc(2026, 12, 22, 0, 15));
    expect(s.first, DateTime.utc(2026, 12, 21, 21, 15));
    expect(
      radarKey(s.first),
      '2026/12/21/OPERA/COMP/OPERA@20261121T2115@0@RATE.tiff'.replaceFirst(
        '20261121',
        '20261221',
      ),
    );
  });

  test('projection du composite (valeurs de PROJ)', () {
    for (final (lat, lon, x, y) in projRef) {
      final (px, py) = operaProject(LatLng(lat, lon));
      expect(px, closeTo(x, 1));
      expect(py, closeTo(y, 1));
    }
  });

  final now = DateTime.utc(2026, 12, 22, 12, 2);
  final alps = LatLngBounds(const LatLng(45.7, 6.5), const LatLng(46.1, 7.2));

  for (final p in [1, 3]) {
    test('lecture d\'une image (prédicteur $p)', () async {
      final f = File('test/fixtures/radar_p$p.tiff').readAsBytesSync();
      final g = await fetchRadarFrame(
        'https://x/$p',
        now,
        alps,
        snowShare: (_) => 1,
        client: _server((_) => f),
      );
      double at(LatLng p) => g!.cells
          .reduce(
            (a, b) =>
                const Distance()(a.center, p) < const Distance()(b.center, p)
                ? a
                : b,
          )
          .values[0];
      expect(at(const LatLng(45.92, 6.87)), 5.5);
      expect(g!.cells.first.layers[0][0], 1);
      expect(radarPartial(g), isFalse);
      // Rien détecté : zéro, pas « sans donnée ».
      final dry = await fetchRadarFrame(
        'https://x/$p',
        now,
        LatLngBounds(const LatLng(48, 2), const LatLng(48.5, 3)),
        snowShare: (_) => 0,
        client: _server((_) => f),
      );
      expect(dry!.cells.every((c) => c.values[0] == 0), isTrue);
    });
  }

  test('adresse de secours, images manquantes, zone non couverte', () async {
    final f = File('test/fixtures/radar_p1.tiff').readAsBytesSync();
    final c = _server(
      (u) =>
          u.toString().startsWith(radarBuckets[1]) && !u.path.contains('T1200')
          ? f
          : null,
    );
    final r = await fetchRadar(alps, snowShare: (_) => 0, now: now, client: c);
    expect(r.length, 12);
    expect(r.last.times[0].toUtc(), DateTime.utc(2026, 12, 22, 11, 45));
    final out = await fetchRadar(
      LatLngBounds(const LatLng(33, 10), const LatLng(33.5, 11)),
      snowShare: (_) => 0,
      now: now,
      client: c,
    );
    expect(out, isEmpty);
    final none = await fetchRadar(
      alps,
      snowShare: (_) => 0,
      now: now.add(const Duration(days: 1)),
      client: _server((_) => null),
    );
    expect(none, isEmpty);
  });

  test('zone hors de portée : voile gris, temps sec transparent', () async {
    final f = File('test/fixtures/radar_p1.tiff').readAsBytesSync();
    // À cheval sur la limite ouest de la couverture du fichier.
    final g = await fetchRadarFrame(
      'https://x/bord',
      now,
      LatLngBounds(const LatLng(50, -14), const LatLng(51, -8)),
      snowShare: (_) => 0,
      client: _server((_) => f),
    );
    expect(radarPartial(g!), isTrue);
    final img = await gridImage(g, 0, k: 1, missing: radarMissingColor);
    final px = (await img!.toByteData())!;
    final alphas = {
      for (var i = 3; i < px.lengthInBytes; i += 4) px.getUint8(i),
    };
    expect(alphas, {0, (radarMissingColor.a * 255).round()});
  });

  test('le radar, puis la prévision', () {
    final d = DateTime(2026, 12, 22);
    DateTime t(int h, [int m = 0]) => d.add(Duration(hours: h, minutes: m));
    final fc = _grid([t(11), t(12), t(13)]);
    final steps = precipSteps(fc, [
      _grid([t(11, 30)]),
      _grid([t(11, 45)]),
      _grid([t(12)]),
    ]);
    expect([for (final s in steps) s.radar], [true, true, true, false]);
    expect(steps.last.time, t(13));
    expect(steps.last.hour, 2);
    expect(precipSteps(fc, const []).length, 3);
  });

  test('pluie ou neige sous le radar', () {
    final t = DateTime(2026, 12, 22, 12);
    const p = LatLng(46, 7);
    // La prévision voit des précipitations : sa part de neige.
    expect(snowShareFrom(_grid([t], mm: 2, snow: 0.8), null, t)(p), 0.8);
    // Elle ne prévoyait rien : la température décide.
    expect(snowShareFrom(_grid([t]), _grid([t], mm: -3), t)(p), 1);
    expect(snowShareFrom(_grid([t]), _grid([t], mm: 6), t)(p), 0);
  });
}

/// lat, lon, x, y calculés avec PROJ.
const List<(double, double, double, double)> projRef = [
  (45.92, 6.87, 1706551.9, -3103780.3),
  (46.8, 8.23, 1814568.4, -3009841.1),
  (40, -5, 668193.1, -3631649.4),
  (65, 25, 2653855.8, -909331.9),
];
