import 'dart:convert';

import 'package:carto_meteo_gps/src/gpx.dart';
import 'package:carto_meteo_gps/src/live_share.dart';
import 'package:carto_meteo_gps/src/spot_cloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serveur de Spot en réduction : un partage par lien, points ajoutés.
class _Server {
  final shares = <String, List<List<dynamic>>>{};
  final ended = <String>{};
  bool down = false;

  /// Le serveur reçoit, mais sa réponse se perd (réseau de montagne).
  bool lostReply = false;

  Future<http.Response> call(http.Request r) async {
    if (down) throw http.ClientException('hors réseau');
    final route = r.url.queryParameters['r'];
    http.Response ok(Object j) => http.Response(jsonEncode(j), 200);
    if (route == 'suivi') {
      final p = shares[r.url.queryParameters['id']];
      return p == null
          ? http.Response('{"ERROR":"effacé"}', 404)
          : ok({'points': p});
    }
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    if (route == 'suivi_creer') {
      final id = '${shares.length}'.padLeft(16, '0');
      shares[id] = [];
      return ok({'id': id, 'jeton': 'j$id'});
    }
    final id = body['id'] as String;
    if (!shares.containsKey(id)) {
      return http.Response('{"ERROR":"Partage inconnu"}', 400);
    }
    shares[id]!.addAll((body['points'] as List).cast<List<dynamic>>());
    if (body['fin'] == true) ended.add(id);
    if (lostReply) throw http.ClientException('réponse perdue');
    return ok({'ok': true});
  }

  List<int> seconds(LiveShare s) => [
    for (final p in shares[s.id]!) (p[3] as num).toInt(),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final start = DateTime.now().subtract(const Duration(hours: 2));
  final t0 = start.millisecondsSinceEpoch ~/ 1000;
  TrackPoint at(int s) => TrackPoint(
    LatLng(45 + s / 1e5, 6),
    DateTime.fromMillisecondsSinceEpoch((t0 + s) * 1000),
  );
  List<TrackPoint> track(int n) => [for (var i = 0; i < n; i++) at(i)];
  List<int> upTo(int n) => [for (var i = 0; i < n; i++) t0 + i];

  late _Server server;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    cloudClient = MockClient(server.call);
  });

  test('Spot fermé puis relancé : même lien, seulement la suite', () async {
    final a = await LiveShare.create('t.gpx');
    await a.push(track(10), force: true);
    a.dispose();

    final b = (await LiveShare.restore('t.gpx'))!;
    expect(b.link, a.link);
    await b.push(track(25), force: true);
    expect(server.seconds(b), upTo(25));
    expect(server.shares, hasLength(1));
    // Le partage d'une autre sortie n'est pas repris.
    expect(await LiveShare.restore('autre.gpx'), isNull);
  });

  test('coupure : rien de perdu ni envoyé deux fois', () async {
    final s = await LiveShare.create('t.gpx');
    await s.push(track(5), force: true);
    server.down = true;
    await s.push(track(10), force: true);
    server.down = false;
    server.lostReply = true;
    await s.push(track(15), force: true);
    server.lostReply = false;
    await s.push(track(20), force: true);
    expect(server.seconds(s), upTo(20));
    s.dispose();
  });

  test('points arrivés pendant un envoi : envoyés ensuite', () async {
    final s = await LiveShare.create('t.gpx');
    final pts = track(5);
    final sending = s.push(pts, force: true);
    pts.add(at(5));
    await sending;
    await s.push(pts, force: true);
    expect(server.seconds(s), upTo(6));
    s.dispose();
  });

  test('longue coupure : plusieurs envois, tout arrive', () async {
    final s = await LiveShare.create('t.gpx');
    await s.push(track(5001), force: true);
    expect(server.seconds(s), upTo(5001));
    s.dispose();
  });

  test(
    'partage arrêté puis repris : même lien, sans le trajet caché',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      SharedPreferences.setMockInitialValues({
        'partageEnCours': jsonEncode({
          'id': '0'.padLeft(16, '0'),
          'jeton': 'j',
          'fichier': 't.gpx',
          'caches': [
            [t0 + 10, null],
          ],
        }),
      });
      server.shares['0'.padLeft(16, '0')] = [];
      final s = (await LiveShare.restore('t.gpx'))!;
      expect(s.active, isFalse);
      await s.push(track(15)); // arrêté : rien ne part
      expect(server.seconds(s), isEmpty);
      final after = at(now - t0 + 60);
      await s.resume([...track(15), after]);
      expect(s.active, isTrue);
      expect(server.seconds(s), [...upTo(10), now + 60]);
      await s.pause([]);
      expect(s.active, isFalse);
      expect(server.ended, isEmpty);
      // Terminer pendant l'arrêt : la fin part, pas le trajet caché.
      await s.finish([...track(15), after]);
      expect(server.ended, {s.id});
      expect(server.seconds(s), [...upTo(10), now + 60]);
      expect(await LiveShare.restore('t.gpx'), isNull);
    },
  );

  test('terminé sans réseau : la fin part au prochain lancement', () async {
    final s = await LiveShare.create('absent.gpx');
    server.down = true;
    await s.finish(track(3));
    expect(server.ended, isEmpty);
    server.down = false;
    await LiveShare.finishPending();
    expect(server.ended, {s.id});
    await LiveShare.finishPending();
    final p = await SharedPreferences.getInstance();
    expect(p.getString('partageAFinir'), isNull);
  });

  test('lien effacé du serveur : signalé, plus d\'envoi', () async {
    final s = await LiveShare.create('t.gpx');
    server.shares.clear();
    await s.push(track(3), force: true);
    expect(s.expired, isTrue);
  });
}
