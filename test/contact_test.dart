import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/contact.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('message envoyé, gardé sans réseau puis renvoyé', () async {
    SharedPreferences.setMockInitialValues({});
    final recus = <Map<String, dynamic>>[];
    var reseau = false;
    final client = MockClient((r) async {
      if (!reseau) throw const SocketException('hors ligne');
      expect(r.url.queryParameters['r'], 'contact');
      recus.add(jsonDecode(r.body) as Map<String, dynamic>);
      return http.Response('{"ok":true}', 200);
    });

    expect(
      await sendContact('  Bonjour  ', '', client: client),
      ContactResult.queued,
    );
    expect(recus, isEmpty);

    reseau = true;
    await flushPendingContacts(client: client);
    expect(recus.single['texte'], 'Bonjour');
    expect(recus.single.containsKey('contact'), isFalse);

    // Plus rien en attente.
    await flushPendingContacts(client: client);
    expect(recus, hasLength(1));

    expect(
      await sendContact('Merci', 'moi@exemple.fr', client: client),
      ContactResult.sent,
    );
    expect(recus.last['contact'], 'moi@exemple.fr');
  });

  test('trop de messages : refusé, pas gardé', () async {
    SharedPreferences.setMockInitialValues({});
    var appels = 0;
    final client = MockClient((_) async {
      appels++;
      return http.Response('', 429);
    });
    expect(await sendContact('x x x', '', client: client), ContactResult.tooMany);
    await flushPendingContacts(client: client);
    expect(appels, 1);
  });
}
