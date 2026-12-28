import 'package:carto_meteo_gps/src/country_grid.dart';
import 'package:carto_meteo_gps/src/meteo3d.dart';
import 'package:carto_meteo_gps/src/om_cache.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('page 3D : MapLibre embarqué et point de départ', () async {
    final h = await meteo3dHtml(
      const LatLng(45.045, 6.306),
      'La Grave',
      SpotMode.neige,
    );
    expect(h, isNot(contains('<!--MAPLIBRE')));
    expect(h, isNot(contains('unpkg.com')));
    expect(
      h,
      contains(
        'window.SPOT_START={"lat":45.045,"lon":6.306,"name":"La Grave",',
      ),
    );
    expect(h, contains('maplibregl'));
    // Le point de départ est défini avant le script de la page.
    expect(
      h.indexOf('window.SPOT_START'),
      lessThan(h.indexOf('const START = window.SPOT_START')),
    );
  });

  test('page 3D : neige au sol en mode Neige seulement', () async {
    const p = LatLng(45.045, 6.306);
    for (final mode in SpotMode.values) {
      final snow = mode == SpotMode.neige;
      expect(await meteo3dHtml(p, null, mode), contains('"snow":$snow,'));
      expect(meteo3dWebUrl(p, null, mode).contains('neige=0'), !snow);
    }
  });

  test('pays des points', () {
    expect(pimoCountryAt(const LatLng(45.92, 6.87)), 'fr'); // Chamonix
    expect(pimoCountryAt(const LatLng(42.15, 9.1)), 'fr'); // Corse
    expect(pimoCountryAt(const LatLng(46.02, 7.75)), 'ch'); // Zermatt
    expect(pimoCountryAt(const LatLng(46.54, 12.14)), 'it'); // Cortina
    expect(pimoCountryAt(const LatLng(47.27, 11.39)), 'at'); // Innsbruck
    expect(pimoCountryAt(const LatLng(69.65, 18.96)), 'no'); // Tromsø
    expect(pimoCountryAt(const LatLng(37.05, -3.31)), isNull); // Mulhacén
    expect(pimoCountryAt(const LatLng(46.38, 13.84)), isNull); // Triglav
    expect(pimoCountryAt(const LatLng(56.8, -5)), isNull); // Ben Nevis
    expect(pimoCountryAt(const LatLng(47.3, -71.2)), isNull); // Québec
  });

  test('3D : Pimotatique, ou automatique léger ailleurs', () async {
    const zermatt = LatLng(46.02, 7.75), triglav = LatLng(46.38, 13.84);
    SharedPreferences.setMockInitialValues({'modelMode': 'auto'});
    await loadSelectedModel();
    expect(selectedModel.value.id, autoModelId);
    // Le mode Automatique complet n'est plus proposé.
    expect(
      [for (final s in meteo3dSources()) s['id']],
      [
        for (final c in modelCountries) 'pimo_${c.code}',
        'auto_light',
        for (final m in weatherModels)
          if (m.id != 'best_match') m.id,
      ],
    );
    expect(
      {for (final s in meteo3dSources()) s['group']},
      {'Plusieurs modèles', 'Un seul modèle'},
    );
    expect(model3dAt(zermatt).id, 'pimo_ch');
    expect(model3dAt(triglav).id, 'auto_light');
    final h = await meteo3dHtml(triglav, null, SpotMode.simple);
    expect(h, contains('"models":["best_match"],"source":"auto_light"'));

    // Pimotatique : le choix de Spot reste, sauf hors des cinq pays.
    await setModelMode(ModelMode.pimo);
    await setSelectedModel(modelById('pimo_fr'));
    expect(model3dAt(zermatt).id, 'pimo_fr');
    expect(model3dAt(triglav).id, 'auto_light');

    // Données brutes : le modèle choisi, partout.
    await setModelMode(ModelMode.raw);
    await setSelectedModel(modelById('icon_d2'));
    expect(model3dAt(triglav).id, 'icon_d2');
  });

  test('3D : chaque choix reste sous le quota à la minute', () {
    // 81 points, 13 variables (load() dans meteo3d.html).
    for (final m in [autoLight3d, for (final c in modelCountries) c.model]) {
      final w = omWeight(variables: 13, models: m.requestModels.length);
      expect(81 * w, lessThan(500), reason: m.name);
    }
    // Modèle seul : complété par best_match dans la page.
    expect(81 * omWeight(variables: 13, models: 2), lessThan(500));
  });
}
