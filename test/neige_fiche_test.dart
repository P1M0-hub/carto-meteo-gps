import 'dart:convert';

import 'package:carto_meteo_gps/src/om_cache.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _iso(DateTime t) => t.toIso8601String().substring(0, 16);

PointWeather _forecast(DateTime now, int hours, {bool snowfall = true}) =>
    parsePointWeather(
      {
        'hourly': {
          'time': [
            for (var i = 0; i < hours; i++) _iso(now.add(Duration(hours: i))),
          ],
          'temperature_2m': [for (var i = 0; i < hours; i++) -5.0],
          'precipitation': [for (var i = 0; i < hours; i++) 0.7],
          // 1 cm par heure sur 72 h, puis 5 cm par heure (non comptés).
          if (snowfall)
            'snowfall': [for (var i = 0; i < hours; i++) i <= 72 ? 1.0 : 5.0],
        },
      },
      weatherModels.first,
      now: now,
    );

void main() {
  final now = DateTime(2026, 12, 20, 12);

  test('Neige fraîche à venir : cumul des 72 prochaines heures', () {
    expect(_forecast(now, 110).freshSnowNext3d(now: now), 72);
    // Sans neige fraîche du modèle : déduite des précipitations
    // (0,7 mm d'eau par heure, 0,7 cm par mm).
    expect(
      _forecast(now, 110, snowfall: false).freshSnowNext3d(now: now),
      closeTo(72 * 0.7 * 0.7, 1e-6),
    );
    // Prévision trop courte : inconnue plutôt que sous-estimée.
    expect(_forecast(now, 30).freshSnowNext3d(now: now).isNaN, isTrue);
  });

  Map<String, dynamic> snow(double? water, double? depth) => {
    'hourly': {
      'time': [_iso(now), _iso(now.add(const Duration(hours: 1)))],
      'snow_depth_water_equivalent': [water, 999.0],
      'snow_depth': [depth, 1.0],
    },
  };

  test('densité de la neige : eau / hauteur, à l\'heure actuelle', () {
    expect(parseSnowDensity(snow(240, 0.8), now: now), closeTo(300, 1e-9));
    // Presque pas de neige, valeur absente ou impossible.
    expect(parseSnowDensity(snow(1, 0.01), now: now).isNaN, isTrue);
    expect(parseSnowDensity(snow(null, 0.8), now: now).isNaN, isTrue);
    expect(parseSnowDensity(snow(2000, 0.8), now: now).isNaN, isTrue);
    expect(parseSnowDensity(const {}, now: now).isNaN, isTrue);
  });

  test('eau dans la neige et niveaux', () {
    expect(snowWaterMm(0.85, 280), closeTo(238, 1e-9));
    expect(snowWaterMm(0, double.nan), 0);
    expect(snowWaterMm(double.nan, 280).isNaN, isTrue);
    expect(snowWaterMm(0.85, double.nan).isNaN, isTrue);
    expect([0.0, 99.0, 100.0, 250.0, 500.0].map(snowWaterLevel), [
      0,
      0,
      1,
      2,
      3,
    ]);
  });

  test('densité : une demande à part, un seul modèle, un appel', () async {
    SharedPreferences.setMockInitialValues({});
    omCacheReset();
    final asked = <Uri>[];
    final client = MockClient((r) async {
      if (r.url.path.startsWith('/data/')) return http.Response('{}', 404);
      asked.add(r.url);
      final h = DateTime.now().subtract(const Duration(minutes: 5));
      return http.Response(
        jsonEncode({
          'hourly': {
            'time': [_iso(h)],
            'snow_depth_water_equivalent': [90.0],
            'snow_depth': [0.3],
          },
        }),
        200,
      );
    });
    final d = await fetchSnowDensity(const LatLng(45.9, 6.9), client: client);
    expect(d, closeTo(300, 1e-9));
    expect(asked.single.queryParameters['models'], 'ecmwf_ifs025');
    expect(omCallsToday.value, 1);
  });
}
