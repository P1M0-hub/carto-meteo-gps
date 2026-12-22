import 'dart:convert';

import 'package:carto_meteo_gps/src/hut_sheet.dart';
import 'package:carto_meteo_gps/src/huts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _doc(int id, {String type = 'hut', String? cat}) => {
  'document_id': id,
  'waypoint_type': type,
  'hut_category': cat,
  'elevation': 1944,
  'locales': [
    {'lang': 'it', 'title': 'Rifugio $id'},
    {'lang': 'fr', 'title': 'Refuge $id'},
  ],
  'geometry': {'geom': '{"type":"Point","coordinates":[671590.5,5659652.8]}'},
  'areas': [
    {
      'area_type': 'range',
      'locales': [
        {'lang': 'fr', 'title': 'Écrins'},
      ],
    },
  ],
};

void main() {
  test('refuge de la liste : nom français, massif, gardiennage', () {
    final h = parseHut(_doc(1, cat: 'wardened'))!;
    expect(h.name, 'Refuge 1');
    expect(h.region, 'Écrins');
    expect(h.kind, HutKind.warden);
    expect(h.position.latitude, closeTo(45.24, 0.01));
    expect(parseHut(_doc(1, cat: 'no_warden'))!.kind, HutKind.free);
    expect(parseHut(_doc(1))!.kind, HutKind.hut);
    expect(parseHut(_doc(1, type: 'bivouac'))!.kind, HutKind.bivouac);
    expect(parseHut({'document_id': 1}), isNull);
  });

  test('fiche : zéro place = non renseigné, numéro en double, lien', () {
    final d = parseHutDetails({
      'capacity': 0,
      'capacity_staffed': 32,
      'custodianship': 'always_accessible',
      'matress_unstaffed': true,
      'gas_unstaffed': false,
      'phone': '+33 6 29 28 53 44',
      'phone_custodian': '+33629285344',
      'url': 'javascript:alert(1)',
      'locales': [
        {
          'lang': 'fr',
          'description':
              '[img=12 right][/img]\n\nDu [[waypoints/1|Plan du '
              'Lac]], **monter**.\n## Eau\nsource',
        },
      ],
    });
    expect(d.capacity, isNull);
    expect(d.capacityStaffed, 32);
    expect(d.mattress, isTrue);
    expect(d.gas, isFalse);
    expect(d.heating, isNull);
    expect(d.phones, hasLength(1));
    expect(d.website, isNull);
    expect(d.description, 'Du Plan du Lac, monter.\nEau\nsource');
  });

  test('numéro à composer', () {
    expect(dialable('06 78 16 35 39 ou 06 81 93 39 76'), '0678163539');
    expect(dialable('+33 (0) 9 82 21 60 76'), '+33982216076');
    expect(dialable('voir le site'), isNull);
  });

  test('toutes les pages de la zone', () async {
    final offsets = <String>[];
    final c = MockClient((q) async {
      expect(q.url.path, '/waypoints');
      final o = q.url.queryParameters['offset']!;
      offsets.add(o);
      final from = int.parse(o);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'total': 150,
            'documents': [
              for (var i = from; i < from + 100 && i < 150; i++) _doc(i),
            ],
          }),
        ),
        200,
      );
    });
    final r = await fetchHuts(
      southWest: const LatLng(45, 6),
      northEast: const LatLng(45.5, 6.5),
      client: c,
    );
    expect(offsets, ['0', '100']);
    expect(r.huts, hasLength(150));
  });

  testWidgets('fiche affichée, puis erreur et nouvel essai', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HutSheet(
            hut: parseHut(_doc(1, cat: 'wardened'))!,
            onWeather: () {},
            load: (_) async {
              if (calls++ == 0) throw Exception('réseau');
              return const HutDetails(capacity: 6, capacityStaffed: 32);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.text('32 places pendant le gardiennage'), findsOneWidget);
    expect(find.text('6 places hors gardiennage'), findsOneWidget);
  });
}
