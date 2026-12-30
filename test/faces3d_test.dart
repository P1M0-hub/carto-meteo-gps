import 'package:carto_meteo_gps/src/faces3d.dart';
import 'package:carto_meteo_gps/src/place_actions.dart';
import 'package:carto_meteo_gps/src/updates.dart';
import 'package:carto_meteo_gps/src/usage_ping.dart';
import 'package:carto_meteo_gps/src/v3.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Lancé deux fois : normalement, puis avec --dart-define=SPOT_V3=true.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('page : script embarqué et point de départ', () async {
    final h = await faces3dHtml(
      const LatLng(45.9347, 6.9697),
      'Aiguille </script> Verte',
    );
    expect(h, isNot(contains('<!--FACES_JS-->')));
    expect(h, contains('window.SPOT_START={"lat":45.9347,"lon":6.9697,'));
    expect(h, contains(r'Aiguille \u003c/script> Verte'));
    // Deux scripts, deux fermetures : rien ne coupe la page.
    expect('</script'.allMatches(h).length, 2);
  });

  test('page : fonctionne sans nom de lieu', () async {
    final h = await faces3dHtml(const LatLng(45, 6), null);
    expect(h, contains('window.SPOT_START={"lat":45.0,"lon":6.0};'));
  });

  test('V3 test séparée de Spot', () async {
    // Les tests Flutter se comportent comme sur Android.
    expect(faces3dAvailable, isV3);
    expect(updatesSupported, !isV3);
    expect(backupFolder, isV3 ? 'Spot V3 test' : 'Spot');
    SharedPreferences.setMockInitialValues({});
    var calls = 0;
    await sendDailyUsagePing(
      version: '3.0.1',
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    expect(calls, isV3 ? 0 : 1);
  });

  testWidgets('boutons du lieu : Face en 3D si disponible', (tester) async {
    var taps = 0;
    Future<void> show(VoidCallback? f) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PlaceActions(onGram: () {}, on3d: () {}, onFace: f),
              PlaceButtons(onGram: () {}, on3d: () {}, onFace: f),
            ],
          ),
        ),
      ),
    );
    await show(() => taps++);
    await tester.tap(find.text('Face en 3D'));
    await tester.tap(find.byTooltip('Face en 3D'));
    expect(taps, 2);
    await show(null);
    expect(find.text('Face en 3D'), findsNothing);
    expect(find.byTooltip('Face en 3D'), findsNothing);
  });
}
