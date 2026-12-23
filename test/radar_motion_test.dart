import 'dart:math' as math;
import 'dart:typed_data';

import 'package:carto_meteo_gps/src/radar.dart';
import 'package:carto_meteo_gps/src/radar_motion.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _side = 256;

/// Averses déplacées de ([dx], [dy]) pixels ; bande ouest hors de portée.
RadarField _field(double dx, double dy, {bool dry = false}) {
  final mm = Float32List(_side * _side);
  const spots = [
    (60.0, 70.0, 9.0, 6.0),
    (130.0, 120.0, 14.0, 3.0),
    (95.0, 180.0, 7.0, 10.0),
    (190.0, 60.0, 11.0, 4.0),
    (180.0, 200.0, 8.0, 7.0),
  ];
  for (var y = 0; y < _side; y++) {
    for (var x = 0; x < _side; x++) {
      var v = 0.0;
      if (!dry) {
        for (final (cx, cy, r, m) in spots) {
          final ex = x - cx - dx, ey = y - cy - dy;
          v += m * math.exp(-(ex * ex + ey * ey) / (2 * r * r));
        }
      }
      mm[y * _side + x] = x < 10 ? double.nan : (v < 0.1 ? 0 : v);
    }
  }
  return RadarField(_side, _side, 0, 0, 2000, mm);
}

RadarEstimateInput _input(List<RadarField> f, List<(double, double)> pts) =>
    RadarEstimateInput(
      f,
      [for (var i = 1; i < f.length; i++) 1],
      // Centre du pixel (x, y).
      Float64List.fromList([for (final p in pts) (p.$1 + 0.5) * 2000]),
      Float64List.fromList([for (final p in pts) -(p.$2 + 0.5) * 2000]),
    );

void main() {
  test('mouvement retrouvé, au dixième de pixel', () {
    final m = radarMotion(
      [_field(0, 0), _field(5.4, -2.7), _field(10.8, -5.4)],
      [1, 1],
    )!;
    final (dx, dy) = m.at(128, 128);
    expect(dx, closeTo(5.4, 0.3));
    expect(dy, closeTo(-2.7, 0.3));
  });

  test('image manquante : deux images séparées d\'une demi-heure', () {
    final m = radarMotion([_field(0, 0), _field(10, 4)], [2])!;
    final (dx, dy) = m.at(128, 128);
    expect(dx, closeTo(5, 0.3));
    expect(dy, closeTo(2, 0.3));
  });

  test('les averses avancent, sans données venues de hors de portée', () {
    final out = extrapolateRadar(
      _input(
        [_field(0, 0), _field(5, 0), _field(10, 0)],
        [(140, 120), (170, 120), (15, 120)],
      ),
    );
    expect(out.length, radarEstimateSteps);
    // La grosse averse, centrée en 140, sera en 170 après 1 h 30.
    expect(out[5][1], closeTo(3, 0.4));
    expect(out[5][0], lessThan(1));
    // Près du bord, l'air vient d'une zone que le radar ne voit pas.
    expect(out[5][2], isNaN);
  });

  test('temps sec : reste sec ; pluie sans mouvement mesurable : rien', () {
    final dry = _field(0, 0, dry: true);
    final out = extrapolateRadar(_input([dry, dry], [(128, 128)]));
    expect(out.length, radarEstimateSteps);
    expect(out.every((v) => v[0] == 0), isTrue);
    expect(
      extrapolateRadar(_input([dry, _field(0, 0)], [(128, 128)])),
      isEmpty,
    );
  });

  test('radar trop ancien : pas de prolongement', () async {
    final t = DateTime(2026, 12, 23, 12);
    WeatherGrid g(DateTime t) => WeatherGrid(
      field: WeatherField.precipitation,
      model: radarModel,
      times: [t],
      cells: [
        GridCell(const LatLng(46, 7), [1], const []),
      ],
      dLat: 0.1,
      dLon: 0.1,
    );
    final e = await fetchRadarEstimate(gridBounds(g(t)), [
      g(t.subtract(radarStep)),
      g(t),
    ], now: t.add(const Duration(hours: 1)));
    expect(e, isEmpty);
  });

  test('curseur : radar, estimation, puis prévision après elle', () {
    final d = DateTime(2026, 12, 23, 12);
    WeatherGrid g(List<DateTime> times) => WeatherGrid(
      field: WeatherField.precipitation,
      model: radarModel,
      times: times,
      cells: const [],
      dLat: 0.1,
      dLon: 0.1,
    );
    final steps = precipSteps(
      g([for (var h = 0; h < 4; h++) d.add(Duration(hours: h))]),
      [
        g([d]),
      ],
      [
        for (var k = 1; k <= 6; k++) g([d.add(radarStep * k)]),
      ],
    );
    expect(steps.where((s) => s.radar).length, 1);
    expect(steps.where((s) => s.estimate).length, 6);
    // Dernière estimation à 13 h 30 : la prévision reprend à 14 h.
    expect(steps.firstWhere((s) => s.forecast).time.hour, 14);
  });
}
