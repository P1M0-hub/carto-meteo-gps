import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/huts.dart';
import 'package:carto_meteo_gps/src/kept_files.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/offline.dart';
import 'package:carto_meteo_gps/src/om_cache.dart';
import 'package:carto_meteo_gps/src/trip/trip_button.dart';
import 'package:carto_meteo_gps/src/trip/trip_frame.dart';
import 'package:carto_meteo_gps/src/trip/trip_prep.dart';
import 'package:carto_meteo_gps/src/trip/trip_sheets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Téléchargement d'images sans réseau.
class _Tiles extends TileDownloader {
  int runs = 0;
  @override
  Future<void> run(
    OfflineZone zone,
    List<OfflineSource> sources, {
    bool save = true,
  }) async {
    runs++;
    expect(save, isFalse);
    done = total = tripCount(zone.bounds, zone.maxZoom, sources);
  }
}

final _bounds = LatLngBounds(
  const LatLng(45.01, 6.25),
  const LatLng(45.08, 6.35),
);
const _grave = LatLng(45.0462, 6.3068);

OfflineZone _zone({
  List<String> sources = const ['ign_plan'],
  List<TripPart> parts = TripPart.values,
  DateTime? date,
  LatLngBounds? bounds,
}) => OfflineZone(
  name: 'La Grave',
  bounds: bounds ?? _bounds,
  minZoom: tripMinZoom,
  maxZoom: 14,
  sources: sources,
  date: date ?? DateTime(2027, 1, 2, 8),
  point: _grave,
  content: [for (final p in parts) p.name],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    await initializeDateFormatting('fr_FR');
    dir = Directory.systemTemp.createTempSync('sortie');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    SharedPreferences.setMockInitialValues({'mode': 'neige'});
    omCacheReset();
    await initOffline();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('le cadre reste à l\'écran et garde une taille utile', () {
    const area = Rect.fromLTWH(20, 20, 320, 500);
    const r = Rect.fromLTWH(40, 200, 280, 290);
    expect(
      moveFrame(r, const Offset(-900, 900), area).bottomLeft,
      area.bottomLeft,
    );
    expect(moveFrame(r, const Offset(-900, 900), area).size, r.size);
    final small = moveFrame(r, const Offset(900, 900), area, corner: 0);
    expect((small.width, small.height), (72, 72));
    expect(small.bottomRight, r.bottomRight);
    expect(
      moveFrame(r, const Offset(900, -900), area, corner: 1),
      Rect.fromLTRB(40, 20, 340, r.bottom),
    );
  });

  test('pentes selon le pays, taille et zone trop grande', () {
    List<String> ids(LatLngBounds b) => [for (final s in tripSlopes(b)) s.id];
    expect(ids(_bounds), ['slopes_ign']);
    expect(
      ids(LatLngBounds(const LatLng(46.6, 9.7), const LatLng(46.7, 9.8))),
      ['slopes_ch'],
    );
    expect(tripSize(_bounds), '7,9 × 7,8 km');
    expect(tripTooBig(_bounds), isFalse);
    expect(
      tripTooBig(LatLngBounds(const LatLng(43, 3), const LatLng(47, 9))),
      isTrue,
    );
  });

  test(
    'prépare, garde la zone, signale ce qui manque, puis actualise',
    () async {
      final tiles = _Tiles();
      final at = DateTime(2027, 1, 2, 7, 30);
      var fail = true;
      final seen = <int>[];
      late final TripPrep prep;
      prep = TripPrep(
        weather: (_) async {
          // Déjà dans la liste, incomplète, si Spot est fermé maintenant.
          final z = (await loadZones()).single;
          expect((z.complete, z.isTrip), (false, true));
          return at;
        },
        avalanche: (_, _) async => fail ? throw Exception() : null,
        huts: (_, _) async {},
        tiles: tiles,
      )..addListener(() => seen.add(prep.percent));
      await prep.run(_zone());
      expect(seen, [...seen]..sort());
      final z = (await loadZones()).single;
      expect((z.complete, z.updated, z.point), (true, at, _grave));
      expect(z.missing, ['avalanche']);
      expect(tripLines(z), [
        startsWith('7,9 × 7,8 km'),
        'Météo du sam. 2 janv. à 07:30',
        'À recharger : bulletin avalanche',
      ]);
      fail = false;
      await prep.run(prep.zones.single);
      expect(prep.zones.single.missing, isEmpty);
      expect(
        tripLines(prep.zones.single).last,
        startsWith('Météo et bulletin'),
      );
      expect((await loadZones()).length, 1);
      expect(tiles.runs, 2);
    },
  );

  test('arrêtée en route, la zone reste à reprendre', () async {
    late final TripPrep prep;
    prep = TripPrep(
      weather: (_) async {
        prep.cancel();
        return null;
      },
      avalanche: (_, _) async => fail('arrêté'),
      huts: (_, _) async => fail('arrêté'),
      tiles: _Tiles(),
    );
    await prep.run(_zone());
    expect(prep.running, isFalse);
    expect(prep.zones.single.complete, isFalse);
    expect(tripLines(prep.zones.single), contains('Téléchargement incomplet'));
  });

  test('supprimer une zone garde les images d\'une zone voisine', () async {
    final a = _zone(),
        b = _zone(
          date: DateTime(2027, 1, 3),
          bounds: LatLngBounds(
            const LatLng(45.05, 6.3),
            const LatLng(45.1, 6.4),
          ),
        );
    await saveZones([a, b]);
    final files = {
      for (final z in [a, b])
        for (final (q, x, y) in tilesFor(z.bounds, 11, 14))
          File('${dir.path}/tiles/ign_plan/$q/$x/$y'),
    };
    for (final f in files) {
      f.createSync(recursive: true);
    }
    await deleteZone(a);
    expect((await loadZones()).single.date, b.date);
    final left = Directory('${dir.path}/tiles')
        .listSync(recursive: true)
        .whereType<File>();
    expect(left.length, countTiles(b.bounds, 11, 14));
    await deleteZone(b);
    expect(
      Directory('${dir.path}/tiles')
          .listSync(recursive: true)
          .whereType<File>(),
      isEmpty,
    );
  });

  test('réponses gardées : relues sans réseau ou serveur en panne', () async {
    final uri = Uri.https('exemple.fr', '/fiche');
    Future<http.Response> get(Future<http.Response> Function() f) =>
        keptGet(Kept.huts, uri, f);
    await expectLater(
      get(() async => throw const SocketException('x')),
      throwsA(isA<SocketException>()),
    );
    await get(
      () async => http.Response(
        'été',
        200,
        headers: {'content-type': 'text/plain; charset=utf-8'},
      ),
    );
    final before = keptReads;
    final r = await get(() async => throw const SocketException('x'));
    expect(utf8.decode(r.bodyBytes), 'été');
    expect((await get(() async => http.Response('', 503))).statusCode, 200);
    // « Introuvable » est une vraie réponse, pas une panne.
    expect((await get(() async => http.Response('', 404))).statusCode, 404);
    expect(keptReads - before, 2);
  });

  test('refuges de la zone, sans réseau', () async {
    const h = Hut(
      riId: 7,
      name: 'Refuge Évariste Chancel',
      kind: HutKind.warden,
      position: LatLng(45.02, 6.28),
      elevation: 2506,
    );
    final z = _zone();
    await saveZones([z]);
    await writeKept(
      Kept.huts,
      hutsKeyOf(z),
      utf8.encode(jsonEncode([h.toJson()])),
    );
    final got = (await keptHuts(_bounds)).single;
    expect(
      (got.riId, got.name, got.kind, got.elevation, got.position),
      (h.riId, h.name, h.kind, h.elevation, h.position),
    );
    expect(
      await keptHuts(
        LatLngBounds(const LatLng(46, 7), const LatLng(46.1, 7.1)),
      ),
      isEmpty,
    );
  });

  test('la météo d\'une sortie préparée se relit deux jours après', () async {
    addTearDown(() => omNow = DateTime.now);
    var online = true;
    final client = MockClient(
      (r) async => online
          ? http.Response('{"ok":1}', 200)
          : throw const SocketException('x'),
    );
    Future<Object?> get(LatLng p) => omFetch(
      points: [p],
      params: const {'hourly': 'temperature_2m'},
      models: const ['inconnu'],
      client: client,
    );
    const other = LatLng(46, 7);
    await get(_grave);
    await get(other);
    await omKeepPoints([_grave]);
    await omSaveNow();
    online = false;
    // Spot relancé deux jours plus tard, sans réseau.
    omNow = () => DateTime.now().add(const Duration(days: 2));
    omForgetForTest();
    expect(await get(_grave), [
      {'ok': 1},
    ]);
    await expectLater(get(other), throwsA(isA<SocketException>()));
  });

  // Aperçus : SORTIE_PNG=dossier MATERIAL_FONTS=dossier flutter test test/preparer_sortie_test.dart
  final png = Platform.environment['SORTIE_PNG'];
  final key = GlobalKey();

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (png == null) return;
    await t.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$png/$name.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  }

  Future<void> font(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
    }
    await l.load();
  }

  Future<void> open(WidgetTester t, Size size) async {
    if (png != null) {
      final m = Platform.environment['MATERIAL_FONTS']!;
      await t.runAsync(() async {
        await font('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']);
        await font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
      });
    }
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: const MaterialApp(home: MapScreen()),
      ),
    );
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 2));
  }

  final button = find.byType(TripButton);

  testWidgets('du sac à dos au contenu, puis retour au cadre', (t) async {
    await open(t, const Size(360, 760));
    // Le sac à dos apparaît avec un lieu choisi.
    expect(button, findsNothing);
    await t.tapAt(const Offset(150, 250));
    await settle(t);
    await shot(t, '1-bouton');
    await t.tap(button);
    await settle(t);
    expect(button, findsNothing);
    expect(find.textContaining('km'), findsOneWidget);
    await shot(t, '2-zone');
    String size() =>
        t.widgetList<TripLabel>(find.byType(TripLabel)).single.text;
    final before = size();
    await t.drag(find.byKey(const ValueKey('coin3')), const Offset(-90, -60));
    await settle(t);
    expect(size(), isNot(before));
    await t.tap(find.text('Choisir cette zone'));
    await settle(t);
    await shot(t, '3-contenu');
    expect(t.takeException(), isNull);
    for (final l in ['Carte', 'Pentes > 30°', 'Refuges', 'Détaillé']) {
      expect(find.text(l), findsOneWidget);
    }
    final go = find.textContaining(RegExp(r'^Télécharger .*Mo'));
    final text = t.widget<Text>(go).data;
    await t.tap(find.text('Pentes > 30°'));
    await settle(t);
    expect(t.widget<Text>(go).data, isNot(text));
    await t.tap(find.text('Changer la zone'));
    await settle(t);
    await t.tap(find.byTooltip('Fermer'));
    await settle(t);
    expect(button, findsOneWidget);
    await close(t);
  });

  testWidgets('le cadre est centré sur le lieu choisi', (t) async {
    await open(t, const Size(412, 892));
    await t.tapAt(const Offset(150, 300));
    await settle(t);
    final marker = t.widget<MarkerLayer>(find.byType(MarkerLayer).last);
    final place = marker.markers.first.point;
    await t.tap(button);
    await settle(t);
    final frame = t.widget<TripFrame>(find.byType(TripFrame));
    expect(frame.start, place);
    final at = frame.map.camera.latLngToScreenOffset(place);
    final box = t.getRect(find.byKey(const ValueKey('cadre')));
    expect((at - box.center).distance, lessThan(2));
    await close(t);
  });

  for (final size in const [Size(320, 568), Size(740, 360), Size(1280, 760)]) {
    testWidgets('${size.width.round()}×${size.height.round()} : tout tient', (
      t,
    ) async {
      await open(t, size);
      await t.tap(button);
      await settle(t);
      await t.tap(find.text('Choisir cette zone'));
      await settle(t);
      expect(find.text('Changer la zone').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    });
  }

  testWidgets('pendant le téléchargement : avancement, puis arrêt', (t) async {
    final wait = Completer<DateTime?>();
    final prep = TripPrep(
      weather: (_) => wait.future,
      avalanche: (_, _) async {},
      huts: (_, _) async {},
      tiles: _Tiles(),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) =>
              TripButton(prep: prep, onTap: () => showTripProgress(c, prep)),
        ),
      ),
    );
    late Future<void> run;
    await t.runAsync(() async {
      run = prep.run(_zone());
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(find.text('0%'), findsOneWidget);
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Téléchargement de La Grave'), findsOneWidget);
    await t.tap(find.text('Arrêter'));
    await t.runAsync(() async {
      wait.complete(null);
      await run;
    });
    await t.pumpAndSettle();
    expect(find.text('Téléchargement de La Grave'), findsNothing);
    expect(find.text('0%'), findsNothing);
    expect(prep.zones.single.complete, isFalse);
  });

  testWidgets('zone prête : coche, liste et suppression', (t) async {
    await saveZones([_zone()]);
    addTearDown(() => tripPrep.zones = []);
    await open(t, const Size(360, 760));
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.check)),
      findsOneWidget,
    );
    await t.tap(button);
    await settle(t);
    expect(find.text('La Grave'), findsOneWidget);
    await shot(t, '5-zones');
    await t.tap(find.text('Voir sur la carte'));
    await settle(t);
    expect(find.textContaining('Plan IGN'), findsWidgets);
    await shot(t, '6-contour');
    await t.pump(const Duration(seconds: 5));
    await settle(t);
    await t.tap(button);
    await settle(t);
    await t.tap(find.text('Supprimer'));
    await settle(t);
    await t.tap(find.text('Supprimer').last);
    await settle(t);
    expect(tripPrep.zones, isEmpty);
    await close(t);
  });
}
