import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/avalanche_bulletin.dart';
import 'package:carto_meteo_gps/src/avalanche_sheet.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

String _file(String name) => File('test/fixtures/$name').readAsStringSync();

http.Response _json(String body) => http.Response.bytes(
  utf8.encode(body),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  final wed = DateTime(2026, 12, 23), tue = DateTime(2026, 12, 22);

  test('BRA complet : niveaux, textes, météo, neige', () {
    final b = parseAvalancheBulletin(
      jsonDecode(_file('bra_camptocamp_fr03.json')),
      'FR-03',
      wed,
    )!;
    expect(b.dangers.map((d) => (d.level, d.where)), [
      (2, 'au-dessous de 2200 m'),
      (3, 'au-dessus de 2200 m'),
    ]);
    expect(b.problems.map((p) => p.name), [
      'Neige ventée',
      'Avalanches de glissement',
    ]);
    expect(b.triggered, 'plaques à vent dans la neige récente');
    expect(b.stability, contains('• plaques friables'));
    expect(b.snowpack, contains('Enneigement'));
    expect(b.weather.first.freezingLevel, 1400);
    expect(b.weather.first.wind, ['5', 'NO 30']);
    expect(b.windElevations, [2000, 4000]);
    expect(b.freshSnow[1].max, 30);
    expect(b.snowDepths.last.north, 210);
    expect(b.tendency, contains('Jeudi : temps sec'));
  });

  test('un bulletin d\'un autre jour ou massif n\'est jamais affiché', () {
    final j = jsonDecode(_file('bra_camptocamp_fr03.json'));
    expect(parseAvalancheBulletin(j, 'FR-03', tue), isNull);
    expect(parseAvalancheBulletin(j, 'FR-01', wed), isNull);
    expect(parseAvalancheBulletin('erreur', 'FR-03', wed), isNull);
  });

  test('bulletin suisse : HTML retiré, problème détaillé', () {
    final b = parseAvalancheBulletin(
      jsonDecode(_file('bulletin_slf_ch4211.json')),
      'CH-4211',
      wed,
    )!;
    expect(b.problems.single.where, 'au-dessus de 2000 m');
    expect(b.stability, contains('Les accumulations de neige soufflée'));
    expect(b.weatherText, isNot(contains('<')));
    expect(b.weatherText, contains('• Vitesse du vent: 43 km/h'));
  });

  test('texte : balises, entités et comparaisons', () {
    expect(
      bulletinText('<h2>A</h2><ul><li>x &lt; 5&nbsp;m</li></ul>'),
      'A\n\n• x < 5 m',
    );
    expect(bulletinText('pente < 30° et > 10°'), 'pente < 30° et > 10°');
    expect(bulletinText(null), '');
  });

  test('Camptocamp sans le bon jour ou en panne : secours EAWS', () async {
    final hosts = <String>[];
    final client = MockClient((r) async {
      hosts.add(r.url.host);
      return r.url.host == 'api.camptocamp.org'
          ? http.Response('panne', 503)
          : _json(_file('bra_eaws_fr03.json'));
    });
    final b = await fetchAvalancheBulletin('FR-03', tue, client: client);
    expect(hosts, ['api.camptocamp.org', 'static.avalanche.report']);
    expect(b!.stability, contains('Déclenchements provoqués'));
    expect(b.published, isNotNull);
  });

  test('aucun service joignable : erreur, pas « absent »', () {
    final client = MockClient((_) async => http.Response('', 500));
    expect(
      fetchAvalancheBulletin('FR-08', wed, client: client),
      throwsException,
    );
  });

  test('liens directs par massif', () {
    expect(
      avalanchePdfUrl('FR-03'),
      'https://api.camptocamp.org/avalanche-bulletins/regions/FR-03/latest/pdf',
    );
    expect(avalanchePdfUrl('CH-4211'), isNull);
    expect(avalancheBulletinUrl('CH-4211'), endsWith('?regionId=CH-4211'));
    expect(avalancheBulletinUrl('AT-07-01'), endsWith('?region=AT-07-01'));
    expect(
      avalancheBulletinSources('IT-23-AO-01', wed).single.path,
      '/eaws_bulletins/2026-12-23/2026-12-23-IT-23.json',
    );
  });

  testWidgets('la fiche affiche le bulletin et suit le jour choisi', (
    tester,
  ) async {
    await initializeDateFormatting('fr_FR');
    final asked = <DateTime>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AvalancheSheet(
            data: AvalancheData(
              const [],
              const {'FR-03': 'Mont-Blanc'},
              [
                AvalancheDay(tue, const {'FR-03': 2}),
                AvalancheDay(wed, const {'FR-03': 3}),
              ],
            ),
            region: AvalancheRegion('FR-03', const []),
            load: (id, day) async {
              asked.add(day);
              return parseAvalancheBulletin(
                jsonDecode(_file('bra_camptocamp_fr03.json')),
                id,
                day,
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('n\'est pas disponible'), findsOneWidget);
    await tester.tap(find.byType(ChoiceChip).last);
    await tester.pumpAndSettle();
    expect(asked, [tue, wed]);
    expect(find.textContaining('Risque marqué'), findsOneWidget);
    expect(find.text('Situation avalancheuse'), findsOneWidget);
    expect(find.text('Dernier BRA (PDF)'), findsOneWidget);
  });
}
