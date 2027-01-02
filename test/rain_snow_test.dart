import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/meteo3d.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('part de neige : température, puis neige du modèle', () {
    expect(snowShareFromTemperature(-5), 1);
    expect(snowShareFromTemperature(0), 1);
    expect(snowShareFromTemperature(1), 0.5);
    expect(snowShareFromTemperature(2), 0);
    expect(snowShareFromTemperature(double.nan), 0);
    expect(precipSnowShare(10, 7), 1);
    expect(precipSnowShare(10, 3.5), closeTo(0.5, 1e-9));
    expect(precipSnowShare(0, 1), 0);
  });

  test('carte : la neige garde les couleurs d\'intensité de la pluie', () {
    for (final (mm, color) in precipitationScale) {
      for (final share in [0.0, 0.5, 1.0]) {
        final cell = GridCell(
          const LatLng(46, 7),
          [mm],
          const [],
          layers: [
            [share],
          ],
        );
        expect(cellColor(WeatherField.precipitation, cell, 0), color);
      }
    }
    expect(precipColor(0.1), isNull);
  });

  test(
    'vue 3D : les nombres de la carte, dans l\'appli et sur le web',
    () async {
      final rule = 'window.SPOT_RAIN_SNOW=${jsonEncode(rainSnowRule)};';
      final page = await meteo3dHtml(const LatLng(46, 7), null, SpotMode.neige);
      expect(page, contains(rule));
      expect(
        page.indexOf(rule),
        lessThan(page.indexOf('const SNOW = window.SPOT_RAIN_SNOW')),
      );
      final site = Directory.systemTemp.createTempSync('meteo3d');
      addTearDown(() => site.deleteSync(recursive: true));
      final r = Process.runSync('bash', ['tool/meteo3d_web.sh', site.path]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(
        File('${site.path}/meteo3d/index.html').readAsStringSync(),
        contains(rule),
      );
    },
  );

  test('vue 3D : même part de neige que la carte', () {
    final page = File('assets/meteo3d/meteo3d.html').readAsStringSync();
    final start = page.indexOf('function snowShares(');
    final fn = page.substring(start, page.indexOf('\n}', start) + 2);
    final hours = {
      'time': [0, 1, 2],
      'precipitation_a': [2.0, 1.0, 3.0],
      'snowfall_a': [null, 0.35, 0.0],
      'precipitation_b': [2.0, 9.0, 9.0],
      'snowfall_b': [0.7, 9.0, 9.0],
      'temperature_2m_a': [0, 0, 0],
      'temperature_2m_b': [0, 0, 0],
    };
    final r = Process.runSync('node', [
      '-e',
      'const SNOW=${jsonEncode(rainSnowRule)};$fn;'
          'console.log(JSON.stringify(snowShares(${jsonEncode(hours)},["a","b"])))',
    ]);
    final js = (jsonDecode('${r.stdout}') as List).cast<num>();
    final dart = snowShareSeries(hours, ['a', 'b']);
    for (var k = 0; k < 3; k++) {
      expect(js[k], closeTo(dart[k], 1e-9));
    }
  }, skip: Process.runSync('which', ['node']).exitCode != 0);
}
