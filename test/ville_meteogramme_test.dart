import 'package:carto_meteo_gps/src/geocoding.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';

HourlyWeather _h(
  DateTime t, {
  double p = 0,
  double t2m = 5,
  double snowfall = double.nan,
  double fl = 2000,
  int? code,
}) => HourlyWeather(
  time: t,
  temperature: t2m,
  apparentTemperature: double.nan,
  precipProbability: double.nan,
  precipitation: p,
  weatherCode: code,
  cloudCover: double.nan,
  windSpeed: double.nan,
  windDirection: double.nan,
  windGusts: double.nan,
  freezingLevel: fl,
  snowDepth: double.nan,
  snowfall: snowfall,
);

void main() {
  final t0 = DateTime(2026, 12, 17, 8);

  test('géocodage : lecture de la réponse Open-Meteo', () {
    final places = parsePlaces({
      'results': [
        {
          'name': 'Chamonix-Mont-Blanc',
          'latitude': 45.92375,
          'longitude': 6.86933,
          'elevation': 1035.0,
          'admin1': 'Auvergne-Rhône-Alpes',
          'country': 'France',
        },
        {'name': 'sans coordonnées'},
      ],
    });
    expect(places, hasLength(1));
    expect(places.single.point.latitude, closeTo(45.92, 0.01));
    expect(places.single.detail, 'Auvergne-Rhône-Alpes, France');
    expect(parsePlaces({}), isEmpty); // aucun résultat : pas de clé
  });

  test('pluie ou neige', () {
    // Neige fraîche du modèle : 1 cm ≈ 0,7 mm d'eau.
    expect(_h(t0, p: 1.4, snowfall: 1).snowShare, closeTo(0.5, 1e-9));
    expect(_h(t0, p: 1, snowfall: 0).snowShare, 0);
    // Sans neige fraîche : code météo, puis température.
    expect(_h(t0, p: 1, code: 73).snowShare, 1);
    expect(_h(t0, p: 1, code: 61, t2m: -3).snowShare, 0);
    expect(_h(t0, p: 1, t2m: -1).snowShare, 1);
    expect(_h(t0, p: 1, t2m: 1).snowShare, closeTo(0.5, 1e-9));
    expect(_h(t0, p: 0, t2m: -5).snowShare, 0);
  });

  test('5 jours : modèle court complété par Open-Meteo auto', () {
    final arome = PointWeather(
      model: modelById('meteofrance_arome_france'),
      elevation: 1000,
      hours: [
        for (var i = 0; i < 48; i++)
          _h(t0.add(Duration(hours: i)), fl: i < 10 ? double.nan : 1500),
      ],
      daily: const [],
    );
    final auto = PointWeather(
      model: weatherModels.first,
      elevation: 1000,
      hours: [
        for (var i = 0; i < 112; i++)
          _h(t0.add(Duration(hours: i)), t2m: -2, fl: 900),
      ],
      daily: const [],
    );
    expect(needsFallback(arome, now: t0), isTrue);
    expect(needsFallback(auto, now: t0), isFalse);
    final w = mergeWithFallback(arome, auto);
    expect(w.hours, hasLength(112));
    expect(w.model.name, 'AROME');
    expect(w.fallbackModel?.name, 'Open-Meteo auto');
    expect(w.fallbackFrom, t0.add(const Duration(hours: 48)));
    // Heures du modèle gardées telles quelles, isotherme complétée.
    expect(w.hours[5].temperature, 5);
    expect(w.hours[5].freezingLevel, 900);
    expect(w.hours[20].freezingLevel, 1500);
    expect(w.hours[60].temperature, -2);
    expect(w.daily.length, greaterThanOrEqualTo(4));
  });
}
