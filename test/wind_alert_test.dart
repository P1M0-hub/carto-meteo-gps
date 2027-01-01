import 'dart:io';

import 'package:carto_meteo_gps/src/meteogram.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/wind_alert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

HourlyWeather _h(int i, {double wind = 10, double gust = 90, double mm = 0}) =>
    HourlyWeather(
      time: DateTime(2027, 1, 2, i),
      temperature: 1,
      apparentTemperature: 0,
      precipProbability: 0,
      precipitation: mm,
      weatherCode: null,
      cloudCover: 0,
      windSpeed: wind,
      windDirection: 200,
      windGusts: gust,
      freezingLevel: 2000,
      snowDepth: 0,
    );

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  test('alerte vent : vent moyen de plus de 25 nœuds, pas les rafales', () {
    expect(isStrongWind(46.3), isFalse); // 25,0 nœuds
    expect(isStrongWind(46.4), isTrue);
    expect(isStrongWind(double.nan), isFalse);
    final r = strongWinds([
      for (final (i, v) in [10.0, 50.0, 60.0, 10.0, 47.0].indexed)
        _h(i, wind: v),
    ]);
    expect(
      [for (final s in r) (s.from, s.to, s.kt.round())],
      [(1, 2, 32), (4, 4, 25)],
    );
    expect(
      File('assets/meteo3d/meteo3d.html').readAsStringSync(),
      contains('STRONG_WIND_KT = $strongWindKt, KMH_PER_KT = $kmhPerKnot;'),
    );
  });

  testWidgets('météogramme : alerte avec les heures, sinon rien', (t) async {
    Future<void> show(double wind) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Meteogram(
              hours: [
                for (var i = 0; i < 48; i++)
                  _h(i, wind: i >= 21 && i < 26 ? wind : 10),
              ],
              mode: SpotMode.vent,
            ),
          ),
        ),
      ),
    );
    await show(50);
    expect(
      find.text('Attention vent fort : jusqu\'à 27 nœuds'),
      findsOneWidget,
    );
    expect(
      find.text('Vent moyen, samedi de 21 h à dimanche 2 h'),
      findsOneWidget,
    );
    await show(40);
    expect(find.textContaining('Attention'), findsNothing);
  });

  test('limite pluie-neige', () {
    // Sans pluie : où il fait 1 °C, sous l'isotherme 0 °C.
    expect(rainSnowLimit(freezingLevel: 2000), closeTo(1846, 1));
    expect(rainSnowLimit(freezingLevel: 100), 0);
    expect(rainSnowLimit(freezingLevel: double.nan), isNaN);
    // Il neige encore à 1,5 °C : la limite descend.
    expect(
      rainSnowLimit(freezingLevel: 2000, temperature: 1.5, snowShare: 1),
      closeTo(1615, 1),
    );
    // Fortes pluies sans vent, heure après heure : isothermie.
    expect(isothermyDrop(0.5), 0);
    expect(isothermyDrop(20), closeTo(532, 1));
    final wet = rainSnowLimits([
      for (var i = 0; i < 6; i++) _h(i, wind: 2, mm: 5),
    ]);
    expect(wet.last, lessThan(wet.first));
    final windy = rainSnowLimits([
      for (var i = 0; i < 6; i++) _h(i, wind: 30, mm: 5),
    ]);
    expect(windy.last, windy.first);
  });
}
