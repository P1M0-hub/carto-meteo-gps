import 'dart:math' as math;

import 'weather.dart';

/// Alerte vent de Spot : vent moyen (pas les rafales) de plus de 25 nœuds,
/// environ 46 km/h. Même seuil dans la page 3D (STRONG_WIND_KT).
const strongWindKt = 25;
const kmhPerKnot = 1.852;
const strongWindText = 'Attention vent fort';

bool isStrongWind(double kmh) => !kmh.isNaN && kmh / kmhPerKnot > strongWindKt;

/// Heures qui se suivent avec un vent fort : indices de la première et de la
/// dernière, et plus fort vent moyen (nœuds).
typedef StrongWind = ({int from, int to, double kt});

List<StrongWind> strongWinds(List<HourlyWeather> hours) {
  final out = <StrongWind>[];
  for (final (i, w) in hours.indexed) {
    if (!isStrongWind(w.windSpeed)) continue;
    final kt = w.windSpeed / kmhPerKnot;
    final last = out.lastOrNull;
    if (last != null && last.to == i - 1) {
      out.last = (from: last.from, to: i, kt: math.max(last.kt, kt));
    } else {
      out.add((from: i, to: i, kt: kt));
    }
  }
  return out;
}
