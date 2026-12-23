import 'package:carto_meteo_gps/src/tutorial.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tuto retiré : jamais lancé au démarrage', () {
    tutorialAutoPlays.value = 0;
    expect(tutorialAvailable, isFalse);
    expect(tutorialAutoEnabled, isFalse);
  });
}
