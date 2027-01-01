import 'package:carto_meteo_gps/src/layers.dart';
import 'package:carto_meteo_gps/src/menu/flux.dart';
import 'package:carto_meteo_gps/src/menu/map_settings.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('première ouverture : OpenTopoMap, et gris sous les couches', () async {
    SharedPreferences.setMockInitialValues({'layer': 'swisstopo'});
    final s = MapSettings();
    await s.load();
    expect(s.layer.id, 'opentopomap');
    expect(s.viewLayer(data: false).id, 'opentopomap');
    expect(s.viewLayer(data: true).id, 'ign_plan');
    expect(s.greyMode, isTrue);
  });

  test('un réglage prévient la carte et se retrouve au lancement', () async {
    SharedPreferences.setMockInitialValues({
      'mode': 'vent',
      'defaultOpenTopo': true,
    });
    final s = MapSettings();
    await s.load();
    expect(s.mode, SpotMode.vent);
    var told = 0;
    s.addListener(() => told++);
    s.update(() {
      s.layer = allBaseLayers.firstWhere((l) => l.id == 'swisstopo');
      s.layerBaseId = 'same';
      s.greyMode = false;
      s.overlayIds.add('ch_chemins');
      s.shownLayerIds.remove('swisstopo');
    });
    expect(told, 1);
    await pumpEventQueue();

    final again = MapSettings();
    await again.load();
    expect(again.layer.id, 'swisstopo');
    expect(again.viewLayer(data: true).id, 'swisstopo');
    expect(again.greyMode, isFalse);
    expect(again.overlayIds, {'ch_chemins'});
    // Le fond choisi reste proposé, même décoché.
    expect(again.shownLayers.map((l) => l.id), contains('swisstopo'));
  });

  test('chaque couche proposée a un nom', () {
    for (final m in SpotMode.values) {
      for (final id in fluxOf(m)) {
        expect(fluxInfo(id).$1, isNot(id));
      }
    }
    expect(fluxOf(SpotMode.vent), contains('balises'));
    expect(fluxOf(SpotMode.simple), isNot(contains('balises')));
  });
}
