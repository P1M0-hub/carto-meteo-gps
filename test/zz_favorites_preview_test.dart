import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/favorites.dart';
import 'package:carto_meteo_gps/src/geocoding.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Aperçu de la barre de recherche avec la liste des favoris ouverte :
/// `FAV_PNG=/chemin.png flutter test test/zz_favorites_preview_test.dart`.
void main() {
  final out = Platform.environment['FAV_PNG'];
  testWidgets('aperçu des favoris', (tester) async {
    const m = '/opt/flutter/bin/cache/artifacts/material_fonts';
    for (final (fam, files) in [
      ('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']),
      ('MaterialIcons', ['$m/MaterialIcons-Regular.otf']),
    ]) {
      final l = FontLoader(fam);
      for (final f in files) {
        l.addFont(
          Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
        );
      }
      await l.load();
    }
    favorites.value = const [
      Place(
        name: 'La Grave',
        point: LatLng(45.045, 6.306),
        region: 'Provence-Alpes-Côte d\'Azur',
        country: 'France',
        elevation: 1526,
      ),
      Place(name: 'Col du Lautaret', point: LatLng(45.035, 6.405)),
      Place(
        name: 'Chamonix-Mont-Blanc',
        point: LatLng(45.923, 6.869),
        region: 'Auvergne-Rhône-Alpes',
        country: 'France',
        elevation: 1035,
      ),
    ];
    tester.view.physicalSize = const Size(412 * 2, 420 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Scaffold(
            backgroundColor: const Color(0xFF7A8A70),
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: PlaceSearchBar(place: null, onSelected: (_) {}),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Lieux favoris'));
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
