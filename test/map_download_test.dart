import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/layers.dart';
import 'package:carto_meteo_gps/src/map_download.dart';
import 'package:carto_meteo_gps/src/offline.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

BaseLayer _base(String id) => allBaseLayers.firstWhere((l) => l.id == id);

Future<void> _font(String family, String file) async {
  if (!File(file).existsSync()) return;
  final l = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(File(file).readAsBytesSync())));
  await l.load();
}

void main() {
  final area = LatLngBounds(const LatLng(46.0, 7.1), const LatLng(46.15, 7.25));

  test('niveaux de détail selon la vue et le fond', () {
    List<int> z(double zoom, int max) => [
      for (final l in detailLevels(zoom, max)) l.zoom,
    ];
    expect(z(8, 18), [12, 14, 16, 18]);
    expect(z(13.4, 18), [14, 16, 18]);
    expect(z(13, 17), [14, 16]);
    expect(z(18.2, 18), [18]);
    expect(firstZoom(13.4, 18), 11);
    expect(firstZoom(5, 18), 5);
  });

  Future<void> open(
    WidgetTester t,
    String id, {
    double zoom = 13,
    LatLngBounds? bounds,
    String? png,
  }) async {
    t.view.physicalSize = const Size(412 * 2, 892 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Roboto'),
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () => showMapDownload(
                c,
                bounds: bounds ?? area,
                zoom: zoom,
                base: _base(id),
              ),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    final dir = Platform.environment['DL_PNG'];
    if (png != null && dir != null) {
      await t.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/$png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    }
  }

  setUpAll(() async {
    const m = '/opt/flutter/bin/cache/artifacts/material_fonts';
    await _font('Roboto', '$m/Roboto-Regular.ttf');
    await _font('MaterialIcons', '$m/MaterialIcons-Regular.otf');
  });

  testWidgets('swisstopo : choix du niveau', (t) async {
    await open(t, 'swisstopo', png: 'swisstopo.png');
    expect(find.text('Swisstopo – carte nationale'), findsOneWidget);
    expect(find.text('Randonnée'), findsOneWidget);
    expect(find.text('Détaillé'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
  });

  testWidgets('OpenTopoMap : une autre carte est proposée', (t) async {
    await open(t, 'opentopomap', png: 'opentopomap.png');
    expect(find.textContaining('ne peut pas être téléchargé'), findsOneWidget);
    expect(find.text('Swisstopo – carte nationale'), findsOneWidget);
  });

  testWidgets('zone trop grande : niveaux grisés', (t) async {
    await open(
      t,
      'ign_plan',
      zoom: 7,
      bounds: LatLngBounds(const LatLng(41, 0), const LatLng(50, 12)),
    );
    expect(find.textContaining('Zone trop grande'), findsNWidgets(4));
    final b = t.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Télécharger'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(b.onPressed, isNull);
  });

  test('téléchargement : fichiers, cadence, arrêt et reprise', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('spot_tuiles');
    addTearDown(() => dir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    await initOffline();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var hits = 0;
    server.listen((r) {
      hits++;
      r.response
        ..add([1, 2, 3])
        ..close();
    });
    final src = OfflineSource(
      'essai',
      'Essai',
      'http://127.0.0.1:${server.port}/{z}/{x}/{y}',
      18,
    );
    final zone = OfflineZone(
      name: 'Essai',
      bounds: area,
      minZoom: 10,
      maxZoom: 13,
      sources: const ['essai'],
      date: DateTime(2026),
    );
    final dl = TileDownloader();
    final n = countDownload(area, 10, 13, [src]);
    void stop() {
      if (dl.done >= 10) dl.cancel();
    }

    dl.addListener(stop);
    await dl.run(zone, [src]);
    expect(dl.cancelled, isTrue);
    expect(hits, lessThan(n));
    expect((await loadZones()).single.name, 'Essai (incomplète)');
    dl.removeListener(stop);

    final before = hits;
    final w = Stopwatch()..start();
    await dl.run(zone, [src]);
    expect(dl.failed, 0);
    expect(hits, n, reason: 'les tuiles déjà là ne sont pas redemandées');
    expect(
      w.elapsedMilliseconds,
      greaterThan((n - before - 1) * tileInterval.inMilliseconds - 50),
    );
    expect((await loadZones()).single.name, 'Essai');
    await deleteZone((await loadZones()).single);
    expect(await offlineSize(), 0);
  });
}
