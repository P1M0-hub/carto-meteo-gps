import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/outings.dart';
import 'package:carto_meteo_gps/src/skitour.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

Map _fixture() =>
    jsonDecode(File('test/fixtures/skitour_sortie.json').readAsStringSync())
        as Map;

/// Une sortie au format du flux /api/sorties?c=1 (listes en tableau).
Map _feedItem({String id = '189652', String? encoded}) => {
  'id': id,
  'titre': 'La Maurienne ça vous gagne&nbsp;',
  'orientation': 'SW',
  'denivele': '1584',
  'dif_ski': '3.1',
  'cond': 'RAS',
  'skiabilite': '4',
  'date': '1797289200', // 15/12/2026, minuit à Paris
  'auteur': {'id': '1', 'pseudo': 'Grelou68'},
  'massif': {'id': '14', 'nom': 'Cerces - Thabor - Mont Cenis'},
  'gpx': '/sorties/gpx/$id.gpx',
  'encoded': ?encoded,
  'sommets': [
    {
      'id': '1499',
      'sommet': 'Le Montfroid',
      'altitude': '2822',
      'lat': '45.2372',
      'lng': '6.8429',
    },
  ],
  'depart': {
    'id': '3366',
    'depart': 'Bramans',
    'altitude_dep': '1580',
    'lat': '45.22',
    'lng': '6.80637',
  },
};

