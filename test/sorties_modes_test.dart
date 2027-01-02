import 'dart:convert';
import 'dart:io';

import 'package:carto_meteo_gps/src/gpx.dart';
import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/menu/icon_column.dart';
import 'package:carto_meteo_gps/src/modes_logo.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sorties liées à leur mode : passage depuis la 2.25.1, et enregistrement en
/// Spot Neige seulement.
void main() {
  late Directory dir;
  final store = SortieStore.instance;
  // Écrit par le code de la 2.25.1.
  final old = File('test/fixtures/sorties_2_25_1.json').readAsStringSync();
  File saved() => File('${dir.path}/CartoMeteoGPS/sorties/mes_sorties.json');

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('spot_sorties');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    m.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (c) async => switch (c.method) {
        'isLocationServiceEnabled' => true,
        'checkPermission' || 'requestPermission' => 3,
        _ => null,
      },
    );
    m.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator_updates'),
      (_) async => null,
    );
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test(
    'mise à jour depuis la 2.25.1 : aucune sortie ni information perdue',
    () async {
      SharedPreferences.setMockInitialValues({});
      saved().createSync(recursive: true);
      saved().writeAsStringSync(old);
      for (final name in ['20261219_081200.gpx', '20261205_090000.gpx']) {
        File('${dir.path}/CartoMeteoGPS/traces/$name')
          ..createSync(recursive: true)
          ..writeAsStringSync(
            buildGpx('Trace', [
              TrackPoint(const LatLng(45, 6), DateTime(2026, 12, 5)),
            ]),
          );
      }
      await store.load();

      // Chaque valeur de l'ancien fichier se retrouve dans le nouveau, dans la
      // partie commune ou dans la partie neige.
      final before = jsonDecode(old) as List;
      final after = jsonDecode(saved().readAsStringSync()) as List;
      expect(after.length, 3);
      for (final (i, b as Map) in before.indexed) {
        final a = after[i] as Map;
        expect(a['mode'], 'neige');
        final all = {...a, ...a['infos'] as Map}
          ..remove('mode')
          ..remove('infos');
        expect(all, b);
        expect(
          (a['infos'] as Map).keys.toSet().intersection(a.keys.toSet()),
          <Object?>{},
        );
      }
      final s = store.of(Sortie.modeNeige).first;
      expect(s.trackFile, '20261219_081200.gpx');
      expect(s.neige.altitudeSommet, 2062);
      expect(s.neige.neige.first.epaisseur, 25);
      expect(s.toPublicJson()['altitude_sommet'], 2062);
      expect(s.toPublicJson()['avalanches'], 'Plaques en face nord');

      // L'ancien fichier est gardé à côté.
      final copy = saved().parent.listSync().whereType<File>().singleWhere(
        (f) => f.path.contains('avant-modes'),
      );
      expect(copy.readAsStringSync(), old);
    },
  );

  test('restaurer une sauvegarde : ancienne, puis d\'un mode futur', () async {
    await store.restoreFrom(old);
    expect(store.items.length, 3, reason: 'pas de doublon');
    final infos = {
      'bateau': 'Voilier',
      'vent': [12, 18],
    };
    await store.restoreFrom(
      jsonEncode([
        {
          'id': 'dddd000000000004',
          'mode': 'nautique',
          'date': '2027-06-01T10:00:00.000',
          'nom': 'Tour du lac',
          'infos': infos,
        },
      ]),
    );
    expect(store.of(Sortie.modeNeige).length, 3);
    final kept = (jsonDecode(saved().readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((j) => j['mode'] == 'nautique');
    expect(kept['infos'], infos);
    expect(kept['nom'], 'Tour du lac');
  });

  testWidgets('changer de mode pendant une sortie : elle continue et finit '
      'dans la neige', (tester) async {
    await initializeDateFormatting('fr_FR');
    final fonts =
        '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        Future.value(
          ByteData.sublistView(File('$fonts/Roboto-$f.ttf').readAsBytesSync()),
        ),
      );
    }
    await roboto.load();
    PackageInfo.setMockInitialValues(
      appName: 'Spot',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    // Une sortie enregistrée, retrouvée à l'ouverture de Spot.
    final start = DateTime.now().subtract(const Duration(minutes: 10));
    const track = '20261226_100000.gpx';
    File('${dir.path}/CartoMeteoGPS/traces/$track').writeAsStringSync(
      buildGpx('Trace', [
        for (var i = 0; i < 5; i++)
          TrackPoint(
            LatLng(45 + i / 1000, 6),
            start.add(Duration(minutes: i)),
            elevation: 1000 + i * 10,
          ),
      ]),
    );
    SharedPreferences.setMockInitialValues({
      'mode': 'neige',
      'defaultCopernicus': true,
      'defaultOpenTopo': true,
      'slfStations': false,
      'enregistrementEnCours': jsonEncode({
        'file': track,
        'name': 'Trace',
        'started': start.toIso8601String(),
        'pausedMs': 0,
        'sortie': true,
        'meteo': 'Éclaircies',
      }),
    });
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MapScreen()));
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// Attend [f] : lire et écrire la trace prend plus ou moins de temps selon
    /// la machine.
    Future<void> waitFor(Finder f) async {
      for (var i = 0; i < 50 && f.evaluate().isEmpty; i++) {
        await settle();
      }
      expect(f, findsOneWidget);
      await settle();
    }

    await waitFor(find.text('Reprendre'));
    await tester.tap(find.text('Reprendre'));
    await settle();
    // Partage de position : non.
    if (find.text('Non').evaluate().isNotEmpty) {
      await tester.tap(find.text('Non').first);
      await settle();
    }
    final stop = find.byTooltip('Terminer');
    expect(stop, findsOneWidget);

    await tester.tap(find.byType(SpotDot));
    await settle();
    Future<void> goTo(SpotMode mode) async {
      await tester.tap(find.text('Menu'));
      await settle();
      await tester.tap(find.text('Changer'));
      await settle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is ModeLogo && w.slogan && w.mode == mode,
        ),
      );
      await settle();
      final sorties = find.text('MES SORTIES');
      expect(sorties, mode == SpotMode.neige ? findsOneWidget : findsNothing);
      Navigator.of(tester.element(find.text('Changer'))).pop();
      await settle();
    }

    await goTo(SpotMode.vent);
    // La pastille et le bouton restent, même hors de Spot Neige.
    expect(find.text('REC'), findsOneWidget);
    expect(find.widgetWithText(IconColumn, 'Ma sortie'), findsOneWidget);
    await tester.tap(stop);
    await waitFor(find.text('Compléter plus tard'));
    await tester.tap(find.text('Compléter plus tard'));
    await settle();
    final s = store
        .of(Sortie.modeNeige)
        .singleWhere((s) => s.trackFile == track);
    expect(s.meteoPrevue, 'Éclaircies');
    expect(stop, findsNothing);

    // Terminée : plus rien pour enregistrer hors de Spot Neige.
    for (final mode in SpotMode.values.reversed) {
      await goTo(mode);
      expect(find.text('REC'), findsNothing);
      expect(
        find.widgetWithText(IconColumn, 'Ma sortie'),
        mode == SpotMode.neige ? findsOneWidget : findsNothing,
      );
      expect(find.byTooltip('Ma position'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
