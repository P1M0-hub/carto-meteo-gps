import 'dart:io';

import 'package:carto_meteo_gps/src/italy_slopes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('paliers de pente', () {
    expect(slopeColor(10), isNull);
    expect(slopeColor(-9999), isNull);
    expect(slopeColor(32), 0xFFF2E50A);
    expect(slopeColor(37), 0xFFF39419);
    expect(slopeColor(42), 0xFFE4003A);
    expect(slopeColor(60), 0xFFC889BB);
  });

  test('emprise d\'une tuile', () {
    final (minx, miny, maxx, maxy) = tileBbox3857(0, 0, 0);
    expect(minx, closeTo(-20037508.34, 0.01));
    expect(maxy, closeTo(20037508.34, 0.01));
    expect(maxx - minx, closeTo(maxy - miny, 1e-6));
  });

  // Fichier réel du WCS de l'INGV, si présent (TIFF_SAMPLE=chemin).
  final sample = Platform.environment['TIFF_SAMPLE'];
  test('lecture d\'un TIFF du WCS', () {
    final v = parseFloatTiff(File(sample!).readAsBytesSync())!;
    expect(v.length, 256 * 256);
    final ok = v.where((x) => x > -1).toList();
    expect(ok, isNotEmpty);
    // ignore: avoid_print
    print(
      'min ${ok.reduce((a, b) => a < b ? a : b)} '
      'max ${ok.reduce((a, b) => a > b ? a : b)}',
    );
  }, skip: sample == null);
}
