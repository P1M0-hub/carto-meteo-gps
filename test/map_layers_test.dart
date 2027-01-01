import 'package:carto_meteo_gps/src/couches/map_layer.dart';
import 'package:carto_meteo_gps/src/couches/map_layers.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var mode = SpotMode.neige;

  MapLayers layers() => MapLayers(
    MapHost(
      context: () => throw StateError('pas d\'écran'),
      mounted: () => true,
      mode: () => mode,
      map: MapController(),
      save: () async {},
      showWeather: (_, {title}) {},
      showTrack: (_, {draw = false}) {},
    ),
  );

  test('chaque mode propose des couches connues', () {
    final l = layers();
    const alone = {'slopes', 'outings', 'webcams', 'huts', 'avalanche'};
    for (mode in SpotMode.values) {
      for (final id in l.menu) {
        expect(l.isOn(id), isFalse);
        expect(
          alone.contains(id) ||
              id == 'balises' ||
              WeatherField.values.any((f) => f.name == id),
          isTrue,
          reason: id,
        );
      }
    }
    l.dispose();
  });

  test('réglages des couches gardés pour chaque mode', () async {
    SharedPreferences.setMockInitialValues({
      'slopes_neige': true,
      'huts_neige': true,
      'huts_vent': true, // pas au menu de Spot Vent
      'windStations': true,
      'webcams': true, // ancien réglage, de Spot Neige seulement
      'slopeOpacity': 0.3, // ancien réglage
    });
    final p = await SharedPreferences.getInstance();
    final l = layers();
    mode = SpotMode.neige;
    l.read(p);
    expect((l.slopes.on, l.huts.on, l.webcams.on), (true, true, true));
    expect((l.balises.on, l.avalanche.on), (false, false));
    expect(l.host.opacity.of('slopes'), 0.3);
    expect(l.coversMap, isFalse);
    await l.write(p);
    expect(p.getBool('webcams_neige'), isTrue);
    expect(p.getDouble('opacity_slopes'), 0.3);

    mode = SpotMode.vent;
    l.reset();
    l.read(p);
    expect((l.slopes.on, l.huts.on, l.webcams.on), (false, false, false));
    expect(l.balises.on, isTrue);
    l.dispose();
  });

  test('sources citées une seule fois', () {
    final l = layers();
    l.slopes.on = true;
    expect(
      l.credits(['© IGN – Géoplateforme']).where((c) => c.contains('IGN')),
      hasLength(1),
    );
    expect(l.credits(['© OpenTopoMap']), contains('© IGN'));
    l.dispose();
  });
}