void main() {
  test('polyligne encodée (exemple Google)', () {
    final p = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(p.length, 3);
    expect(p[0].latitude, closeTo(38.5, 1e-6));
    expect(p[0].longitude, closeTo(-120.2, 1e-6));
    expect(p[2].latitude, closeTo(43.252, 1e-6));
    expect(p[2].longitude, closeTo(-126.453, 1e-6));
  });

  test('HTML des récits → texte', () {
    expect(
      htmlToText('Météo&nbsp;: beau<br>Neige<div>poudre &amp; croûte</div>'),
      'Météo : beau\nNeige\npoudre & croûte',
    );
    expect(htmlToText('l&#39;aube &rsquo;'), 'l\'aube ’');
  });

  test('sortie /api/sortie/{id} (format réel)', () {
    final o = parseSkitourOuting(_fixture())!;
    expect(o.id, '189652');
    expect(o.date, DateTime(2026, 12, 15));
    expect(o.author, 'Grelou68');
    expect(o.massif, 'Cerces - Thabor - Mont Cenis');
    expect(o.depart!.name, 'Bramans (Le Cernay)');
    expect(o.depart!.altitude, 1580);
    expect(o.depart!.position!.latitude, closeTo(45.22, 1e-6));
    expect(o.sommets.single.toString(), 'Le Montfroid (2822 m)');
    expect(o.topos.single, 'Le Montfroid, par la combe des Archettes');
    expect(o.skiability, 4);
    expect(o.heightDiffUp, 1584);
    expect(o.conditions, 'Météo : beau\nNeige : moquette');
    expect(o.story, 'Belle sortie !\nLigne 2');
    expect(o.photoCount, 2);
    expect(o.hasTrack, isTrue);
    expect(o.track.first.latitude, closeTo(45.22013, 1e-6));
    expect(o.track.first.longitude, closeTo(6.80646, 1e-6));
    expect(o.gpxUrl, 'https://skitour.fr/sorties/gpx/189652.gpx');
    expect(o.url, 'https://skitour.fr/sorties/189652');
    expect(o.position!.latitude, closeTo(45.2372, 1e-6));
  });

  test('flux : une requête signée, puis cache', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      expect(req.headers['cle'], 'k');
      expect(req.url.path, '/api/sorties');
      expect(req.url.queryParameters['c'], '1');
      return http.Response.bytes(
        utf8.encode(jsonEncode([_feedItem(encoded: '_p~iF~ps|U_ulLnnqC')])),
        200,
      );
    });
    final api = SkitourApi('k', client: client);
    final a = await api.recent();
    final b = await api.recent();
    expect(calls, 1);
    expect(identical(a, b), isTrue);
    expect(a.single.hasTrack, isTrue);
    // Le détail est déjà connu : pas de nouvel appel.
    expect((await api.outing('189652'))!.title, 'La Maurienne ça vous gagne');
    expect(calls, 1);
  });

  test('serveur de Spot d\'abord, Skitour en secours', () async {
    final relay = Uri.parse('https://spot.test/api/index.php');
    var relayUp = true;
    final hosts = <String>[];
    final client = MockClient((req) async {
      hosts.add(req.url.host);
      if (req.url.host == 'spot.test') {
        expect(req.url.queryParameters, {
          'r': 'skitour',
          'path': '/sorties',
          'j': '7',
          'c': '1',
          'l': '1000',
        });
        // La clé ne part jamais vers notre serveur.
        expect(req.headers.containsKey('cle'), isFalse);
        if (!relayUp) return http.Response('{"ERROR":"panne"}', 503);
      } else {
        expect(req.headers['cle'], 'k');
      }
      return http.Response.bytes(utf8.encode(jsonEncode([_feedItem()])), 200);
    });
    final a = SkitourApi('k', relay: relay, client: client);
    expect(await a.recent(), hasLength(1));
    expect(hosts, ['spot.test']);

    hosts.clear();
    relayUp = false;
    final b = SkitourApi('k', relay: relay, client: client);
    expect(await b.recent(), hasLength(1));
    expect(hosts, ['spot.test', 'skitour.fr']);
  });

  test('flux vide et erreur de clé', () async {
    final empty = SkitourApi(
      'k',
      client: MockClient((_) async => http.Response('', 200)),
    );
    expect(await empty.recent(), isEmpty);
    final bad = SkitourApi(
      'k',
      client: MockClient((_) async => http.Response('{"ERROR":"cle"}', 200)),
    );
    expect(bad.recent(), throwsException);
    expect(SkitourApi('').enabled, isFalse);
  });

  test('fusion : trace ajoutée à la sortie relayée, ajout des manquantes', () {
    final relayed = Outing(
      id: 'skitour:189652',
      source: 'skitour',
      site: 'skitour.fr',
      title: 'La Maurienne',
      url: 'https://skitour.fr/sorties/189652',
      date: DateTime(2026, 12, 15),
      position: const LatLng(45.2372, 6.8429),
    );
    final c2c = Outing(
      id: 'c2c:1',
      source: 'c2c',
      site: 'camptocamp.org',
      title: 'Grand Som',
      url: 'https://www.camptocamp.org/outings/1',
      date: DateTime(2026, 12, 14),
      position: const LatLng(45.4, 5.8),
    );
    final feed = [
      parseSkitourOuting(_feedItem(encoded: '_p~iF~ps|U_ulLnnqC'))!,
      parseSkitourOuting(_feedItem(id: '200'))!,
      // Hors zone.
      parseSkitourOuting({
        ..._feedItem(id: '300'),
        'sommets': [
          {'sommet': 'Loin', 'lat': '47.0', 'lng': '10.0'},
        ],
        'depart': null,
      })!,
    ];
    final out = mergeSkitour(
      [relayed, c2c],
      feed,
      southWest: const LatLng(45, 5.5),
      northEast: const LatLng(46, 7),
    );
    expect(out.map((o) => o.id), ['skitour:189652', 'skitour:200', 'c2c:1']);
    expect(out.first.skitour!.hasTrack, isTrue);
    expect(out.first.heightDiffUp, 1584);
    expect(out[1].site, 'skitour.fr');
    expect(out[1].skitourId, '200');
    expect(c2c.skitourId, isNull);
  });

  test('fetchOutings : Skitour en panne, Camptocamp reste affiché', () async {
    final client = MockClient((req) async {
      if (req.url.host == 'skitour.fr') return http.Response('', 500);
      return http.Response(jsonEncode({'total': 0, 'items': []}), 200);
    });
    final r = await fetchOutings(
      southWest: const LatLng(45, 5),
      northEast: const LatLng(46, 6),
      client: client,
      today: DateTime(2026, 12, 16),
      skitour: SkitourApi('k', client: client),
    );
    expect(r.outings, isEmpty);
    expect(r.skitourError, isNotNull);
  });
}
