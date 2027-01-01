import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/meteogram.dart';
import 'package:carto_meteo_gps/src/radar_point.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('nuanciers : seuils', () {
    expect(colorFor(WeatherField.wind, 11), isNull); // rien sous 12 km/h
    expect(colorFor(WeatherField.wind, 13), const Color(0xFF59CC00));
    expect(colorFor(WeatherField.wind, 200), const Color(0xFFCC00B1));
    expect(colorFor(WeatherField.precipitation, 0.1), isNull);
    expect(colorFor(WeatherField.precipitation, 0.5), const Color(0xFF9E849A));
    expect(colorFor(WeatherField.precipitation, 70), const Color(0xFFAC00DB));
    expect(colorFor(WeatherField.snowDepth, 0.5), isNull);
    expect(colorFor(WeatherField.snowDepth, 250), const Color(0xFF054F8C));
    expect(colorFor(WeatherField.freshSnow, 25), const Color(0xFF53BD9F));
    expect(legendNumber(0.2), '0,2');
  });

  test('nébulosité : 3 étages, ciel clair transparent', () {
    final clear = GridCell(
      const LatLng(46, 7),
      [0],
      const [],
      layers: [
        [0],
        [0],
        [0],
      ],
    );
    expect(cloudPixel(clear, 0), isNull);
    final low = GridCell(
      const LatLng(46, 7),
      [100],
      const [],
      layers: [
        [100],
        [0],
        [50],
      ],
    );
    final p = cloudPixel(low, 0)!;
    // Nuages bas par-dessus : bleu dominant, presque opaque.
    expect(p.$3, greaterThan(p.$1));
    expect(p.$4, greaterThan(0.9));
  });

  test('avalanche : anciens massifs écartés, liens par zone', () {
    final j = {
      'features': [
        for (final (id, end) in [
          ('AT-07-01', null),
          ('AT-07-99', '2020-01-01'),
        ])
          {
            'properties': {'id': id, 'end_date': end},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [10, 47],
                  [11, 47],
                  [11, 48],
                  [10, 47],
                ],
              ],
            },
          },
      ],
    };
    final r = parseAvalancheRegions(j, now: DateTime(2026, 12, 12));
    expect(r.map((e) => e.id), ['AT-07-01']);
    expect(avalancheBulletinUrl('FR-01'), contains('meteofrance'));
    expect(avalancheBulletinUrl('IT-32-BZ-20'), contains('avalanche.report'));
    expect(avalancheBulletinUrl('IT-23-AO-01'), contains('aineva'));
    expect(avalancheBulletinUrl('CH-4211'), contains('whiterisk'));
  });

  test('point : soleil, nuages par altitude, lever et coucher', () {
    final now = DateTime(2026, 12, 12, 10);
    final times = [
      for (var i = 0; i < 30; i++)
        now.add(Duration(hours: i)).toIso8601String().substring(0, 16),
    ];
    final j = <String, dynamic>{
      'hourly': {
        'time': times,
        'temperature_2m': [for (var i = 0; i < 30; i++) 2.0],
        'sunshine_duration': [for (var i = 0; i < 30; i++) 1800],
        'is_day': [for (var i = 0; i < 30; i++) 1],
        'cloud_cover_low': [for (var i = 0; i < 30; i++) 80],
        'cloud_cover_mid': [for (var i = 0; i < 30; i++) 10],
        'cloud_cover_high': [for (var i = 0; i < 30; i++) 0],
      },
      'daily': {
        'sunrise': ['2026-12-12T08:09'],
        'sunset': ['2026-12-12T16:38'],
      },
    };
    final w = parsePointWeather(j, weatherModels.first, now: now);
    expect(w.now!.sunshine, 30);
    expect(w.now!.isDay, isTrue);
    // Pas de niveaux de pression : bas / moyens / hauts par tranche d'altitude.
    expect(w.now!.cloudLevels.first, 80);
    expect(w.now!.cloudLevels.last, 0);
    expect(w.sunrises.single, DateTime(2026, 12, 12, 8, 9));
  });

  for (final mode in SpotMode.values) {
    testWidgets('météogramme ${mode.name} : dessin complet (aperçu en PNG)', (
      tester,
    ) async {
      await initializeDateFormatting('fr_FR');
      // Vraie police pour l'aperçu.
      final dir =
          '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}'
          '/bin/cache/artifacts/material_fonts';
      final out = Platform.environment['METEOGRAM_PNG'];
      if (out != null && File('$dir/Roboto-Regular.ttf').existsSync()) {
        final loader = FontLoader('Roboto')
          ..addFont(
            Future.value(
              ByteData.sublistView(
                File('$dir/Roboto-Regular.ttf').readAsBytesSync(),
              ),
            ),
          )
          ..addFont(
            Future.value(
              ByteData.sublistView(
                File('$dir/Roboto-Bold.ttf').readAsBytesSync(),
              ),
            ),
          );
        await loader.load();
      }
      final start = DateTime(2026, 12, 12, 13);
      final rnd = math.Random(3);
      final hours = [
        for (var i = 0; i < 107; i++)
          () {
            final t = start.add(Duration(hours: i));
            final day = t.hour >= 8 && t.hour < 17;
            final rain =
                1.6 * math.exp(-math.pow((i - 23) / 4, 2)) +
                0.6 * math.exp(-math.pow((i - 47) / 3, 2)) +
                1.4 * math.exp(-math.pow((i - 72) / 5, 2));
            // Pluie qui tourne à la neige quand l'isotherme descend.
            final fl = 2400 - 1700 * math.exp(-math.pow((i - 75) / 14, 2));
            final snowCm = i > 64
                ? rain * 0.9 * math.min(1, (i - 64) / 6)
                : 0.0;
            return HourlyWeather(
              time: t,
              temperature:
                  3 + 3.5 * math.sin((t.hour - 9) / 24 * 2 * math.pi) + i / 40,
              apparentTemperature: double.nan,
              precipProbability: double.nan,
              precipitation: rain < 0.15 ? 0 : rain,
              weatherCode: rain > 0.3 ? 61 : (i % 24 < 10 ? 2 : 0),
              cloudCover: rain > 0.2 ? 90 : 30,
              // Vent fort vers la 75e heure (alerte).
              windSpeed:
                  12 +
                  8 * math.sin(i / 9) +
                  rnd.nextDouble() * 3 +
                  40 * math.exp(-math.pow((i - 75) / 8, 2)),
              windDirection: (200 + 60 * math.sin(i / 20)) % 360,
              windGusts:
                  25 +
                  12 * math.sin(i / 9) +
                  rnd.nextDouble() * 6 +
                  50 * math.exp(-math.pow((i - 75) / 8, 2)),
              freezingLevel: fl,
              snowDepth: 0.4,
              snowfall: rain < 0.15 ? 0 : snowCm,
              showers: i > 18 && i < 30 && rain >= 0.15 ? rain * 0.5 : 0.0,
              source: i < 35 ? 'AROME HD' : (i < 80 ? 'ARPEGE' : 'ECMWF IFS'),
              fromFallback: i >= 35,
              isDay: day,
              sunshine: day
                  ? math.max(0, 60 - rain * 60 - rnd.nextDouble() * 15)
                  : 0,
              cloudLevels: [
                for (final km in cloudLevelsKm)
                  (100 *
                          (0.9 *
                                  math.exp(
                                    -math.pow((i - 24) / 9, 2) -
                                        math.pow((km - 2.5) / 2.5, 2),
                                  ) +
                              0.5 *
                                  math.exp(
                                    -math.pow((i - 70) / 10, 2) -
                                        math.pow((km - 8.5) / 1, 2),
                                  )))
                      .clamp(0, 100)
                      .toDouble(),
              ],
            );
          }(),
      ];
      final key = GlobalKey();
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: RepaintBoundary(
              key: key,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Meteogram(
                  hours: hours,
                  mode: mode,
                  sunrises: [
                    for (var d = 0; d < 5; d++)
                      DateTime(2026, 12, 12 + d, 8, 9 + d ~/ 2),
                  ],
                  sunsets: [
                    for (var d = 0; d < 5; d++)
                      DateTime(2026, 12, 12 + d, 16, 38 + d ~/ 2),
                  ],
                  fallbackName: 'Automatique',
                  // Deux heures mesurées par le radar, puis deux estimées.
                  radar: const [
                    RadarHour(0.8, estimate: false),
                    RadarHour(1.6, estimate: false),
                    RadarHour(2.4, estimate: true),
                    RadarHour(1.1, estimate: true),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // Chaque mode a sa légende.
      final snow = mode == SpotMode.neige;
      expect(find.text('Isotherme 0 °C'), snow ? findsOneWidget : findsNothing);
      expect(
        find.text('Vent moyen (couleurs de la carte)'),
        mode == SpotMode.vent ? findsOneWidget : findsNothing,
      );
      if (out != null) {
        await tester.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = await b.toImage(pixelRatio: 2);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File(out.replaceFirst('.png', '-${mode.name}.png'))
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    });
  }
}
