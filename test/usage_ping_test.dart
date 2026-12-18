import 'package:carto_meteo_gps/src/usage_ping.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<Uri> sent;
  late MockClient client;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sent = [];
    client = MockClient((req) async {
      sent.add(req.url);
      return http.Response('{"ok":true}', 200);
    });
  });

  test('numéro anonyme de 32 caractères hexadécimaux', () {
    expect(newUsageId(), matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(newUsageId(), isNot(newUsageId()));
  });

  test('un seul signal par jour, toujours le même numéro', () async {
    final jour1 = DateTime(2026, 12, 18, 9);
    await sendDailyUsagePing(client: client, now: jour1, version: '2.19.0');
    await sendDailyUsagePing(
      client: client,
      now: jour1.add(const Duration(hours: 5)),
      version: '2.19.0',
    );
    expect(sent, hasLength(1));
    final q = sent.first.queryParameters;
    expect(q['r'], 'ping');
    expect(q['v'], '2.19.0');
    expect(q['id'], matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(sent.first.host, 'spot.maxofficine.fr');

    await sendDailyUsagePing(
      client: client,
      now: DateTime(2026, 12, 19, 8),
      version: '2.19.0',
    );
    expect(sent, hasLength(2));
    expect(sent.last.queryParameters['id'], q['id']);
  });

  test('rien n\'est envoyé si le comptage est désactivé', () async {
    await setUsageEnabled(false);
    await sendDailyUsagePing(client: client, version: '2.19.0');
    expect(sent, isEmpty);
    await setUsageEnabled(true);
  });

  test('sans réponse du serveur, on réessaie au lancement suivant', () async {
    final panne = MockClient((req) async {
      sent.add(req.url);
      return http.Response('', 503);
    });
    final jour = DateTime(2026, 12, 18);
    await sendDailyUsagePing(client: panne, now: jour, version: '2.19.0');
    await sendDailyUsagePing(client: client, now: jour, version: '2.19.0');
    expect(sent, hasLength(2));
  });
}
