import 'dart:convert';

import 'package:carto_meteo_gps/src/wind_stations.dart';
import 'package:carto_meteo_gps/src/wind_stations_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

final _now = DateTime.utc(2026, 12, 22, 21, 20);
int _unix(int minutesAgo) =>
    _now.subtract(Duration(minutes: minutesAgo)).millisecondsSinceEpoch ~/ 1000;

Map<String, dynamic> _wm(String id, int ago, {String status = 'green'}) => {
  '_id': id,
  'alt': 1086,
  'loc': {
    'type': 'Point',
    'coordinates': [6.19, 46.15],
  },
  'short': 'Salève',
  'pv-name': 'x',
  'status': status,
  'url': {'default': 'https://exemple.org/en', 'fr': 'https://exemple.org/fr'},
  'last': {'_id': _unix(ago), 'w-dir': 124, 'w-avg': 3.0, 'w-max': 7.8},
};

final _pp = {
  'data': [
    {
      'id': 70,
      'meta': {'name': 'Déco Salève'},
      'location': {'latitude': 46.15, 'longitude': 6.21},
      'measurements': {
        'date': '2026-12-22T21:13:09.000Z',
        'wind_heading': 202.5,
        'wind_speed_avg': 31,
        'wind_speed_max': 37,
      },
    },
    {
      'id': 71,
      'meta': {'name': null},
      'location': {'latitude': null, 'longitude': null},
      'measurements': {'date': null, 'wind_speed_avg': null},
    },
  ],
};

final _view = LatLngBounds(const LatLng(46, 6), const LatLng(46.4, 6.6));

http.Response _json(Object o) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('SLF : dernière mesure de vent, m/s convertis en km/h', () {
    final l = parseSlfWind(
      [
        {'code': 'A1', 'label': 'Crête', 'lat': 46.5, 'lon': 7.5},
        {'code': 'B1', 'label': 'Sans vent', 'lat': 46.6, 'lon': 7.6},
      ],
      [
        for (final (h, v) in [('20:30', 5.0), ('21:00', 10.0), ('20:00', 1.0)])
          {
            'station_code': 'A1',
            'measure_date': '2026-12-22T$h:00Z',
            'VW_30MIN_MEAN': v,
            'VW_30MIN_MAX': v * 2,
            'DW_30MIN_MEAN': 270.0,
          },
        {
          'station_code': 'B1',
          'measure_date': '2026-12-22T21:00:00Z',
          'VW_30MIN_MEAN': null,
        },
      ],
    );
    expect(l.length, 1);
    expect(l.first.average, closeTo(36, 1e-9));
    expect(l.first.gust, closeTo(72, 1e-9));
    expect(l.first.time, DateTime.utc(2026, 12, 22, 21));
  });

  test('winds.mobi : lecture, balises en panne écartées', () {
    final l = parseWindsMobi([
      _wm('ffvl-1', 5),
      _wm('ffvl-2', 5, status: 'red'),
      {'_id': 'ffvl-3', 'status': 'green'},
    ]);
    expect(l.length, 1);
    expect(l.first.network, 'FFVL');
    expect(l.first.position, const LatLng(46.15, 6.19));
    expect(l.first.url, 'https://exemple.org/fr');
    expect(l.first.age(_now), const Duration(minutes: 5));
  });

  test('fusion : mesure la plus récente, altitude gardée', () {
    final l = mergeWindStations([
      parseWindsMobi([_wm('pioupiou-70', 120), _wm('slf-X', 181)]),
      parsePioupiou(_pp),
    ], _now);
    expect(l.length, 1); // slf-X n'émet plus, 71 n'a ni position ni mesure
    expect(l.first.average, 31);
    expect(l.first.elevation, 1086);
  });

  test('chargement : un seul appel par zone, secours SLF', () async {
    final calls = <String>[];
    var down = false;
    final loader = WindStationsLoader(
      now: () => _now,
      client: MockClient((r) async {
        calls.add(r.url.host);
        if (r.url.host == 'winds.mobi') {
          expect(r.headers['User-Agent'], contains('Spot'));
          return down ? http.Response('', 503) : _json([_wm('ffvl-1', 5)]);
        }
        if (r.url.host == 'api.pioupiou.fr') return _json(_pp);
        if (r.url.path.endsWith('/stations')) {
          return _json([
            {'code': 'A1', 'label': 'Crête', 'lat': 46.5, 'lon': 7.5},
          ]);
        }
        return _json([
          {
            'station_code': 'A1',
            'measure_date': '2026-12-22T21:00:00Z',
            'VW_30MIN_MEAN': 2,
          },
        ]);
      }),
    );
    expect((await loader.load(_view)).length, 2);
    await loader.load(_view);
    expect(calls, ['winds.mobi', 'api.pioupiou.fr']);
    down = true;
    final far = LatLngBounds(const LatLng(47, 9), const LatLng(47.4, 9.6));
    final l = await loader.load(far);
    expect(l.map((s) => s.id), containsAll(['slf-A1', 'pioupiou-70']));
  });

  test('chargement : erreur si aucun réseau ne répond', () {
    final loader = WindStationsLoader(
      client: MockClient((_) async => http.Response('', 500)),
    );
    expect(loader.load(_view), throwsException);
  });

  test('carte : la balise la plus ventée passe devant', () {
    WindStation st(String id, double lon, double gust) => WindStation(
      id: id,
      name: id,
      network: 'SLF',
      position: LatLng(46.5, lon),
      time: _now,
      average: 10,
      gust: gust,
    );
    final cam = MapCamera(
      crs: const Epsg3857(),
      center: const LatLng(46.5, 7),
      zoom: 8,
      rotation: 0,
      nonRotatedSize: const Size(400, 800),
    );
    final v = visibleWindStations([
      st('faible', 7, 12),
      st('forte', 7.01, 60),
      st('loin', 7.8, 5),
      st('hors écran', 20, 90),
    ], cam);
    expect(v.map((s) => s.id), ['forte', 'loin']);
  });
}
