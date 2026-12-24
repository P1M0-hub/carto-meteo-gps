import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show ZLibEncoder;
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/meteo3d_bridge.dart';
import 'package:carto_meteo_gps/src/satellite_snow.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Téléphone sans réseau, qui compte les demandes au dépôt des images.
class _Offline extends HttpOverrides implements HttpClient {
  int asked = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) => this;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    // Le reste de la carte (fonds, météo…) attend sans fin.
    if (!url.host.startsWith('sentinel-cogs')) {
      return Completer<HttpClientRequest>().future;
    }
    asked++;
    throw const SocketException('sans réseau');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _n = 256 * 256;

/// Tuile toute en neige, vérifiée il y a [age].
SatelliteTile _tile(Duration? age) {
  final now = DateTime.now();
  final day = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(2015)).inDays;
  return SatelliteTile(
    Uint8List(_n)..fillRange(0, _n, SnowPixel.snow.index),
    Uint16List(_n)..fillRange(0, _n, day),
    {'passage'},
    checked: age == null ? null : now.subtract(age),
  );
}

/// Images successives d'une tuile, jusqu'à la fin du chargement.
Future<List<ui.Image>> _show(int z, int x, int y) async {
  final images = <ui.Image>[];
  final never = Completer<void>();
  SatelliteSnowTileProvider()
      .getImageWithCancelLoadingSupport(
        TileCoordinates(x, y, z),
        TileLayer(),
        never.future,
      )
      .resolve(ImageConfiguration.empty)
      .addListener(ImageStreamListener((i, _) => images.add(i.image)));
  do {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  } while (satelliteStatus.loading);
  await Future<void>.delayed(const Duration(milliseconds: 200));
  return images;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final net = _Offline();
  late Directory dir;

  Future<void> keep(int z, int x, int y, Duration age) =>
      File('${dir.path}/enneigement/${z}_${x}_$y')
          .writeAsBytes(_tile(age).encode());

  setUpAll(() async {
    await initializeDateFormatting('fr_FR');
    // Le dossier est retenu au premier accès : le même pour tous les tests.
    dir = Directory.systemTemp.createTempSync('neige');
    Directory('${dir.path}/enneigement').createSync();
  });
  setUp(() {
    HttpOverrides.global = net;
    net.asked = 0;
    satelliteReset();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('âge des données', () {
    final now = DateTime(2026, 12, 24, 12);
    SnowAge of(Duration d) => SnowAge.of(now.subtract(d), now: now);
    expect(of(const Duration(hours: 23)), SnowAge.fresh);
    expect(of(const Duration(hours: 24)), SnowAge.ask);
    expect(of(const Duration(days: 4)), SnowAge.ask);
    expect(of(const Duration(days: 4, minutes: 1)), SnowAge.old);
    expect(of(const Duration(hours: -2)), SnowAge.old);
    expect(SnowAge.of(null), SnowAge.old);
  });

  test('l\'heure de vérification est gardée', () {
    final t = _tile(const Duration(hours: 30));
    final back = SatelliteTile.decode(t.encode())!;
    expect(
      back.checked!.millisecondsSinceEpoch,
      t.checked!.millisecondsSinceEpoch,
    );
    expect(back.seen, {'passage'});

    // Fichier de la version test précédente, sans l'heure.
    final head = utf8.encode('passage');
    final v1 = BytesBuilder()
      ..addByte(1)
      ..add([head.length, 0, 0, 0])
      ..add(head)
      ..add(t.pixels)
      ..add(t.days.buffer.asUint8List());
    final old = SatelliteTile.decode(
      const ZLibEncoder().encodeBytes(v1.takeBytes()),
    )!;
    expect(old.checked, isNull);
    expect(old.seen, {'passage'});
    expect(old.pixels, t.pixels);
  });

  test('moins de 24 h : affichée sans aucune requête', () async {
    await keep(12, 2126, 1458, const Duration(hours: 23));
    final kept = await _show(12, 2126, 1458);
    expect(net.asked, 0);
    expect(satelliteStatus.failed, isFalse);
    expect(
      (await kept.single.toByteData())!.getUint32(0),
      satelliteSnowColor.toARGB32() << 8 & 0xFFFFFFFF | 0xFF,
    );
  });

  test('de 24 h à 4 jours : affichée, sans requête avant la réponse', () async {
    await keep(12, 2126, 1458, const Duration(hours: 30));
    expect(await _show(12, 2126, 1458), hasLength(1));
    expect(net.asked, 0);
  });

  test('plus de 4 jours : affichée, et mise à jour essayée', () async {
    await keep(12, 2126, 1458, const Duration(days: 5));
    expect(await _show(12, 2126, 1458), hasLength(1));
    expect(net.asked, greaterThan(0));
    // Sans réseau, la carte gardée suffit.
    expect(satelliteStatus.failed, isFalse);
  });

  test('Actualiser force la recherche, même avant 24 h', () async {
    await keep(12, 2126, 1458, const Duration(hours: 1));
    refreshSatelliteSnow([(12, 2126, 1458)]);
    expect(await _show(12, 2126, 1458), hasLength(1));
    expect(net.asked, greaterThan(0));
    expect(satelliteStatus.failed, isTrue);
  });

  test('zone jamais vue sans réseau : rien, et le bandeau le dit', () async {
    final unseen = await _show(12, 2127, 1400);
    expect((await unseen.single.toByteData())!.getUint32(0), 0);
    expect(satelliteStatus.failed, isTrue);
  });

  test('vue 3D : même règle', () async {
    Future<Map> snow(Duration age, {bool update = false}) async {
      await keep(12, 2126, 1458, age);
      return await meteo3dAnswer(
        jsonEncode({
          'id': 1,
          'type': 'snow',
          'z': 12,
          'x': 2126,
          'y': 1458,
          if (update) 'update': true,
        }),
      );
    }

    expect((await snow(const Duration(hours: 2)))['data']['next'], isNull);
    final asked = (await snow(const Duration(hours: 30)))['data'] as Map;
    expect(asked['next'], 'ask');
    expect((await snow(const Duration(days: 5)))['data']['next'], 'update');
    expect(net.asked, 0);
    expect(
      (await snow(const Duration(days: 5), update: true))['err'],
      isNotNull,
    );
    expect(net.asked, greaterThan(0));

    DateTime? shown;
    final yes = await meteo3dAnswer(
      jsonEncode({'id': 2, 'type': 'snowAsk', 'checked': asked['checked']}),
      askSnow: (t) async {
        shown = t;
        return true;
      },
    );
    expect(yes['data'], isTrue);
    expect(shown!.millisecondsSinceEpoch, asked['checked']);
  });

  /// Carte en « Hauteur de neige » Copernicus sur une zone gardée il y a 30 h.
  Future<MapController> openMap(WidgetTester tester) async {
    await tester.runAsync(() async {
      for (var x = 2120; x <= 2134; x++) {
        for (var y = 1450; y <= 1466; y++) {
          await keep(12, x, y, const Duration(hours: 30));
        }
      }
    });
    SharedPreferences.setMockInitialValues({
      'mode': 'neige',
      'field_neige': 'snowDepth',
      'snowSource': 'copernicus',
      'defaultCopernicus': true,
      'defaultOpenTopo': true,
      'slfStations': false,
    });
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MapScreen()));
    await tester.pump(const Duration(milliseconds: 100));
    return tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  final dialog = find.textContaining('Ces données ont été chargées le');

  testWidgets('carte : une seule question, pas répétée en se déplaçant', (
    tester,
  ) async {
    final map = await openMap(tester);
    map.move(const LatLng(45.92, 6.87), 12);
    await settle(tester);
    expect(dialog, findsOneWidget);
    expect(net.asked, 0);

    await tester.tap(find.text('Garder celles-ci'));
    await settle(tester);
    expect(dialog, findsNothing);
    map.move(const LatLng(45.95, 6.95), 12);
    await settle(tester);
    expect(dialog, findsNothing);
    expect(net.asked, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('carte : « Actualiser » lance la recherche', (tester) async {
    final map = await openMap(tester);
    map.move(const LatLng(45.92, 6.87), 12);
    await settle(tester);
    await tester.tap(find.text('Actualiser'));
    await settle(tester);
    expect(net.asked, greaterThan(0));
    expect(dialog, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
