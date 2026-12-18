import 'package:carto_meteo_gps/src/meteo3d.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('page 3D : MapLibre embarqué et point de départ', () async {
    final h = await meteo3dHtml(const LatLng(45.045, 6.306), 'La Grave');
    expect(h, isNot(contains('<!--MAPLIBRE')));
    expect(h, isNot(contains('unpkg.com')));
    expect(
      h,
      contains(
        'window.SPOT_START={"lat":45.045,"lon":6.306,"name":"La Grave"}',
      ),
    );
    expect(h, contains('maplibregl'));
    // Le point de départ est défini avant le script de la page.
    expect(
      h.indexOf('window.SPOT_START'),
      lessThan(h.indexOf('const START = window.SPOT_START')),
    );
  });
}
