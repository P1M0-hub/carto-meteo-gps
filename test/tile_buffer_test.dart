import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/tile_buffer.dart';
import 'package:carto_meteo_gps/src/tile_tints.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mémoire tampon des cartes OpenTopoMap.
void main() {
  final now = DateTime(2027, 1, 2);
  KeptTile tile(int uses, int daysAgo) {
    final t = now.subtract(Duration(days: daysAgo));
    return KeptTile(100, uses, t, t);
  }

  test('place prise : les moins consultées partent d\'abord', () {
    final tiles = {
      'souvent': tile(8, 30), // vaut 4
      'hier': tile(1, 1),
      'vieille': tile(1, 60), // vaut 0,25
      'autrefois': tile(4, 90), // vaut 0,5
    };
    expect(tilesToDrop(tiles, 400, now), isEmpty);
    expect(tilesToDrop(tiles, 399, now), ['vieille']);
    expect(tilesToDrop(tiles, 250, now), ['vieille', 'autrefois']);
  });

  test('un aller-retour sur la carte ne compte qu\'une fois', () {
    final t = tile(1, 1)..use(now);
    t.use(now.add(const Duration(minutes: 5)));
    expect(t.uses, 2);
  });

  // Aussi les images encore écoutées : tout doit être relu.
  void forgetImages() => imageCache
    ..clear()
    ..clearLiveImages();

  group('sur l\'appareil', () {
    late Directory dir;
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      dir = Directory.systemTemp.createTempSync('tampon');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => dir.path,
          );
      TileBuffer.restart();
      forgetImages();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('retrouvée au lancement suivant ; limite respectée', () async {
      await TileBuffer.instance.write('a', Uint8List(600 * 1000));
      await TileBuffer.instance.flush();
      TileBuffer.restart();
      final b = TileBuffer.instance;
      expect((await b.read('a'))!.length, 600 * 1000);
      expect(await b.read('b'), isNull);
      await b.setLimit(1);
      await b.write('b', Uint8List(600 * 1000));
      expect(await b.size(), 600 * 1000);
      expect(
        dir
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.lengthSync() == 600 * 1000),
        hasLength(1),
      );
      await b.clear();
      expect(await b.size(), 0);
    });

    testWidgets('la tuile recolorée se réaffiche sans réseau', (t) async {
      await t.runAsync(() async {
        final png = File('test/fixtures/hiver_entree.png').readAsBytesSync();
        var asked = 0;
        KeptTileImage image({Future<Uint8List> Function()? from}) =>
            KeptTileImage(
              name: 'hiver1_13_1_1',
              tint: TileTint.winter,
              download:
                  from ??
                  () async {
                    asked++;
                    return png;
                  },
            );
        Future<Uint8List> pixels(ImageProvider p) async {
          final done = Completer<ui.Image>();
          p
              .resolve(ImageConfiguration.empty)
              .addListener(
                ImageStreamListener(
                  (i, _) => done.complete(i.image),
                  onError: done.completeError,
                ),
              );
          final data = await (await done.future).toByteData();
          return data!.buffer.asUint8List();
        }

        final first = await pixels(image());
        for (var i = 0; i < 100 && await TileBuffer.instance.size() == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await TileBuffer.instance.flush();
        TileBuffer.restart(); // l'app est relancée
        forgetImages();
        expect(await pixels(image()), first);
        expect(asked, 1);

        // Jamais vue et pas de réseau : erreur, puis nouvel essai possible.
        await TileBuffer.instance.clear();
        forgetImages();
        final bad = image(from: () async => throw const SocketException('x'));
        await expectLater(pixels(bad), throwsA(anything));
        await Future<void>.delayed(Duration.zero);
        expect(imageCache.containsKey(bad), isFalse);
      });
    });
  });
}
