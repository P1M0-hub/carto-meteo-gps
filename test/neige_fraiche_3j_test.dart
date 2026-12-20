import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Neige fraîche : cumul des 72 dernières heures', () {
    final now = DateTime(2026, 12, 20, 12);
    final t0 = now.subtract(const Duration(hours: 72)); // past_days
    const n = 72 + 48;
    final times = [
      for (var i = 0; i < n; i++)
        t0.add(Duration(hours: i)).toIso8601String().substring(0, 16),
    ];
    final j = <String, dynamic>{
      'hourly': {
        'time': times,
        'temperature_2m': [for (var i = 0; i < n; i++) -2.0],
        // 1 cm par heure passée, 5 cm par heure à venir (non comptés).
        'snowfall': [for (var i = 0; i < n; i++) i <= 72 ? 1.0 : 5.0],
      },
    };
    final w = parsePointWeather(j, weatherModels.first, now: now);
    // Heures dans ]now - 72 h ; now] : 72 heures à 1 cm.
    expect(w.freshSnow3d, 72);
    // Les heures passées ne sont pas dans le météogramme.
    expect(w.hours.first.time, now.subtract(const Duration(hours: 1)));

    // Sans heures passées (ancien cache) : inconnu.
    final j2 = <String, dynamic>{
      'hourly': {
        'time': times.sublist(72),
        'temperature_2m': [for (var i = 72; i < n; i++) -2.0],
        'snowfall': [for (var i = 72; i < n; i++) 0.0],
      },
    };
    final w2 = parsePointWeather(j2, weatherModels.first, now: now);
    expect(w2.freshSnow3d.isNaN, isTrue);

    // Chaîne de modèles : premier modèle qui donne le cumul.
    final m = mergeChain(weatherModels.first, [
      w2,
      w,
    ]);
    expect(m.freshSnow3d, 72);
  });
}
