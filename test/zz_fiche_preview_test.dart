import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/ski_areas.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/snow_day.dart';
import 'package:carto_meteo_gps/src/snow_type.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_sheet.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'zz_ma_sortie_preview_test.dart' show loadImages;

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

const _day = [
  SnowSpan(SnowType.beton, 8, 11),
  SnowSpan(SnowType.moquette, 11, 13),
  SnowSpan(SnowType.soupe, 13, 17),
];
const _snow = SnowTypeForecast(
  now: SnowType.beton,
  today: _day,
  tomorrow: _day,
);

/// Aperçu de la fiche d'un point (FICHE_PNG=chemin.png pour l'écrire).
void main() {
  final out = Platform.environment['FICHE_PNG'];
  testWidgets('fiche d\'un point', (tester) async {
    await initializeDateFormatting('fr_FR');
    const m = '/opt/flutter/bin/cache/artifacts/material_fonts';
    await _font('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']);
    await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, now.hour);
    final hours = [
      for (var i = 0; i < 110; i++)
        () {
          final t = start.add(Duration(hours: i));
          final day = t.hour >= 8 && t.hour < 17;
          final rain = 1.5 * math.exp(-math.pow((i - 30) / 6, 2));
          return HourlyWeather(
            time: t,
            temperature: -2 + 5 * math.sin((t.hour - 9) / 24 * 2 * math.pi),
            apparentTemperature: -6,
            precipProbability: 40,
            precipitation: rain < 0.1 ? 0 : rain,
            weatherCode: rain > 0.3 ? 73 : (day ? 1 : 0),
            cloudCover: rain > 0.2 ? 90 : 20,
            windSpeed: 18 + 10 * math.sin(i / 8),
            windDirection: 300,
            windGusts: 35 + 12 * math.sin(i / 8),
            freezingLevel: 1200,
            snowDepth: 0.85,
            snowfall: rain < 0.1 ? 0 : rain * 0.7,
            isDay: day,
            sunshine: day && rain < 0.2 ? 50 : 0,
            cloudLevels: [
              for (final km in cloudLevelsKm)
                (100 *
                        math.exp(
                          -math.pow((i - 30) / 9, 2) -
                              math.pow((km - 2.5) / 2.5, 2),
                        ))
                    .clamp(0, 100)
                    .toDouble(),
            ],
            source: i < 40 ? 'AROME HD' : (i < 90 ? 'ARPEGE' : 'ECMWF IFS'),
          );
        }(),
    ];
    final w = PointWeather(
      model: modelById('pimo_fr'),
      elevation: 2120,
      hours: hours,
      daily: dailyFromHours(hours),
      freshSnow3d: 18,
    );
    final ava = AvalancheData(
      [
        AvalancheRegion('FR-03', [
          [
            [
              const LatLng(45.7, 6.7),
              const LatLng(45.7, 7.1),
              const LatLng(46.1, 7.1),
              const LatLng(46.1, 6.7),
            ],
          ],
        ]),
      ],
      {'FR-03': 'Mont-Blanc'},
      [
        AvalancheDay(DateTime(now.year, now.month, now.day), {'FR-03': 3}),
      ],
    );
    tester.view.physicalSize = const Size(412 * 2, 1400 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto', brightness: Brightness.dark),
          home: WeatherPage(
            point: const LatLng(45.92, 6.87),
            mode: SpotMode.neige,
            title: 'Les Grands Montets (Argentière)',
            avalanche: ava,
            debugWeather: w,
            debugSnowDensity: 280,
            debugSnowType: _snow,
            debugSkiArea: SkiArea('Les Grands Montets', const []),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Danger d\'avalanche'), findsOneWidget);
    expect(find.text('85 cm'), findsOneWidget);
    expect(find.text('18 cm'), findsOneWidget);
    expect(find.text('238 mm'), findsOneWidget);
    expect(find.text('modérée'), findsOneWidget);
    expect(find.text('Béton puis moquette puis soupe'), findsOneWidget);
    if (out != null) {
      await loadImages(tester);
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
      await tester.tap(find.text('Béton puis moquette puis soupe'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await loadImages(tester);
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File(out.replaceFirst('.png', '-heures.png'))
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.info_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await loadImages(tester);
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File(out.replaceFirst('.png', '-i.png'))
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  }, skip: out == null);
}
