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

  test('tuile gardée sur le téléphone', () {
    const n = 256 * 256;
    final day = DateTime(2026, 12, 19);
    final number = DateTime.utc(
      2026,
      12,
      19,
    ).difference(DateTime.utc(2015)).inDays;
    final pixels = Uint8List(n), days = Uint16List(n);
    pixels[0] = SnowPixel.snow.index;
    days[0] = number;
    pixels[1] = SnowPixel.bare.index;
    days[1] = number - 20;
    final data = SatelliteTile(pixels, days, {'a', 'b'}).encode();
    expect(data.length, lessThan(2000));

    final t = SatelliteTile.decode(data, now: day)!;
    expect(t.pixels, pixels);
    expect(t.days, days);
    expect(t.seen, {'a', 'b'});
    expect(t.newest, day);
    expect(t.oldest, DateTime(2026, 11, 29));

    // Quinze jours après, l'image la plus ancienne est périmée, puis tout.
    final later = SatelliteTile.decode(data, now: DateTime(2027, 1, 3))!;
    expect(later.pixels.take(2), [SnowPixel.snow.index, 0]);
    expect(later.oldest, day);
    expect(SatelliteTile.decode(data, now: DateTime(2027, 2, 1)), isNull);
    expect(SatelliteTile.decode(Uint8List(10)), isNull);
  });

  test('seuls les nouveaux passages sont lus', () {
    final a = SatelliteScene('a', DateTime(2026, 12, 14));
    final b = SatelliteScene('b', DateTime(2026, 12, 19));
    final c = SatelliteScene('c', DateTime(2026, 12, 21));
    expect(newScenes([c, b, a], {}), [c, b, a]);
    expect(newScenes([c, b, a], {'b'}), [c]);
    expect(newScenes([c, b, a], {'a', 'b', 'c'}), isEmpty);
    // Tous les passages connus sont périmés : on repart de zéro.
    expect(newScenes([c, b], {'z'}), [c, b]);
  });

  test('carte simplifiée : ombres estimées, nuages laissés vides', () {
    const w = 256;
    final out = Uint8List(w * w), days = Uint16List(w * w);
    final shadeDay = Uint16List(w * w);
    int at(int x, int y) => y * w + x;
    // À gauche neige, à droite sol nu, 4 colonnes d'ombre entre les deux.
    for (var y = 0; y < 20; y++) {
      for (var x = 0; x < 20; x++) {
        out[at(x, y)] = (x < 10 ? SnowPixel.snow : SnowPixel.bare).index;
      }
      for (var x = 8; x < 12; x++) {
        out[at(x, y)] = 0;
        shadeDay[at(x, y)] = 4000;
      }
    }
    // Trou de nuage, puis ombre loin de tout pixel connu.
    out[at(3, 3)] = 0;
    shadeDay[at(200, 200)] = 4000;
    fillShade(out, days, shadeDay);
    expect(out[at(8, 10)], SnowPixel.snow.index);
    expect(out[at(11, 10)], SnowPixel.bare.index);
    expect(days[at(8, 10)], 4000);
    expect(out[at(3, 3)], SnowPixel.unknown.index);
    expect(out[at(200, 200)], SnowPixel.unknown.index);
  });

  test('Sentinel-2 en direct, carte simplifiée (réseau)', () async {
    final t = (await composeSatelliteTile(9, 265, 182))!;
    final n = List.filled(SnowPixel.values.length, 0);
    for (final p in t.pixels) {
      n[p]++;
    }
    // ignore: avoid_print
    print('${t.oldest} → ${t.newest} ; $n');
    expect(n[SnowPixel.snow.index], greaterThan(0));
    expect(n[SnowPixel.unknown.index], lessThan(256 * 256 ~/ 4));
    final kept = SatelliteTile.decode(t.encode())!;
    expect(await composeSatelliteTile(9, 265, 182, base: kept), same(kept));
  }, skip: Platform.environment.containsKey('CI') ? 'réseau' : null);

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
    // Relue sans nouveau passage, la tuile ne change pas.
    final kept = SatelliteTile.decode(t.encode())!;
    expect(await composeSatelliteTile(11, 1063, 729, base: kept), same(kept));
    // Mise à jour avec les derniers passages seulement.
    final last = t.newest!;
    final before = SatelliteTile(kept.pixels, kept.days, {
      for (final p in kept.seen)
        if (!parseScenes('<Prefix>$p</Prefix>').single.day
            .isAtSameMomentAs(last))
          p,
    });
    final updated = (await composeSatelliteTile(11, 1063, 729, base: before))!;
    expect(updated.newest, last);
    expect(updated.seen, t.seen);
  }, skip: Platform.environment.containsKey('CI') ? 'réseau' : null);
}
