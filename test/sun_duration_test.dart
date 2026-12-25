import 'package:carto_meteo_gps/src/weather_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('durée de soleil : jamais « 8 h 60 »', () {
    expect(formatSunDuration(539.7), '9 h 00');
    expect(formatSunDuration(599.5), '10 h 00');
    expect(formatSunDuration(59.6), '1 h 00');
    expect(formatSunDuration(0), '0 h 00');
    expect(formatSunDuration(125.2), '2 h 05');
  });
}
