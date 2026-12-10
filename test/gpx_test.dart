import 'package:carto_meteo_gps/src/gpx.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('GPX : écriture puis relecture', () {
    final t0 = DateTime.utc(2026, 12, 10, 9);
    final pts = [
      TrackPoint(const LatLng(46.5, 7.0), t0, elevation: 1000),
      TrackPoint(const LatLng(46.501, 7.0), t0.add(const Duration(minutes: 1)),
          elevation: 1010),
      TrackPoint(const LatLng(46.502, 7.0), t0.add(const Duration(minutes: 2)),
          elevation: 1005),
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
}
