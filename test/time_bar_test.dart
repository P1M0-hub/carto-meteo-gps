import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('barre du temps : le radar occupe 25 %', () {
    const n = 84, radar = 12;
    expect(timePosition(0, n, radar), 0);
    expect(timePosition(radar - 1, n, radar), 0.25);
    expect(timePosition(n - 1, n, radar), 1);
    for (var i = 0; i < n; i++) {
      expect(timeIndexAt(timePosition(i, n, radar), n, radar), i);
    }
  });

  test('barre du temps : régulière sans radar, ou avec le radar seul', () {
    expect(timePosition(5, 11, 0), 0.5);
    expect(timePosition(5, 11, 11), 0.5);
    expect(timePosition(0, 1, 1), 0);
  });

  testWidgets('gaucher : logo à gauche, réglage gardé', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const size = Size(412, 892);
    final right = handLayout(size).dot;
    await setLeftHanded(true);
    final left = handLayout(size).dot;
    expect(left.left, closeTo(412 - right.right, 1e-6));
    expect(left.top, right.top);
    leftHanded.value = false;
    await loadSettings();
    expect(leftHanded.value, isTrue);
    await setLeftHanded(false);
  });
}
