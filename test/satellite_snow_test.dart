import 'dart:io';
import 'dart:typed_data';

import 'package:carto_meteo_gps/src/satellite_snow.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('coordonnées UTM', () {
    // Sur le méridien central, à l'équateur puis à 45° N.
    expect(toUtm(0, 9, 32).$1, closeTo(500000, 0.01));
    expect(toUtm(0, 9, 32).$2, closeTo(0, 0.01));
    expect(toUtm(45, 9, 32).$2, closeTo(4982950.40, 0.5));
    // Coin nord-ouest de l'image 32TLR, donné par sa fiche.
    final (e, n) = toUtm(46.0243447, 6.4159482, 32);
    expect(e, closeTo(300000, 2));
    expect(n, closeTo(5100000, 2));
  });

  test('carrés des images', () {
    expect(squaresAt(45.9, 6.87).first.path, '32/T/LR');
    expect(squaresAt(48.3, 9.0).first.path.substring(0, 4), '32/U');
    // Grenoble : zone 31, près de la limite avec la zone 32.
    expect(squaresAt(45.19, 5.72).map((s) => s.path), contains('31/T/GL'));
  });

  test('liste des passages', () {
    final l = parseScenes(
      '<Prefix>sentinel-s2-l2a-cogs/32/T/LR/2026/12/</Prefix>'
      '<Prefix>sentinel-s2-l2a-cogs/32/T/LR/2026/12/S2C_32TLR_20261219_0_L2A/'
      '</Prefix>',
    );
    expect(l.single.day, DateTime(2026, 12, 19));
    expect(l.single.path, endsWith('S2C_32TLR_20261219_0_L2A/'));
  });

  test('neige, sol nu, nuage', () {
    expect(sclPixel(11), SnowPixel.snow);
    expect(sclPixel(5), SnowPixel.bare);
    expect(sclPixel(9), SnowPixel.unknown);
    // Face nord enneigée, forêt à l'ombre, lac, ombre trop noire.
    expect(ndsiPixel(2, 2263, 89), SnowPixel.snow);
    expect(ndsiPixel(2, 350, 1300), SnowPixel.bare);
    expect(ndsiPixel(6, 400, 20), SnowPixel.water);
    expect(ndsiPixel(2, 20, 10), SnowPixel.unknown);
  });

  test('tuile compressée avec prédicteur', () {
    // 2 x 2 pixels : 10, 12 puis 5, 4 (différences 10, 2 / 5, -1).
    final data = Uint8List.fromList(zlib.encode([10, 2, 5, 255]));
    expect(decodeCogTile(data, 2, 1, true), [10, 12, 5, 4]);
  });

  test('Sentinel-2 en direct (réseau)', () async {
    // Massif du Mont-Blanc, zoom 11.
    final t = (await composeSatelliteTile(11, 1063, 729))!;
    final n = List.filled(SnowPixel.values.length, 0);
    for (final p in t.pixels) {
      n[p]++;
    }
    // ignore: avoid_print
    print('${t.oldest} → ${t.newest} ; $n');
    expect(n[SnowPixel.snow.index], greaterThan(0));
  }, skip: Platform.environment.containsKey('CI') ? 'réseau' : null);
}
