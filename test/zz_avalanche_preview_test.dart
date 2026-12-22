import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/avalanche_bulletin.dart';
import 'package:carto_meteo_gps/src/avalanche_sheet.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

/// Aperçu de la fiche avalanche (AVALANCHE_PNG=chemin.png pour l'écrire).
void main() {
  final out = Platform.environment['AVALANCHE_PNG'];
  testWidgets('fiche avalanche', (tester) async {
    await initializeDateFormatting('fr_FR');
    const m = '/opt/flutter/bin/cache/artifacts/material_fonts';
    await _font('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']);
    await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
    tester.view.physicalSize = const Size(412 * 2, 1750 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto', brightness: Brightness.dark),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.only(top: 24),
              child: AvalancheSheet(
                data: AvalancheData(
                  const [],
                  const {'FR-03': 'Mont-Blanc'},
                  [
                    AvalancheDay(DateTime(2026, 12, 22), const {'FR-03': 3}),
                    AvalancheDay(DateTime(2026, 12, 23), const {'FR-03': 3}),
                  ],
                ),
                region: AvalancheRegion('FR-03', const []),
                day: 1,
                onWeather: () {},
                load: (id, day) async => parseAvalancheBulletin(
                  jsonDecode(
                    File('test/fixtures/bra_camptocamp_fr03.json')
                        .readAsStringSync(),
                  ),
                  id,
                  day,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(out!).writeAsBytesSync(png!.buffer.asUint8List());
    });
  }, skip: out == null);
}
