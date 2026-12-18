import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Aperçu de la couche précipitations (pluie à l'ouest, neige à l'est,
/// mélange entre les deux) : `PRECIP_PNG=/chemin.png flutter test ...`.
void main() {
  final out = Platform.environment['PRECIP_PNG'];
  testWidgets('aperçu pluie et neige', (tester) async {
    const m = '/opt/flutter/bin/cache/artifacts/material_fonts';
    final l = FontLoader('Roboto')
      ..addFont(
        Future.value(
          ByteData.sublistView(File('$m/Roboto-Regular.ttf').readAsBytesSync()),
        ),
      );
    await l.load();
    const d = 0.02;
    final cells = <GridCell>[];
    for (var r = 0; r < 50; r++) {
      for (var c = 0; c < 50; c++) {
        final lat = 45.85 + (r + 0.5) * d, lon = 6.2 + (c + 0.5) * d;
        // Deux bandes de pluie obliques, plus fortes au centre.
        final band = math.sin((lat - 46) * 9 + (lon - 6.4) * 6);
        final mm = math.max(0.0, band * 9 - 1.5 + math.cos(lon * 40) * 1.2);
        final share = ((lon - 6.5) / 0.45).clamp(0.0, 1.0);
        cells.add(
          GridCell(
            LatLng(lat, lon),
            [mm],
            const [],
            layers: [
              [share],
            ],
          ),
        );
      }
    }
    final g = WeatherGrid(
      field: WeatherField.precipitation,
      model: const WeatherModel('x', 'x', 'x'),
      times: [DateTime(2026, 12, 19, 9)],
      cells: cells,
      dLat: d,
      dLon: d,
    );
    final img = await tester.runAsync(() => gridImage(g, 0));
    tester.view.physicalSize = const Size(412 * 2, 760 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: ColoredBox(
                    color: const Color(0xFFEDEBE6),
                    child: FlutterMap(
                      options: const MapOptions(
                        initialCenter: LatLng(46.4, 6.7),
                        initialZoom: 9.6,
                      ),
                      children: [
                        ...weatherMapLayers(
                          g,
                          0,
                          image: img,
                          labels: false,
                          opacity: 0.75,
                        ),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.all(10),
                  child: WeatherLegend(field: WeatherField.precipitation),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final shot = await b.toImage(pixelRatio: 2);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File(out!).writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: out == null);
}
