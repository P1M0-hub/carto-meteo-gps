import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/layers.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/tile_tints.dart';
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
    // Routes : couleur gardée, puis ce qui leur ressemble.
    ((246, 231, 98), (246, 231, 98)),
    ((241, 150, 42), (241, 150, 42)),
    ((215, 201, 86), (215, 201, 86)),
    ((229, 199, 138), (181, 205, 213)),
    ((209, 181, 109), (163, 193, 202)),
  ];

  test('couleurs d\'hiver', () {
    for (final ((r, g, b), winter) in colors) {
      expect(winterColor(r, g, b), winter, reason: '$r $g $b');
    }
    final rgba = Uint8List.fromList([
      for (final ((r, g, b), _) in colors) ...[r, g, b, 255],
      9, 9, 9, 0, // transparent : inchangé
    ]);
    recolor(rgba, TileTint.winter, width: colors.length + 1);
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
    // Routes vues de loin.
    expect(winterColor(249, 248, 79, far: true), (249, 248, 79));
    expect(winterColor(249, 177, 77, far: true), (249, 177, 77));
    // Témoins de la référence (hiver_v4.py).
    expect(winterColor(200, 120, 60, far: true), (249, 252, 254));
    expect(winterColor(174, 204, 96, far: true), (223, 239, 243));
    expect(winterColor(232, 222, 160, far: true), (242, 249, 247));
    expect(winterColor(170, 60, 20, far: true), (227, 241, 249));
  });

  testWidgets('tuile entière : routes et noms comme la référence', (t) async {
    await t.runAsync(() async {
      Future<(Uint8List, int)> read(String name) async {
        final codec = await ui.instantiateImageCodec(
          File('test/fixtures/$name').readAsBytesSync(),
        );
        final image = (await codec.getNextFrame()).image;
        final data = (await image.toByteData())!;
        return (Uint8List.sublistView(data), image.width);
      }

      final (tile, width) = await read('hiver_entree.png');
      final (wanted, _) = await read('hiver_sortie.png');
      final source = Uint8List.fromList(tile);
      recolor(tile, TileTint.winter, width: width);
      // Arrondis : deux niveaux d'écart au plus.
      var worst = 0;
      for (var i = 0; i < tile.length; i++) {
        worst = math.max(worst, (tile[i] - wanted[i]).abs());
      }
      expect(worst, lessThanOrEqualTo(2));
      final clock = Stopwatch()..start();
      for (var i = 0; i < 50; i++) {
        recolor(Uint8List.fromList(source), TileTint.winter, width: width);
      }
      debugPrint('Recolorer une tuile : ${clock.elapsedMilliseconds / 50} ms');
    });
  });

  test('adouci : terre pâle, mer gardée', () {
    // Témoins : adoucir-opentopo.py, la méthode de l'image choisie.
    expect(softColor(255, 255, 255), (251, 251, 251));
    expect(softColor(174, 204, 96), (210, 217, 190));
    expect(softColor(115, 205, 222), (125, 206, 221));
    expect(softColor(0, 0, 0), (66, 66, 66));
    // De loin, une montagne brune reste claire.
    expect(softColor(170, 60, 20, far: true).$1, greaterThan(190));
  });

  test('couleurs du mode : OpenTopoMap seulement', () {
    for (final l in allBaseLayers) {
      for (final m in SpotMode.values) {
        final tint = switch (m) {
          SpotMode.neige => TileTint.winter,
          SpotMode.vent => TileTint.soft,
          SpotMode.simple => null,
        };
        expect(tintOf(l, m), l.id == 'opentopomap' ? tint : null);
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
        TintedImage(
          MemoryImage(png!.buffer.asUint8List()),
          tint: TileTint.winter,
        ),
      );
      final px = (await image.toByteData())!.buffer.asUint8List();
      expect(px.sublist(0, 4), [172, 211, 200, 255]);

      // Tuile sortie de l'écran pendant qu'elle se prépare : sans erreur.
      final l = ImageStreamListener((_, _) => fail('tuile abandonnée'));
      imageCache.clear();
      TintedImage(
          MemoryImage(png.buffer.asUint8List()),
          tint: TileTint.winter,
        ).resolve(ImageConfiguration.empty)
        ..addListener(l)
        ..removeListener(l);
      imageCache.clear();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      final bad = TintedImage(MemoryImage(Uint8List(3)), tint: TileTint.winter);
      await expectLater(show(bad), throwsA(anything));
      await Future<void>.delayed(Duration.zero);
      expect(imageCache.containsKey(bad), isFalse);
    });
  });
}
