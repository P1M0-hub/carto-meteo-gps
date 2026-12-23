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

  Map<String, dynamic> riDoc(
    int id,
    String nom,
    double lat, {
    int type = 7,
    String etat = 'ouverture',
  }) => {
    'geometry': {
      'coordinates': [6.0329, lat],
    },
    'properties': {
      'id': id,
      'nom': nom,
      'type': {'id': type},
      'coord': {'alt': 2000},
      'etat': {'id': etat, 'valeur': etat == 'detruit' ? 'Détruite' : ''},
      'lien': 'https://www.refuges.info/point/$id/',
    },
  };

  test('refuges.info : types, état', () {
    expect(parseRefugesInfo(riDoc(1, 'cabane X', 45))!.kind, HutKind.free);
    expect(parseRefugesInfo(riDoc(1, 'cabane X', 45))!.name, 'Cabane X');
    expect(
      parseRefugesInfo(riDoc(1, 'X', 45, etat: 'detruit'))!.closed,
      'Détruite',
    );
    // Passage délicat, bâtiment à investiguer.
    expect(parseRefugesInfo(riDoc(1, 'X', 45, type: 3)), isNull);
    expect(parseRefugesInfo(riDoc(1, 'X', 45, type: 28)), isNull);
  });

  test('fiche refuges.info : eau, places, texte', () {
    final d = parseRefugesInfoDetails({
      'properties': {
        'type': {'id': 7},
        'places': {'valeur': 6},
        'info_comp': {
          'eau': {'valeur': 'Oui'},
          'poele': {'valeur': 'Non'},
          'latrines': {'valeur': null},
          'manque_un_mur': {'valeur': 'Non'},
        },
        'remarque': {'valeur': '[b]source sèche[/b]\r\nen août'},
      },
    });
    expect(d.capacity, 6);
    expect(d.gear, [('eau', true), ('poêle', false)]);
    expect(d.description, 'source sèche\nen août');
    expect(cleanC2cText(' ? '), isNull);
  });

  test('fusion : même refuge réuni, voisin et point d\'eau gardés', () {
    Hut c2c(int id, String name, double lat) => Hut(
      c2cId: id,
      name: name,
      kind: HutKind.hut,
      position: LatLng(lat, 6.0329),
      region: 'Écrins',
    );
    final m = mergeHuts(
      [
        parseRefugesInfo(riDoc(1, 'refuge du Sélé', 45))!,
        parseRefugesInfo(riDoc(2, 'source', 45.01, type: 23))!,
      ],
      [
        c2c(10, 'Refuge du Sele', 45.002),
        c2c(11, 'Refuge des Bans', 45.003),
        c2c(12, 'Abri', 45.01),
      ],
    );
    expect(m, hasLength(4));
    expect(m.first.riId, 1);
    expect(m.first.c2cId, 10);
    expect(m.first.region, 'Écrins');
  });

  test('une source en panne : l\'autre reste affichée', () async {
    final c = MockClient((q) async {
      if (q.url.host == 'www.refuges.info') return http.Response('', 500);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'total': 1,
            'documents': [_doc(1)],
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
    expect(r.huts, hasLength(1));
    expect(r.missing, 'refuges.info');
    final down = MockClient((_) async => http.Response('', 500));
    await expectLater(
      fetchHuts(
        southWest: const LatLng(45, 6),
        northEast: const LatLng(45.5, 6.5),
        client: down,
      ),
      throwsException,
    );
  });

  test('numéro à composer', () {
    expect(dialable('06 78 16 35 39 ou 06 81 93 39 76'), '0678163539');
    expect(dialable('+33 (0) 9 82 21 60 76'), '+33982216076');
    expect(dialable('voir le site'), isNull);
  });

  test('toutes les pages de la zone', () async {
    final offsets = <String>[];
    final c = MockClient((q) async {
      if (q.url.host == 'www.refuges.info') {
        return http.Response('{"features": []}', 200);
      }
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
    expect(r.complete, isTrue);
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
