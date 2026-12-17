import 'package:carto_meteo_gps/src/gpx.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('GPX : écriture puis relecture', () {
    final t0 = DateTime.utc(2026, 12, 10, 9);
    final pts = [
      TrackPoint(const LatLng(46.5, 7.0), t0, elevation: 1000),
      TrackPoint(
        const LatLng(46.501, 7.0),
        t0.add(const Duration(minutes: 1)),
        elevation: 1010,
      ),
      TrackPoint(
        const LatLng(46.502, 7.0),
        t0.add(const Duration(minutes: 2)),
        elevation: 1005,
      ),
    ];
    final xml = buildGpx('Test <&>', pts);
    expect(xml, contains('Test &lt;&amp;&gt;'));
    final back = parseGpx(xml);
    expect(back.length, 3);
    expect(back[1].elevation, 1010);
    expect(back[2].time, pts[2].time);
    final s = TrackStats(back);
    expect(s.distanceMeters, closeTo(222, 2));
    expect(s.duration, const Duration(minutes: 2));
    expect(s.ascent, 10);
  });

  test('Codes météo', () {
    expect(describeWeatherCode(0).$2, 'Ciel clair');
    expect(windDirectionName(225), 'SO');
  });

  test('Modèle sans précipitations (ex. AROME HD) : valeurs absentes', () {
    final now = DateTime(2026, 12, 10, 10);
    final times = [
      for (var i = 0; i < 30; i++)
        now.add(Duration(hours: i)).toIso8601String().substring(0, 16),
    ];
    final j = <String, dynamic>{
      'elevation': 1200,
      'hourly': {
        'time': times,
        'temperature_2m': [
          for (var i = 0; i < 30; i++) i < 24 ? 1.0 * i : null,
        ],
        'precipitation': [for (var i = 0; i < 30; i++) null],
        'wind_speed_10m': [for (var i = 0; i < 30; i++) 10],
      },
    };
    final w = parsePointWeather(
      j,
      modelById('meteofrance_arome_france_hd'),
      now: now,
    );
    expect(w.model.id, 'meteofrance_arome_france_hd');
    expect(w.hours.length, 24); // heures sans température retirées
    expect(w.now!.precipitation.isNaN, isTrue);
    expect(w.now!.cloudCover.isNaN, isTrue);
    expect(w.daily.first.tMax, 13);
    expect(w.daily.first.precipitation.isNaN, isTrue);
  });
}
