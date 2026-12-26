import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:carto_meteo_gps/src/snow_type.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2027, 3, 20, 8);

/// 7 jours d'heures finissant à [_now] ; [f] reçoit l'ancienneté en heures.
SnowType? _type(SnowHour Function(DateTime t, int ago) f) => snowTypeAt([
  for (var a = 167; a >= 0; a--) f(_now.subtract(Duration(hours: a)), a),
], now: _now);

void main() {
  test('mêmes noms que dans la saisie des sorties', () {
    for (final t in SnowType.values) {
      expect(sortieNeiges, contains(t.label));
    }
  });

  test('poudreuse : 10 cm restés froids, sans vent', () {
    SnowHour h(DateTime t, int a, double wind) => SnowHour(
      time: t,
      surface: -8,
      snowfall: a >= 24 && a < 36 ? 1 : 0,
      wind: wind,
    );
    expect(_type((t, a) => h(t, a, 10)), SnowType.poudreuse);
    // Soufflée par le vent : tassée.
    expect(_type((t, a) => h(t, a, 40)), SnowType.tassee);
  });

  test('printemps : béton le matin, puis moquette, puis soupe', () {
    // Dégel de 11 h à 17 h chaque jour, regel la nuit.
    SnowType? at(int hour) {
      final now = DateTime(2027, 3, 20, hour);
      return snowTypeAt([
        for (var a = 167; a >= 0; a--)
          () {
            final t = now.subtract(Duration(hours: a));
            final thaw = t.hour >= 11 && t.hour <= 17;
            return SnowHour(time: t, surface: thaw ? 0 : -6, temperature: 1);
          }(),
      ], now: now);
    }

    expect(at(8), SnowType.beton);
    expect(at(11), SnowType.moquette);
    expect(at(12), SnowType.moquette);
    expect(at(13), SnowType.soupe);
    // Le soir, seule la surface a regelé.
    expect(at(19), SnowType.croute);
  });

  test('croûte : dégel court puis regel', () {
    expect(
      _type((t, a) => SnowHour(time: t, surface: a >= 18 && a < 22 ? 0 : -6)),
      SnowType.croute,
    );
  });

  test('pluie : soupe, puis béton après regel', () {
    SnowHour h(DateTime t, bool wet, bool cold) => SnowHour(
      time: t,
      surface: cold ? -5 : -1,
      temperature: cold ? -4 : 2,
      rain: wet ? 1 : 0,
    );
    expect(_type((t, a) => h(t, a < 6, a >= 6)), SnowType.soupe);
    expect(
      _type((t, a) => h(t, a >= 12 && a < 18, a < 12 || a >= 18)),
      SnowType.beton,
    );
  });

  test('tassée : froid sans dégel, moins de 10 cm de fraîche', () {
    SnowType? cold(double cm) => _type(
      (t, a) => SnowHour(time: t, surface: -8, snowfall: a < 9 ? cm / 9 : 0),
    );
    expect(cold(0), SnowType.tassee);
    expect(cold(7), SnowType.tassee);
    expect(cold(12), SnowType.poudreuse);
  });

  test('moins de 10 cm sur du béton : toujours du béton', () {
    expect(
      _type(
        (t, a) => SnowHour(
          time: t,
          surface: a >= 30 && a < 60 ? 0 : -6,
          snowfall: a < 6 ? 1 : 0,
        ),
      ),
      SnowType.beton,
    );
  });

  test('début et fin de dégel : le type d\'avant est gardé', () {
    SnowType? at(double Function(int ago) surface) =>
        _type((t, a) => SnowHour(time: t, surface: surface(a)));
    // Une heure à 0 °C sur une neige froide.
    expect(at((a) => a < 1 ? 0 : -8), SnowType.tassee);
    // Juste après 10 h de dégel, surface encore à -1 °C, puis regelée.
    expect(at((a) => a >= 1 && a < 11 ? 0 : (a < 1 ? -1 : -8)), SnowType.soupe);
    expect(
      at((a) => a >= 1 && a < 11 ? 0 : (a < 1 ? -4 : -8)),
      SnowType.croute,
    );
  });

  test('données manquantes : null', () {
    expect(snowTypeAt(const [], now: _now), isNull);
    expect(snowTypeAt(parseSnowHours(const {}), now: _now), isNull);
    // Surface inconnue, ou 2 jours d'historique seulement.
    expect(_type((t, a) => SnowHour(time: t, surface: double.nan)), isNull);
    expect(
      _type((t, a) => SnowHour(time: t, surface: a < 48 ? -5 : double.nan)),
      isNull,
    );
  });
}
