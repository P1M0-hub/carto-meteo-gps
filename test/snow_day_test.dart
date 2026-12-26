import 'package:carto_meteo_gps/src/snow_day.dart';
import 'package:carto_meteo_gps/src/snow_type.dart';
import 'package:flutter_test/flutter_test.dart';

/// 9 jours de printemps : surface à 0 °C de 11 h à 16 h, -6 °C sinon.
Map<String, dynamic> _json() {
  const n = 9 * 24;
  bool thaw(int i) => i % 24 >= 11 && i % 24 <= 16;
  return {
    'hourly': {
      'time': [
        for (var i = 0; i < n; i++)
          DateTime(2027, 3, 13, i).toIso8601String().substring(0, 16),
      ],
      'surface_temperature': [for (var i = 0; i < n; i++) thaw(i) ? 0.0 : -6.0],
      'temperature_2m': [for (var i = 0; i < n; i++) thaw(i) ? 4.0 : -4.0],
    },
  };
}

SnowTypeForecast? _at(int hour) =>
    parseSnowForecast(_json(), now: DateTime(2027, 3, 20, hour, 20));

void main() {
  test('printemps : béton puis moquette puis soupe', () {
    final f = _at(7)!;
    expect(f.now, SnowType.beton);
    expect(f.summary, 'Béton puis moquette puis soupe');
    expect(
      describeSnowDay(f.today, times: true),
      'Béton, puis moquette vers 11 h, puis soupe vers 13 h',
    );
    expect(describeSnowDay(f.tomorrow), f.summary);
  });

  test('la case suit l\'heure', () {
    expect(_at(11)!.summary, 'Moquette puis soupe');
    expect(_at(14)!.summary, 'Soupe');
    // Le soir : seul le type actuel compte, le lendemain reste donné.
    final f = _at(22)!;
    expect(f.today, isEmpty);
    expect(f.summary, f.now.label);
    expect(f.tomorrow, isNotEmpty);
  });

  test('trois types au plus dans la case', () {
    const f = SnowTypeForecast(
      now: SnowType.beton,
      today: [
        SnowSpan(SnowType.beton, 8, 10),
        SnowSpan(SnowType.moquette, 10, 12),
        SnowSpan(SnowType.soupe, 12, 15),
        SnowSpan(SnowType.croute, 15, 17),
      ],
    );
    expect(f.summary, 'Béton puis moquette puis soupe');
    expect(
      describeSnowDay(f.today, times: true),
      endsWith('puis croûte vers 15 h'),
    );
  });

  test('la poudre ne baisse pas de niveau quand une chute vieillit', () {
    // 12 cm il y a 3 jours à 11 h, puis 12 cm hier.
    final hours = [
      for (var i = 0; i < 9 * 24; i++)
        SnowHour(
          time: DateTime(2027, 1, 10, i),
          surface: -10,
          temperature: -9,
          snowfall: i == 4 * 24 + 11 || i == 6 * 24 + 12 ? 12 : 0,
        ),
    ];
    final day = snowDay(hours, DateTime(2027, 1, 17));
    expect(describeSnowDay(day), 'Super powder');
  });

  test('données absentes : null', () {
    expect(parseSnowForecast(const {}), isNull);
  });
}
