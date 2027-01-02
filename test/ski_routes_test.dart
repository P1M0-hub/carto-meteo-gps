import 'dart:convert';

import 'package:carto_meteo_gps/src/ski_routes.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

Map<String, Object?> _piece(
  List<List<double>> line,
  String name, {
  bool hard = false,
}) => {
  'type': 'Feature',
  'geometry': {'type': 'LineString', 'coordinates': line},
  'properties': {'nom_de_la_trace': name, 'passage_delicat': hard},
};

void main() {
  const shared = [
    [6.3, 45.0],
    [6.3, 45.1],
  ];
  final body = jsonEncode({
    'features': [
      _piece(shared, 'Le Râteau depuis La Grave'),
      _piece(shared, 'La Meije depuis La Grave'),
      _piece(
        const [
          [6.3, 45.1],
          [6.4, 45.1],
        ],
        'La Meije depuis La Grave',
        hard: true,
      ),
      {'type': 'Feature', 'geometry': null, 'properties': null},
    ],
  });

  test('un tronçon commun n\'est gardé qu\'une fois, avec tous ses noms', () {
    final routes = parseSkiRoutes(body);
    expect(routes, hasLength(2));
    expect(routes.first.names, hasLength(2));
    expect((routes.first.hard, routes.last.hard), (false, true));
    expect(routes.first.points.first, const LatLng(45, 6.3));
  });

  test('trace sous le doigt', () {
    final routes = parseSkiRoutes(body);
    // À 79 m environ du tronçon commun (0,001° de longitude).
    const p = LatLng(45.05, 6.301);
    expect(skiRoutesNear(routes, p, 70), isEmpty);
    expect(skiRoutesNear(routes, p, 90).single.names, hasLength(2));
    // Près du croisement : le plus proche d'abord.
    final near = skiRoutesNear(routes, const LatLng(45.0995, 6.302), 500);
    expect(near, hasLength(2));
    expect(near.first.hard, isTrue);
  });

  test('zone demandée à l\'IGN', () async {
    late Uri asked;
    final routes = await http.runWithClient(
      () => fetchSkiRoutes(
        LatLngBounds(const LatLng(45, 6.2), const LatLng(45.2, 6.5)),
      ),
      () => MockClient((r) async {
        asked = r.url;
        return http.Response.bytes(utf8.encode(body), 200);
      }),
    );
    expect(routes.first.names.first, 'Le Râteau depuis La Grave');
    expect(
      asked.queryParameters['BBOX'],
      '45.00000,6.20000,45.20000,6.50000,urn:ogc:def:crs:EPSG::4326',
    );
  });
}
