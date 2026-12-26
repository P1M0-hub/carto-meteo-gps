import 'package:carto_meteo_gps/src/om_cache.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/snow_day.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Eau et type de neige : une demande refusée ne gêne pas la fiche.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    omCacheReset();
  });

  const p = LatLng(45.9, 6.9);
  for (final (name, code, body) in [
    ('quota', 429, '{"reason":"Daily API request limit exceeded."}'),
    ('variable refusée', 400, '{"error":true,"reason":"invalid"}'),
    ('variable absente', 200, '{"hourly":{"time":["2026-12-26T10:00"]}}'),
  ]) {
    test('$name : valeur inconnue, jamais de faux résultat', () async {
      final c = MockClient((_) async => http.Response(body, code));
      final f = await fetchSnowForecast(
        p,
        client: c,
      ).catchError((Object _) => null);
      expect(f, isNull);
      omCacheReset();
      final d = await fetchSnowDensity(
        p,
        client: c,
      ).catchError((Object _) => double.nan);
      expect(d.isNaN, isTrue);
    });
  }

  testWidgets('la fiche affiche « — » et le bouton « i »', (tester) async {
    await initializeDateFormatting('fr_FR');
    // Large : la police des tests est bien plus large que celle de l'appli.
    tester.view.physicalSize = const Size(900 * 2, 1600 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final hours = [
      for (var i = 0; i < 110; i++)
        HourlyWeather(
          time: DateTime(now.year, now.month, now.day, now.hour + i),
          temperature: -5,
          apparentTemperature: -9,
          precipProbability: 0,
          precipitation: 0,
          weatherCode: 0,
          cloudCover: 0,
          windSpeed: 10,
          windDirection: 300,
          windGusts: 20,
          freezingLevel: 1200,
          snowDepth: 0.85,
          snowfall: 0,
          sunshine: 0,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: WeatherPage(
          point: p,
          mode: SpotMode.neige,
          title: 'Test',
          avalanche: AvalancheData([], {}, []),
          debugWeather: PointWeather(
            model: weatherModels.first,
            elevation: 2000,
            hours: hours,
            daily: dailyFromHours(hours),
            freshSnow3d: 0,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('85 cm'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(2)); // eau et type de neige
    expect(find.text('inconnue'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(find.text('Limites'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text('Limites'), findsNothing);
  });
}
