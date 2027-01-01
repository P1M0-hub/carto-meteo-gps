import 'package:carto_meteo_gps/src/layers.dart';
import 'package:carto_meteo_gps/src/menu/flux.dart';
import 'package:carto_meteo_gps/src/menu/map_settings.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'première ouverture : le fond du mode, aussi sous les couches',
    () async {
      for (final (mode, id) in [
        (SpotMode.neige, 'opentopomap'),
        (SpotMode.simple, 'ign_plan'),
        (SpotMode.vent, 'opentopomap'),
      ]) {
        SharedPreferences.setMockInitialValues({'mode': mode.name});
        final s = MapSettings();
        await s.load();
        expect(s.layer.id, id);
        expect(s.viewLayer(data: true).id, id);
        expect(s.greyMode, isFalse);
      }
    },
  );

  test('chaque mode garde son fond ; celui de la V2 est repris', () async {
    SharedPreferences.setMockInitialValues({
      'mode': 'neige',
      'defaultOpenTopo': true,
      'layer': 'swisstopo',
    });
    final p = await SharedPreferences.getInstance();
    final s = MapSettings();
    await s.load();
    expect(s.layer.id, 'swisstopo');
    s.update(() => s.layer = baseLayer('ign_ortho'));
    await pumpEventQueue();
    await p.setString('mode', 'vent');
    await s.load();
    expect(s.layer.id, 'swisstopo');
    await p.setString('mode', 'neige');
    await s.load();
    expect(s.layer.id, 'ign_ortho');
  });

  test('Plan IGN : détaillé en France seulement', () {
    const chamonix = LatLng(45.92, 6.87), zurich = LatLng(47.37, 8.54);
    expect(ignPlanCovers(chamonix, 16), isTrue);
    expect(ignPlanCovers(zurich, 9), isTrue);
    expect(ignPlanCovers(zurich, 12), isFalse);
    expect(ignPlanCovers(const LatLng(41.5, 4.5), 12), isFalse); // au large
  });

  test('chaque mode garde son modèle météo', () async {
    SharedPreferences.setMockInitialValues({'model_raw': 'icon_ch1'});
    await setModelMode(ModelMode.raw);
    await useModelOf('neige');
    final before = selectedModel.value;
    final other = enabledModels.firstWhere((m) => m != before);
    await setSelectedModel(other);
    await useModelOf('vent');
    expect(selectedModel.value, before);
    await useModelOf('neige');
    expect(selectedModel.value, other);
    await useModelOf('');
    await setModelMode(ModelMode.pimo);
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
        expect(fluxInfo(id).name, isNot(id));
      }
    }
    expect(fluxOf(SpotMode.vent), contains('balises'));
    expect(fluxOf(SpotMode.simple), isNot(contains('balises')));
  });
}
