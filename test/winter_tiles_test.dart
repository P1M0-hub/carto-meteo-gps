import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/layers.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/winter_tiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Couleurs témoins du réglage choisi par François (1er janvier 2027).
  const colors = [
    ((255, 255, 255), (255, 255, 255)),
    ((250, 238, 228), (249, 252, 254)),
    ((165, 152, 146), (146, 191, 221)),
    ((120, 108, 102), (93, 138, 172)),
    ((0, 0, 0), (0, 0, 0)),
    ((174, 204, 96), (172, 211, 200)),
    ((120, 150, 60), (123, 174, 167)),
    ((232, 222, 160), (199, 227, 218)),
    ((200, 120, 60), (113, 138, 158)),
    ((115, 205, 222), (115, 205, 222)),
    ((20, 40, 230), (20, 40, 230)),
    ((190, 90, 220), (190, 90, 220)),
  ];

  test('couleurs d\'hiver', () {
    for (final ((r, g, b), winter) in colors) {
      expect(winterColor(r, g, b), winter, reason: '$r $g $b');
    }
    final rgba = Uint8List.fromList([
      for (final ((r, g, b), _) in colors) ...[r, g, b, 255],
      9, 9, 9, 0, // transparent : inchangé
    ]);
    recolorWinter(rgba);
    expect(rgba, [
      for (final (_, (r, g, b)) in colors) ...[r, g, b, 255],
      9, 9, 9, 0, //
    ]);
  });

  test('vu de loin, les montagnes brunes sont enneigées', () {
    const brown = (170, 60, 20); // vers 2 500 m, au soleil
    expect(winterColor(brown.$1, brown.$2, brown.$3).$1, lessThan(100));
    expect(
      winterColor(brown.$1, brown.$2, brown.$3, far: true).$1,
      greaterThan(190),
    );
    expect(winterColor(0, 0, 0, far: true), (0, 0, 0));
  });

  test('OpenTopoMap en Spot Neige seulement', () {
    for (final l in allBaseLayers) {
      for (final m in SpotMode.values) {
        expect(winterBase(l, m), l.id == 'opentopomap' && m == SpotMode.neige);
      }
    }
  });

  testWidgets('tuile recolorée à l\'affichage, erreur oubliée', (t) async {
    await t.runAsync(() async {
      final r = ui.PictureRecorder();
      Canvas(r).drawColor(const Color(0xFFAECC60), BlendMode.src); // pré
      final tile = await r.endRecording().toImage(4, 4);
      final png = await tile.toByteData(format: ui.ImageByteFormat.png);
      Future<ui.Image> show(ImageProvider p) {
        final done = Completer<ui.Image>();
        p
            .resolve(ImageConfiguration.empty)
            .addListener(
              ImageStreamListener(
                (i, _) => done.complete(i.image),
                onError: done.completeError,
              ),
            );
        return done.future;
      }

      final image = await show(
        WinterImage(MemoryImage(png!.buffer.asUint8List())),
      );
      final px = (await image.toByteData())!.buffer.asUint8List();
      expect(px.sublist(0, 4), [172, 211, 200, 255]);

      // Tuile sortie de l'écran pendant qu'elle se prépare : sans erreur.
      final l = ImageStreamListener((_, _) => fail('tuile abandonnée'));
      imageCache.clear();
      WinterImage(MemoryImage(png.buffer.asUint8List()))
          .resolve(ImageConfiguration.empty)
        ..addListener(l)
        ..removeListener(l);
      imageCache.clear();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final bad = WinterImage(MemoryImage(Uint8List(3)));
      await expectLater(show(bad), throwsA(anything));
      await Future<void>.delayed(Duration.zero);
      expect(imageCache.containsKey(bad), isFalse);
    });
  });
}
