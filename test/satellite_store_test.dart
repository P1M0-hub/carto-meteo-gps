import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/satellite_snow.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

/// Images successives d'une tuile, jusqu'à la fin du chargement.
Future<List<ui.Image>> _show(int z, int x, int y) async {
  final images = <ui.Image>[];
  final never = Completer<void>();
  SatelliteSnowTileProvider()
      .getImageWithCancelLoadingSupport(
        TileCoordinates(x, y, z),
        TileLayer(),
        never.future,
      )
      .resolve(ImageConfiguration.empty)
      .addListener(ImageStreamListener((i, _) => images.add(i.image)));
  do {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  } while (satelliteStatus.loading);
  await Future<void>.delayed(const Duration(milliseconds: 200));
  return images;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('neige');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
  });
  tearDown(() => dir.delete(recursive: true));

  test('sans réseau, la carte gardée s\'affiche', () async {
    // Les tests Flutter refusent toute requête, comme un téléphone sans réseau.
    const n = 256 * 256;
    final today = DateTime.now();
    final day = DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(2015)).inDays;
    final tile = SatelliteTile(
      Uint8List(n)..fillRange(0, n, SnowPixel.snow.index),
      Uint16List(n)..fillRange(0, n, day),
      {'passage'},
    );
    await Directory('${dir.path}/enneigement').create();
    await File('${dir.path}/enneigement/12_2126_1458')
        .writeAsBytes(tile.encode());

    final kept = await _show(12, 2126, 1458);
    expect(satelliteStatus.failed, isFalse);
    final rgba = (await kept.single.toByteData())!;
    expect(
      rgba.getUint32(0),
      satelliteSnowColor.toARGB32() << 8 & 0xFFFFFFFF | 0xFF,
    );

    // Zone jamais vue : rien à montrer, et le bandeau le dit.
    final unseen = await _show(12, 2127, 1458);
    expect((await unseen.single.toByteData())!.getUint32(0), 0);
    expect(satelliteStatus.failed, isTrue);
  });
}
