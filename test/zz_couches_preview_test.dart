import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/favorites.dart';
import 'package:carto_meteo_gps/src/geocoding.dart';
import 'package:carto_meteo_gps/src/hut_sheet.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/menu/choice_sheet.dart';
import 'package:carto_meteo_gps/src/menu/flux.dart';
import 'package:carto_meteo_gps/src/modes_logo.dart';
import 'package:carto_meteo_gps/src/outings.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Toutes les couches, avec des données inventées : une image de l'écran, les
/// textes, les réglages gardés et les adresses appelées après chaque geste,
/// pour comparer deux versions de Spot :
///
///   COUCHES_OUT=/tmp/avant MATERIAL_FONTS=… flutter test test/zz_couches_preview_test.dart
Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<Uint8List> _tile(Color a, Color b) async {
  final r = ui.PictureRecorder();
  Canvas(r).drawRect(
    const Rect.fromLTWH(0, 0, 256, 256),
    Paint()
      ..shader = ui.Gradient.linear(Offset.zero, const Offset(256, 256), [
        a,
        b,
      ]),
  );
  final img = await r.endRecording().toImage(256, 256);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

String _day(DateTime d) => d.toIso8601String().substring(0, 10);

http.Response _json(Object? o) => http.Response.bytes(
  utf8.encode(jsonEncode(o)),
  200,
  headers: {'content-type': 'application/json'},
);

const _world = 20037508.342789244;

/// Cartes de neige du jour : toute la carte du monde en 4 x 2 cases.
Uint8List _snowFile(DateTime today, {bool fresh = false}) {
  const cm = [300, 300, 30, 30, 0, 0, 30, 30];
  final at = today.toUtc().toIso8601String();
  final head = jsonEncode({
    'version': 1,
    'largeur': 4,
    'hauteur': 2,
    'etendue': [-_world, -_world, _world, _world],
    if (fresh) ...{
      'calcul': at,
      'jours': [
        for (var i = -1; i < 3; i++) _day(today.add(Duration(days: i))),
      ],
    } else ...{
      'valable': at,
      'cartes_slf': false,
      'stations': 3,
      'bulletins': ['FR-03'],
      'skiabilite': {
        'tranches': [
          {
            'bas': 1000,
            'haut': 2000,
            'paliers': [10, 20, 40, 60, 80],
          },
        ],
        'zones': {
          for (var i = 4100; i < 4300; i++)
            'CH-$i': {
              'indice': i % 6,
              'origine': i.isEven ? 'stations' : 'modele',
              'cm': [i % 90],
              'indices': [i % 6],
            },
        },
      },
    },
  });
  return Uint8List.fromList(
    gzip.encode([
      ...utf8.encode('$head\n'),
      if (fresh)
        for (var d = 1; d < 5; d++)
          for (final v in cm) v ~/ 30 * d
      else ...[
        for (final v in cm) v >> 8,
        for (final v in cm) v & 255,
        for (final _ in cm) 1,
      ],
    ]),
  );
}

void main() {
  final out = Platform.environment['COUCHES_OUT'];
  final key = GlobalKey();
  final calls = <String>{};
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 6);
  late Uint8List base, slopes;

  Map<String, dynamic> meteo(Map<String, String> q, int i) {
    final days = int.parse(q['forecast_days'] ?? '3');
    final models = q['models']!.split(',');
    final daily = q['daily'];
    final n = daily == null ? days * 24 : days;
    final t0 = DateTime(now.year, now.month, now.day);
    double value(String v, int k) => switch (v) {
      'wind_speed_10m' => 5 + (i * 7 + k * 3) % 90,
      'wind_direction_10m' => (i * 31 + k * 9) % 360,
      'temperature_2m' => -8 + (i + k) % 22,
      'precipitation' => (i % 4) * 1.3,
      'snowfall' => (i % 3) * 0.6,
      'pressure_msl' => 990 + (i * 3 + k) % 40,
      'cape' => (i * 97 + k * 31) % 2500,
      'weather_code' => i.isEven ? 95 : 3,
      'sunshine_duration' => 3000.0 + (i * 400 + k * 900) % 25000,
      'daylight_duration' => 30000,
      _ => (i * 13 + k * 7) % 100,
    }.toDouble();
    return {
      (daily == null ? 'hourly' : 'daily'): {
        'time': [
          for (var k = 0; k < n; k++)
            daily == null
                ? t0.add(Duration(hours: k)).toIso8601String().substring(0, 16)
                : _day(DateTime(t0.year, t0.month, t0.day + k)),
        ],
        for (final v in (daily ?? q['hourly']!).split(','))
          for (final m in models)
            models.length == 1 ? v : '${v}_$m': [
              for (var k = 0; k < n; k++) value(v, k),
            ],
      },
    };
  }

  Future<http.Response> server(http.Request r) async {
    final u = r.url, q = u.queryParameters;
    final h = u.host;
    http.Response log(http.Response a) {
      calls.add('$u'.length > 300 ? '$u'.substring(0, 300) : '$u');
      return a;
    }

    if (h == 'api.open-meteo.com') {
      if (!u.path.contains('forecast')) return http.Response('', 404);
      final n = q['latitude']!.split(',').length;
      return log(_json([for (var i = 0; i < n; i++) meteo(q, i)]));
    }
    if ('$u'.contains('RATE.tiff')) {
      final f = File('test/fixtures/radar_p1.tiff').readAsBytesSync();
      final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(r.headers['Range']!)!;
      final a = int.parse(m[1]!), b = int.parse(m[2]!) + 1;
      return log(http.Response.bytes(f.sublist(a, math.min(b, f.length)), 206));
    }
    if (h == 'regions.avalanches.org') {
      if (u.path.contains('names')) return log(_json({'FR-03': 'Mont-Blanc'}));
      if (!u.path.contains('/FR_')) return log(http.Response('', 404));
      return log(
        _json({
          'features': [
            for (var i = 0; i < 4; i++)
              {
                'properties': {'id': 'FR-0${i + 1}'},
                'geometry': {
                  'type': 'Polygon',
                  'coordinates': [
                    [
                      [6.0 + i * 0.5, 45.6],
                      [6.4 + i * 0.5, 45.6],
                      [6.4 + i * 0.5, 46.1],
                      [6.0 + i * 0.5, 46.0],
                    ],
                  ],
                },
              },
          ],
        }),
      );
    }
    if (u.path == '/wfs/ows') {
      final f = Platform.environment['TRACES'];
      return f == null
          ? log(_json({'features': const []}))
          : log(http.Response.bytes(File(f).readAsBytesSync(), 200));
    }
    if (h == 'static.avalanche.report') {
      return log(
        _json({
          'maxDangerRatings': {
            for (var i = 1; i < 5; i++) 'FR-0$i': 1 + (i + now.day) % 5,
          },
        }),
      );
    }
    if (h == 'api.windy.com') {
      return log(
        _json({
          'webcams': [
            for (var i = 0; i < 3; i++)
              {
                'webcamId': i,
                'title': 'Webcam $i',
                'location': {'latitude': 46.9, 'longitude': 6.4 + i * 0.4},
              },
          ],
        }),
      );
    }
    if (h == 'winds.mobi') {
      return log(
        _json([
          for (var i = 0; i < 4; i++)
            {
              '_id': 'ffvl-$i',
              'alt': 1000 + i,
              'loc': {
                'type': 'Point',
                'coordinates': [6.3 + i * 0.4, 46.7],
              },
              'short': 'Balise $i',
              'status': 'green',
              'url': {'default': 'https://exemple.org'},
              'last': {
                '_id': now.millisecondsSinceEpoch ~/ 1000 - 300,
                'w-dir': 90 * i,
                'w-avg': 10.0 * i,
                'w-max': 15.0 * i,
              },
            },
        ]),
      );
    }
    if (h.contains('pioupiou') || h.contains('openwindmap')) {
      return log(_json({'data': []}));
    }
    if (h.contains('refuges.info')) {
      return log(
        _json({
          'features': [
            for (var i = 0; i < 4; i++)
              {
                'geometry': {
                  'coordinates': [6.3 + i * 0.4, 46.5],
                },
                'properties': {
                  'id': i,
                  'nom': 'refuge $i',
                  'type': {
                    'id': [7, 9, 10, 23][i],
                  },
                  'coord': {'alt': 2000},
                  'etat': {'id': 'ouverture', 'valeur': ''},
                  'lien': 'https://www.refuges.info/point/$i/',
                },
              },
          ],
        }),
      );
    }
    if (h.contains('camptocamp')) {
      if (!u.path.contains('partner')) {
        return log(_json({'total': 0, 'documents': []}));
      }
      return log(
        _json({
          'total': 2,
          'items': [
            for (var i = 0; i < 2; i++)
              {
                'id': 'skitour:$i',
                'source': 'skitour',
                'url': 'https://skitour.fr/sorties/$i',
                'title': 'Sortie $i',
                'lang': 'fr',
                'date': _day(today.subtract(Duration(days: i * 3))),
                'author': {'name': 'Maxime'},
                'activities': ['skitouring'],
                'elevation_max': 2718,
                'height_diff_up': 1250,
                'orientations': ['N'],
                'geometry': {
                  'geom': jsonEncode({
                    'type': 'Point',
                    'coordinates': [
                      for (final v in [
                        latLngToMercator(LatLng(46.3, 6.5 + i * 0.5)),
                      ]) ...[v.$1, v.$2],
                    ],
                  }),
                  'quality': i == 0 ? 'summit' : 'area_centroid',
                },
                'credit': {'site': 'skitour.fr'},
              },
          ],
        }),
      );
    }
    if (h == 'spot.maxofficine.fr') {
      return q['r'] != 'sorties'
          ? http.Response('', 404)
          : log(
              _json({
                'sorties': [
                  {
                    'id': 'a',
                    'lat': 46.1,
                    'lon': 7.6,
                    'nom': 'Sortie Spot',
                    'date': _day(today),
                  },
                ],
              }),
            );
    }
    if ('$u'.contains('slf.ch') && u.path.endsWith('/stations')) {
      return log(
        _json([
          for (var i = 0; i < 3; i++)
            {
              'code': 'S$i',
              'label': 'Station $i',
              'lon': 6.6 + i * 0.5,
              'lat': 46.55,
              'elevation': 2558.0,
              'type': 'SNOW_FLAT',
            },
        ]),
      );
    }
    if (u.path.endsWith('/daily-snow')) {
      return log(
        _json([
          for (var i = 0; i < 3; i++)
            for (var d = 0; d < 3; d++)
              {
                'station_code': 'S$i',
                'measure_date':
                    '${_day(today.subtract(Duration(days: d)))}'
                    'T00:00:00',
                'HS': 60.0 * (i + 1) - d,
                'HN_1D': 2.5,
              },
        ]),
      );
    }
    if (u.path.endsWith('.gz') || '$u'.contains('spot-versions')) {
      final fresh = u.path.contains('fraiche');
      return log(http.Response.bytes(_snowFile(today, fresh: fresh), 200));
    }
    if (u.path.endsWith('.png') ||
        u.path.endsWith('.jpeg') ||
        u.path.endsWith('.jpg') ||
        '$u'.toUpperCase().contains('TILE')) {
      final s = '$u'.toLowerCase();
      return http.Response.bytes(
        s.contains('slope') || s.contains('hangneigung') ? slopes : base,
        200,
      );
    }
    return log(http.Response('', 404));
  }

  Future<void> wait(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    await wait(t);
    await t.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await b.toImage()).toByteData(
        format: ui.ImageByteFormat.png,
      );
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
    final p = await SharedPreferences.getInstance();
    final keys = p.getKeys().toList()..sort();
    File('$out/$name.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert({
        'textes': [
          for (final w in t.widgetList<Text>(find.byType(Text)))
            w.data ?? w.textSpan?.toPlainText(),
        ],
        'gardé': {
          for (final k in keys)
            if (!k.startsWith('om')) k: p.get(k),
        },
        'appels': calls.toList()..sort(),
      }),
    );
    calls.clear();
  }

  void scene(
    String name,
    SpotMode mode,
    Map<String, Object> prefs,
    Future<void> Function(WidgetTester t, String n) body, {
    double width = 412,
    double height = 892,
  }) {
    testWidgets(name, (t) async {
      await http.runWithClient(() async {
        await initializeDateFormatting('fr_FR');
        final m = Platform.environment['MATERIAL_FONTS']!;
        await _font('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']);
        await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
        await t.runAsync(() async {
          // FOND_PNG : une vraie tuile, pour juger les couleurs.
          final real = Platform.environment['FOND_PNG'];
          base = real != null
              ? File(real).readAsBytesSync()
              : await _tile(const Color(0xFFE8F0D8), const Color(0xFF405060));
          slopes = await _tile(
            const Color(0x00E4003A),
            const Color(0xFFE4003A),
          );
        });
        final dir = Directory.systemTemp.createTempSync('couches');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (_) async => dir.path,
            );
        PackageInfo.setMockInitialValues(
          appName: 'Spot',
          packageName: 'spot',
          version: '0',
          buildNumber: '0',
          buildSignature: '',
        );
        SharedPreferences.setMockInitialValues({
          'mode': mode.name,
          'defaultOpenTopo': true,
          'defaultCopernicus': true,
          'basOuvert': true,
          ...prefs,
        });
        windyKey.value = 'cle';
        t.view.physicalSize = Size(width, height);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        calls.clear();
        // Les centres de pression inventés débordent parfois du cadre.
        final report = FlutterError.onError;
        FlutterError.onError = (d) =>
            '${d.exception}'.contains('overflowed') ? null : report!(d);
        addTearDown(() => FlutterError.onError = report);
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Roboto'),
              home: const MapScreen(),
            ),
          ),
        );
        await wait(t, 20);
        await body(t, name);
        FlutterError.onError = report;
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 20));
        await wait(t, 4);
      }, () => MockClient(server));
    }, skip: out == null);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f, warnIfMissed: false);
    await wait(t);
  }

  Future<void> sun(WidgetTester t) => tap(t, find.byType(SpotDot).last);

  /// Ouvre les réglages des couches affichées et touche [f].
  Future<void> inPanel(WidgetTester t, Finder f) async {
    await tap(t, find.byTooltip('Réglages des couches affichées'));
    await tap(t, f);
  }

  Future<void> move(WidgetTester t, LatLng p, double zoom) async {
    t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.move(p, zoom);
    await t.drag(find.byType(FlutterMap), const Offset(30, 0));
    await t.pump(const Duration(seconds: 1));
    await wait(t);
  }

  Future<void> back(WidgetTester t) async {
    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await wait(t);
  }

  Offset at(WidgetTester t, double lat, double lon) => t
      .widget<FlutterMap>(find.byType(FlutterMap))
      .mapController!
      .camera
      .latLngToScreenOffset(LatLng(lat, lon));

  final points = {
    'slopes_neige': true,
    'webcams_neige': true,
    'huts_neige': true,
    'outings': true,
  };

  scene('neige-points', SpotMode.neige, points, (t, n) async {
    await shot(t, '$n-1');
    await tap(t, find.byType(HutBadge).first);
    await shot(t, '$n-2-refuge');
    await back(t);
    await tap(t, find.byIcon(Icons.downhill_skiing).first);
    await shot(t, '$n-3-sortie');
    await back(t);
    await tap(t, find.byIcon(Icons.videocam).first);
    await shot(t, '$n-4-webcam');
    await back(t);
    await move(t, const LatLng(46.5, 6.8), 11.6);
    await shot(t, '$n-5-zoom');
    // Ferme les lignes l'une après l'autre.
    await tap(t, find.byTooltip('Réglages des couches affichées'));
    for (var i = 0; i < 4; i++) {
      await shot(t, '$n-6-ferme-$i');
      await tap(t, find.text('Masquer').first);
    }
    await shot(t, '$n-7-rien');
  }, height: 1300);

  scene(
    'neige-avalanche',
    SpotMode.neige,
    {...points, 'avalanche': true, 'field_neige': 'wind'},
    (t, n) async {
      await shot(t, '$n-1');
      // Le vent d'abord ; l'avalanche se choisit dans le panneau.
      await inPanel(t, find.text('Avalanche'));
      await tap(t, find.byType(ChoiceChip).first);
      await shot(t, '$n-2-hier');
      await tap(t, find.byTooltip('Réglages des couches affichées'));
      await t.drag(find.byType(Slider).last, const Offset(20, 0));
      await shot(t, '$n-3-opacite');
      await back(t);
      await tap(t, find.byTooltip('Avancer d\'un cran').first);
      await shot(t, '$n-4-heure');
      await t.tapAt(at(t, 45.8, 7.7));
      await shot(t, '$n-5-fiche');
    },
    height: 1500,
  );

  for (final f in ['cloudCover', 'precipitation', 'sunshine']) {
    scene('neige-$f', SpotMode.neige, {'field_neige': f}, (t, n) async {
      await shot(t, '$n-1');
      await tap(t, find.byTooltip('Avancer d\'un cran').first);
      await shot(t, '$n-2-heure');
      await t.pump(const Duration(seconds: 5));
      await tap(t, find.byTooltip('Reculer d\'un cran').first);
      await tap(t, find.byTooltip('Modèle'));
      await shot(t, '$n-3-modeles');
      await tap(t, find.byType(PanelChoice).at(1));
      await shot(t, '$n-4-modele');
      await inPanel(t, find.byTooltip('Actualiser'));
      await shot(t, '$n-5-actualise');
    });
  }

  for (final f in ['temperature', 'pressure', 'thunder', 'wind']) {
    scene(
      'vent-$f',
      SpotMode.vent,
      {'field_vent': f, 'windStations': true, 'webcams_vent': true},
      (t, n) async {
        await shot(t, '$n-1');
        await tap(t, find.byTooltip('Avancer d\'un cran').first);
        await shot(t, '$n-2-heure');
        await t.tapAt(at(t, 46.7, 6.7));
        await shot(t, '$n-3-balise');
      },
      height: 1100,
    );
  }

  scene('neige-hauteur', SpotMode.neige, {'field_neige': 'snowDepth'}, (
    t,
    n,
  ) async {
    await shot(t, '$n-1-satellite');
    await move(t, const LatLng(46.5, 6.8), 11);
    await shot(t, '$n-2-satellite-zoom');
    await tap(t, find.text('Hauteur'));
    await shot(t, '$n-3-hauteur');
    await move(t, const LatLng(46.5, 7), 8);
    await t.tapAt(at(t, 46.55, 7.1));
    await shot(t, '$n-4-station');
    await back(t);
    await inPanel(t, find.byType(Switch).last);
    await shot(t, '$n-5-sans-stations');
    await back(t);
    await tap(t, find.text('Skiabilité'));
    await sun(t);
    await shot(t, '$n-6-zones');
    await sun(t);
    await t.tapAt(at(t, 46.3, 7.6));
    await shot(t, '$n-7-zone');
    await back(t);
    await tap(t, find.text('Sources et infos'));
    await shot(t, '$n-8-infos');
  });

  scene('neige-ensemble', SpotMode.neige, {}, (t, n) async {
    for (final (name, c, z) in const [
      ('arc', LatLng(45.9, 8.5), 5.6),
      ('sud', LatLng(45.3, 6.6), 7.0),
      ('nord', LatLng(45.4, 6.4), 8.0),
      ('pres', LatLng(45.9, 6.7), 9.2),
      ('fondu', LatLng(45.9, 6.7), 9.5),
      ('topo', LatLng(45.9, 6.7), 10.0),
    ]) {
      await move(t, c, z);
      await shot(t, '$n-$name');
    }
    await move(t, const LatLng(45.4, 6.4), 8);
    await sun(t);
    await tap(t, find.text('Pluie'));
    await shot(t, '$n-pluie');
  });

  scene(
    'etoile',
    SpotMode.neige,
    {'field_neige': 'snowDepth', 'basOuvert': false},
    (t, n) async {
      Place at(String name, double lat, double lon, String region) => Place(
        name: name,
        point: LatLng(lat, lon),
        region: region,
        country: 'France',
      );
      favorites.value = [
        at('Chamonix', 45.92, 6.87, 'Haute-Savoie'),
        at('La Grave', 45.05, 6.31, 'Hautes-Alpes'),
      ];
      recentPlaces.value = [
        at('Val Thorens', 45.3, 6.58, 'Savoie'),
        at('La Grave', 45.05, 6.31, 'Hautes-Alpes'),
        at('Beaufort', 45.72, 6.57, 'Savoie'),
        at('Cervières', 44.87, 6.72, 'Hautes-Alpes'),
      ];
      await tap(t, find.byTooltip('Lieux favoris et derniers lieux'));
      await shot(t, '$n-1');
      await tap(t, find.text('Val Thorens'));
      await sun(t);
      await shot(t, '$n-2');
      await tap(t, find.text('Pluie'));
      await sun(t);
      await shot(t, '$n-3');
      await tap(t, find.byTooltip(RegExp('la légende')));
      await shot(t, '$n-4');
    },
  );

  // TRACES : une vraie réponse de l'IGN, autour de La Grave.
  scene(
    'neige-traces',
    SpotMode.neige,
    {'outings': true, 'outingsView': 'traces'},
    (t, n) async {
      await move(t, const LatLng(45.07, 6.32), 12.4);
      await shot(t, '$n-1');
      await sun(t);
      await shot(t, '$n-2-ouvert');
      await t.tapAt(at(t, 45.09884481, 6.28594275));
      await wait(t);
      await shot(t, '$n-3-trace');
      await t.pump(const Duration(seconds: 1));
    },
  );

  scene('neige-fraiche', SpotMode.neige, {'field_neige': 'freshSnow'}, (
    t,
    n,
  ) async {
    await shot(t, '$n-1');
    await tap(t, find.byTooltip('Reculer d\'un cran').first);
    await shot(t, '$n-2-hier');
    await inPanel(t, find.text('Masquer'));
    await shot(t, '$n-3-ferme');
  });

  for (final mode in SpotMode.values) {
    scene('colonne-${mode.name}', mode, {}, (t, n) async {
      await sun(t);
      // Chaque couche l'une après l'autre, puis la dernière éteinte.
      final all = fluxOf(mode);
      for (final (i, f) in [...all, all.last].indexed) {
        await tap(t, find.text(fluxInfo(f).short).first);
        await shot(t, '$n-$i-$f');
      }
    }, height: 1200);
  }

  // Les mêmes commandes sur tous les écrans, menu fermé puis ouvert.
  for (final (name, width, height, left) in [
    ('petit', 360.0, 640.0, false),
    ('telephone', 412.0, 892.0, false),
    ('gaucher', 412.0, 892.0, true),
    ('couche', 892.0, 412.0, false),
    ('tablette', 800.0, 1100.0, false),
    ('ordinateur', 1280.0, 760.0, false),
    ('ordinateur-gaucher', 1280.0, 760.0, true),
  ]) {
    scene(
      'ecran-$name',
      SpotMode.neige,
      {'field_neige': 'precipitation', 'basOuvert': false},
      (t, n) async {
        leftHanded.value = left;
        addTearDown(() => leftHanded.value = false);
        await shot(t, '$n-1');
        await sun(t);
        await shot(t, '$n-1-menu');
        await sun(t);
        await tap(t, find.byTooltip(RegExp('la légende')));
        await shot(t, '$n-1-legende');
        await sun(t);
        await shot(t, '$n-2');
        if (find.text('Menu').evaluate().isEmpty) await sun(t);
        await tap(t, find.byTooltip('Réglages des couches affichées'));
        await tap(t, find.text('Masquer'));
        await shot(t, '$n-3-sans-couche');
      },
      width: width,
      height: height,
    );
  }

  scene(
    'changer-de-mode',
    SpotMode.neige,
    {...points, 'avalanche': true, 'field_neige': 'precipitation'},
    (t, n) async {
      for (final (i, m) in [SpotMode.vent, SpotMode.neige].indexed) {
        if (i == 0) await sun(t);
        await tap(t, find.text('Menu').last);
        await tap(t, find.text('Changer').last);
        await shot(t, '$n-$i-choix');
        await tap(
          t,
          find.byWidgetPredicate((w) => w is ModeLogo && w.mode == m).last,
        );
        await shot(t, '$n-$i');
        await back(t);
        await shot(t, '$n-$i-carte');
      }
    },
    height: 1500,
  );
}
