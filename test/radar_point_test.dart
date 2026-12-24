import 'package:carto_meteo_gps/src/radar_point.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 23, 10);
  RadarSample f(int min, double v, {bool e = false}) =>
      RadarSample(t0.add(Duration(minutes: min)), [v], estimate: e);

  test('cumul horaire : moyenne des images de ]H-1h, H]', () {
    final s = [f(0, 9), f(15, 1), f(30, 2), f(45, 3), f(60, 2)];
    final r = radarHourAt(s, 0, t0.add(const Duration(hours: 1)))!;
    expect(r.mm, 2); // 1, 2, 3, 2 ; l'image de 10 h appartient à l'heure d'avant
    expect(r.estimate, isFalse);
  });

  test('heure estimée dès qu\'une image est prolongée', () {
    final s = [f(15, 1), f(30, 1), f(45, 4, e: true), f(60, 4, e: true)];
    final r = radarHourAt(s, 0, t0.add(const Duration(hours: 1)))!;
    expect(r.mm, 2.5);
    expect(r.estimate, isTrue);
  });

  test('moins de 2 images valides : la prévision reste', () {
    final s = [f(45, 1), f(60, double.nan)];
    expect(radarHourAt(s, 0, t0.add(const Duration(hours: 1))), isNull);
  });
}
