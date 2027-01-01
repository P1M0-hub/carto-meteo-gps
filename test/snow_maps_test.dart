import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/satellite_store.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/snow_maps.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Carte des Alpes de 4 x 2 cases sur la tuile 0/0/0 entière.
const world = 20037508.342789244;
const extent = [-world, -world, world, world];

Uint8List alpsFile({
  bool slf = false,
  List<int> cm = const [300, 300, 30, 30, 0, 0, 30, 30],
  List<int> swiss = const [0, 0, 0, 0, 1, 1, 1, 1],
}) {
  final head = jsonEncode({
    'version': 1,
    'largeur': 4,
    'hauteur': 2,
    'etendue': extent,
    'valable': DateTime.now().toUtc().toIso8601String(),
    'cartes_slf': slf,
  });
  return Uint8List.fromList(
    gzip.encode([
      ...utf8.encode('$head\n'),
      for (final v in cm) v >> 8,
      for (final v in cm) v & 255,
      ...swiss,
    ]),
  );
}

Color? pixel(Uint8List rgba, int x, int y) {
  final k = (y * 256 + x) * 4;
  if (rgba[k + 3] == 0) return null;
  return Color.fromARGB(255, rgba[k], rgba[k + 1], rgba[k + 2]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final webp = File('test/fixtures/slf_carte_synthetique.webp')
      .readAsBytesSync();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR');
    dir = Directory.systemTemp.createTempSync('neige');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
  });
  setUp(() {
    final d = Directory('${dir.path}/enneigement');
    if (d.existsSync()) {
      for (final f in d.listSync()) {
        f.deleteSync();
      }
    }
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('fichier des Alpes', () {
    final r = parseAlpsSnow(alpsFile(slf: true));
    expect((r.width, r.height), (4, 2));
    expect(r.values, [300, 300, 30, 30, 0, 0, 30, 30]);
    expect(r.mask, [0, 0, 0, 0, 255, 255, 255, 255]);
    expect(r.slfAllowed, isTrue);
    expect(
      () => parseAlpsSnow(Uint8List.fromList(gzip.encode(utf8.encode('{}\n')))),
      throwsA(anything),
    );
  });

  SnowRaster slf({bool relative = false}) => parseSlfSnow(
    webp,
    extent: extent,
    validAt: DateTime.now(),
    relative: relative,
  );

  test('carte du SLF : valeur dans le rouge, de 1 à 400 cm ou 0 à 170 %', () {
    expect(slf().values[0], closeTo(80.8, 0.1));
    expect(slf().values[2], 400);
    expect(slf(relative: true).values[0], closeTo(34, 0.1));
    expect(slf(relative: true).values[2], 170);
    expect(slf().mask, [255, 255, 255, 255, 255, 255, 0, 0]);
  });

  test('couleurs : modèle seul, puis SLF en Suisse', () {
    final alps = parseAlpsSnow(alpsFile());
    final model = paintSnowDepth(0, 0, 0, alps, null);
    expect(pixel(model, 10, 10), const Color(0xFF610432)); // 300 cm
    expect(pixel(model, 245, 10), const Color(0xFF99F0B2)); // 30 cm
    expect(pixel(model, 10, 245), isNull); // sans neige
    expect(pixel(model, 245, 245), const Color(0xFF99F0B2));

    final both = paintSnowDepth(0, 0, 0, alps, slf());
    expect(pixel(both, 10, 10), const Color(0xFF3296B4)); // 80 cm au SLF
    // Suisse sans valeur du SLF : pas de neige, même si le modèle en met.
    expect(pixel(both, 245, 245), isNull);

    final relative = paintRelativeSnow(0, 0, 0, slf(relative: true));
    expect(pixel(relative, 10, 10), const Color(0xFFFB6723)); // 34 %
    expect(pixel(relative, 245, 245), isNull);
    // Une tuile hors de la carte reste vide.
    expect(paintSnowDepth(1, 5, 5, alps, null).every((v) => v == 0), isTrue);
  });

  test('zones : valeurs du fichier du matin et contours embarqués', () async {
    final head = jsonEncode({
      'version': 1,
      'largeur': 1,
      'hauteur': 1,
      'etendue': extent,
      'valable': DateTime.now().toUtc().toIso8601String(),
      'skiabilite': {
        'tranches': [
          {
            'bas': 500,
            'haut': 1000,
            'paliers': [5, 10, 20, 30, 40],
          },
          {
            'bas': 1000,
            'haut': 2000,
            'paliers': [10, 20, 40, 60, 80],
          },
        ],
        'zones': {
          'CH-1111': {
            'indice': 1,
            'origine': 'stations',
            'cm': [0, 40],
            'indices': [0, 3],
          },
          'CH-2222': {
            'indice': null,
            'origine': 'modele',
            'cm': [0, null],
            'indices': [0, null],
          },
        },
      },
      'stations': 3,
      'bulletins': ['FR-03'],
    });
    final r = parseAlpsSnow(
      Uint8List.fromList(gzip.encode([...utf8.encode('$head\n'), 0, 9, 0])),
    );
    expect(r.stations, 3);
    expect(r.skiBands.first.steps, [5, 10, 20, 30, 40]);
    expect(r.ski['CH-1111']!.note, 1.5);
    expect(r.ski['CH-1111']!.depths, [0, 40]);
    expect(r.ski['CH-2222']!.note, isNull);
    expect(skiNote(1.5), '1,5');
    expect(skiNote(8 / 3), '2,7');
    expect(skiNote(3), '3');
    expect(skiColor(2), skiColors[2]);
    expect(skiColor(5), skiColors[5]);
    expect(skiColor(2.5), isNot(anyOf(skiColors[2], skiColors[3])));
    expect(r.ski['CH-2222']!.indices, [0, null]);
    expect(r.bulletins, {'FR-03'});
    expect(r.credits, 'MétéoSuisse, SLF, Météo-France');
    // L'ancien fichier, sans zones, reste lisible.
    expect(parseAlpsSnow(alpsFile()).ski, isEmpty);

    final zones = parseSnowZones(
      File('assets/neige/zones.json.gz').readAsBytesSync(),
    );
    expect(zones.length, greaterThan(400));
    final valais = zones.firstWhere((z) => z.id == 'CH-4123');
    expect(valais.name, isNot('CH-4123'));
    expect(valais.polygons.first.first.length, greaterThan(3));
    for (final z in zones) {
      for (final p in z.polygons.first.first) {
        expect(p.latitude, inInclusiveRange(41, 50));
        expect(p.longitude, inInclusiveRange(4, 18));
      }
    }
  });

  test('relief : plus de neige au-dessus de la case, moins en dessous', () {
    // Moitié ouest à 1000 m et 50 cm, moitié est à 2000 m et 100 cm.
    const w = 32, h = 16;
    final alps = SnowRaster(
      width: w,
      height: h,
      extent: extent,
      validAt: DateTime.now(),
      values: Float32List.fromList([
        for (var k = 0; k < w * h; k++) k % w < w ~/ 2 ? 50 : 100,
      ]),
      mask: Uint8List(w * h),
    );
    final bytes = Uint8List.fromList([
      for (var k = 0; k < 16 * w * h; k++) k % (4 * w) < 2 * w ? 50 : 100,
    ]);
    final levels = prepareRelief((bytes, w, h))!;
    final relief = SnowRelief(
      levels,
      snowGradient((levels.last.altitude, alps.values, w, h)),
    );
    expect(relief.mean.first, 1000 / 20);
    expect(relief.mean.last, 2000 / 20);
    // 50 cm de plus pour 1000 m, à la limite des deux moitiés.
    expect(relief.gradient[8 * w + w ~/ 2] / 20, closeTo(0.05, 0.002));
    // Terrain plat : ombrage neutre, couleurs inchangées.
    expect(relief.levels.last.shade.first, 200);
    final plain = paintSnowDepth(0, 0, 0, alps, null);
    final fine = paintSnowDepth(0, 0, 0, alps, null, relief);
    expect(pixel(fine, 10, 10), pixel(plain, 10, 10));
    // Un relief d'une autre taille est ignoré.
    expect(prepareRelief((Uint8List(4), w, h)), isNull);
  });

  /// Trois jours à partir de [first] : 0, 25 puis 100 cm partout.
  Uint8List freshFile(DateTime first) {
    final head = jsonEncode({
      'version': 1,
      'largeur': 4,
      'hauteur': 2,
      'etendue': extent,
      'jours': [
        for (var k = 0; k < 3; k++)
          DateFormat('yyyy-MM-dd')
              .format(DateTime(first.year, first.month, first.day + k)),
      ],
      'calcul': DateTime.now().toUtc().toIso8601String(),
    });
    return Uint8List.fromList(
      gzip.encode([
        ...utf8.encode('$head\n'),
        for (final cm in const [0, 25, 100]) ...List.filled(8, cm),
      ]),
    );
  }

  test('neige fraîche : une carte par jour', () async {
    final now = DateTime.now();
    final f = parseFreshSnow(
      freshFile(DateTime(now.year, now.month, now.day - 1)),
    );
    expect(f.days, hasLength(3));
    expect(f.todayIndex(), 1);
    // Un vieux fichier : le dernier jour connu.
    expect(f.todayIndex(DateTime(now.year + 1)), 2);
    Color? at(int day) => pixel(paintFreshSnow(0, 0, 0, f, day), 9, 9);
    expect(at(0), isNull);
    expect(at(1), const Color(0xFF53BD9F));
    expect(at(2), const Color(0xFF4D020F));

    final asked = <String>[];
    final maps = SnowMaps(
      client: MockClient((r) async {
        asked.add(r.url.toString());
        return http.Response.bytes(freshFile(now), 200);
      }),
    );
    await maps.load(SnowMapKind.fresh);
    expect(asked, [freshSnowUrl]);
    expect(maps.ready(SnowMapKind.fresh), isTrue);
    expect(maps.ready(SnowMapKind.depth), isFalse);
  });

  http.Client server(List<String> asked, {bool slf = false}) => MockClient((
    req,
  ) async {
    asked.add(req.url.host);
    if (req.url.host == 'raw.githubusercontent.com') {
      return http.Response.bytes(alpsFile(slf: slf), 200);
    }
    return http.Response.bytes(
      webp,
      200,
      headers: {
        'ch.slf.snow-maps.extent': jsonEncode(extent),
        'ch.slf.snow-maps.valid-at': DateTime.now().toUtc().toIso8601String(),
      },
    );
  });

  test('sans accord, rien n\'est demandé au SLF', () async {
    final asked = <String>[];
    final maps = SnowMaps(client: server(asked));
    expect(await maps.load(SnowMapKind.depth), isNull);
    await maps.load(SnowMapKind.relative);
    expect(asked, ['raw.githubusercontent.com']);
    expect(maps.ready(SnowMapKind.depth), isTrue);
    expect(maps.ready(SnowMapKind.relative), isFalse);
  });

  test('avec les cartes du SLF', () async {
    final asked = <String>[];
    final maps = SnowMaps(client: server(asked, slf: true));
    await maps.load(SnowMapKind.depth, alpsOnly: true);
    expect(asked, hasLength(1));
    await maps.load(SnowMapKind.depth);
    await maps.load(SnowMapKind.relative);
    expect(asked, [
      'raw.githubusercontent.com',
      'snow-maps-hs.slf.ch',
      'snow-maps-hsrel.slf.ch',
    ]);
    expect(maps.slfDepth, isNotNull);
    expect(maps.ready(SnowMapKind.relative), isTrue);
  });

  test('âge : moins de 24 h, de 24 h à 4 jours, au-delà', () async {
    Future<(DateTime?, int)> after(Duration age) async {
      await writeSatelliteTile(
        'carte_alpes',
        Uint8List.fromList([
          ...utf8.encode(
            '${jsonEncode({'checked': DateTime.now().subtract(age).millisecondsSinceEpoch})}\n',
          ),
          ...alpsFile(),
        ]),
      );
      final asked = <String>[];
      final maps = SnowMaps(client: server(asked));
      final ask = await maps.load(SnowMapKind.depth);
      expect(maps.ready(SnowMapKind.depth), isTrue);
      return (ask, asked.length);
    }

    expect(await after(const Duration(hours: 3)), (null, 0));
    final (ask, n) = await after(const Duration(hours: 30));
    expect(ask, isNotNull);
    expect(n, 0);
    expect(await after(const Duration(days: 5)), (null, 1));
  });

  test('sans réseau : la carte gardée reste affichée', () async {
    final asked = <String>[];
    await SnowMaps(client: server(asked)).load(SnowMapKind.depth);
    final off = SnowMaps(
      client: MockClient((_) async => throw http.ClientException('coupé')),
    );
    await off.load(SnowMapKind.depth, force: true);
    expect(off.failed, isTrue);
    expect(off.ready(SnowMapKind.depth), isTrue);
  });

  test('anciennes sources', () {
    expect(SnowView.of(null), SnowView.satellite);
    expect(SnowView.of('copernicus'), SnowView.satellite);
    expect(SnowView.of('icon_d2'), SnowView.depth);
    expect(SnowView.of('relative'), SnowView.relative);
    expect(SnowView.of('zones'), SnowView.zones);
  });

  testWidgets('panneau : vue de la neige, pas de barre, message pour zoomer', (
    tester,
  ) async {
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
    Future<void> settle() async {
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .move(const LatLng(46.2, 7.5), 6);
    await settle();
    const zoom = 'Zoomez pour afficher la vue satellite.';
    expect(find.text(zoom), findsOneWidget);
    // La neige au sol ne défile pas dans le temps.
    expect(find.byType(Slider), findsNothing);

    Future<void> view(String from, String to) async {
      await tester.tap(find.text(from));
      await settle();
      await tester.tap(find.text(to));
    }

    await view('Vue satellite', 'Hauteur de neige');
    await settle();
    expect(find.text(zoom), findsNothing);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('snowSource'), 'hauteur');
    expect(find.byType(SkiLegend), findsNothing);
    await view('Hauteur de neige', 'Skiabilité');
    await settle();
    expect(p.getString('snowSource'), 'zones');
    // Le soleil ouvre la légende.
    expect(find.byType(SkiLegend), findsNothing);
    await tester.tap(find.byType(SpotDot));
    await settle();
    expect(find.byType(SkiLegend), findsOneWidget);

    // Le bouton « i » explique la vue affichée.
    await tester.tap(find.byIcon(Icons.info_outline));
    await settle();
    expect(find.textContaining('zone de bulletin d\'avalanche'), findsWidgets);
    expect(find.text('Limites'), findsOneWidget);
    expect(find.text('Sources'), findsOneWidget);
    await tester.tap(find.byTooltip('Fermer'));
    await settle();
    expect(find.text('Limites'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
