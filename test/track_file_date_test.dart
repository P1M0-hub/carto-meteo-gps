import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('date d\'une trace lue dans le nom du fichier', () {
    expect(trackFileDate('20261216_101500.gpx'), DateTime(2026, 12, 16, 10, 15));
    expect(trackFileDate('ma-trace.gpx'), isNull);
  });
}
