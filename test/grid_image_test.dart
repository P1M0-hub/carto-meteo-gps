import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('image : un pixel par case avec k = 1', (tester) async {
    final g = WeatherGrid(
      field: WeatherField.sunshine,
      model: const WeatherModel('x', 'x', 'x'),
      times: [DateTime(2026, 12, 12)],
      cells: [
        for (var r = 0; r < 2; r++)
          for (var c = 0; c < 3; c++)
            GridCell(LatLng(46 + r * 0.1 + 0.05, 7 + c * 0.2 + 0.1), [
              r * 50.0 + c * 10,
            ], const []),
      ],
      dLat: 0.1,
      dLon: 0.2,
    );
    final b = gridBounds(g);
    expect(b.south, closeTo(46, 1e-9));
    expect(b.east, closeTo(7.6, 1e-9));
    final img = await tester.runAsync(() => gridImage(g, 0, k: 1));
    expect(img!.width, 3);
    expect(img.height, 2);
    final big = await tester.runAsync(() => gridImage(g, 0, k: 8));
    expect(big!.width, 24);
  });
}
