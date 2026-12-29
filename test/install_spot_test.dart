import 'dart:convert';

import 'package:carto_meteo_gps/src/home_animations.dart';
import 'package:carto_meteo_gps/src/home_screen.dart';
import 'package:carto_meteo_gps/src/install_spot.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/modes_intro.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('appareil reconnu, iPad compris', () {
    const mac = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Safari/605';
    expect(
      installTargetFor('Mozilla/5.0 (iPhone; CPU iPhone OS 18_7)', 5),
      InstallTarget.ios,
    );
    expect(installTargetFor(mac, 5), InstallTarget.ios);
    expect(installTargetFor(mac, 0), InstallTarget.computer);
    expect(
      installTargetFor('Mozilla/5.0 (Linux; Android 16; K)', 5),
      InstallTarget.android,
    );
  });

  test('rien à proposer dans l\'appli', () => expect(installOffer, isNull));

  test('site : vidéos dans l\'ordre, sans celles de l\'appli', () async {
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'animations': [
            for (final f in ['a-2.mp4', 'suivi-4.mp4', 'b-1.mp4'])
              {'fichier': f, 'octets': 3},
          ],
          'ouverture': ['b-1.mp4', 'suivi-4.mp4', 'a-1.mp4'],
        }),
        200,
      ),
    );
    final seen = [
      for (var i = 0; i < 3; i++)
        (await pickWebAnimation(client: client))!.pathSegments.last,
    ];
    expect(seen, ['b-1.mp4', 'a-2.mp4', 'b-1.mp4']);
    final down = MockClient((_) async => http.Response('', 503));
    expect(await pickWebAnimation(client: down), isNull);
  });

  testWidgets('première visite : la page attend, puis le tuto démarre', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    installOffer = (target: InstallTarget.ios, installed: false);
    openingSkipButton = true;
    addTearDown(() {
      installOffer = null;
      openingSkipButton = false;
    });
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    // Le soleil écrit les lignes, puis se pose au bout de « Spot ».
    expect(find.byType(InstallInvite), findsOneWidget);
    expect(find.byType(SpotDot), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.byType(SpotDot), findsOneWidget);

    await tester.tap(find.text('Installer Spot'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Sur l\'écran d\'accueil'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.text('Continuer sur le site'));
    await tester.pump();
    expect(find.byType(InstallInvite), findsNothing);
    expect(await installInviteDue(), isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OpeningBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(ModesIntro), findsOneWidget);
    // « Passer » ouvre la carte.
    await tester.tap(find.text('Passer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MapScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
