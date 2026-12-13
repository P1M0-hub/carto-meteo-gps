import 'package:carto_meteo_gps/src/slf_stations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stations SLF : jointure stations et mesures', () {
    final st = parseSlf(
      [
        {
          'code': 'DAV2',
          'label': 'Bärentälli',
          'lon': 9.82,
          'lat': 46.70,
          'elevation': 2558.0,
          'type': 'SNOW_FLAT',
        },
        {
          'code': 'WFJ1',
          'label': 'Vent',
          'lon': 9.8,
          'lat': 46.8,
          'elevation': 2690.0,
          'type': 'WIND',
        },
      ],
      [
        {
          'station_code': 'DAV2',
          'measure_date': '2026-12-13T00:00:00',
          'HS': 60.0,
          'HN_1D': 2.5,
        },
        {
          'station_code': 'DAV2',
          'measure_date': '2026-12-12T00:00:00',
          'HS': 58.0,
          'HN_1D': null,
        },
        {
          'station_code': 'WFJ1',
          'measure_date': '2026-12-13T00:00:00',
          'HS': 10.0,
          'HN_1D': 0.0,
        },
      ],
    );
    expect(st.length, 1); // la station de vent est ignorée
    expect(st.first.days.length, 2);
    expect(st.first.last!.snowHeight, 60);
    expect(st.first.days.first.newSnow.isNaN, isTrue);
  });
}
