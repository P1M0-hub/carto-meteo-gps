import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'om_cache.dart';

/// Type de neige probable en un point, d'après la météo des 7 derniers
/// jours. Mêmes noms que dans la saisie des sorties (`sortieNeiges`) ;
/// « Damé » et « Trafolée » dépendent des dameuses et des skieurs : la météo
/// ne permet pas de les reconnaître.
///
/// - Poudreuse : neige récente restée froide et peu ventée.
/// - Croûte : fine couche regelée, après un dégel court ou un regel récent.
/// - Béton : neige transformée, regelée en profondeur.
/// - Moquette : béton qui commence à dégeler.
/// - Soupe : neige molle et humide.
enum SnowType {
  poudreuse('Poudreuse'),
  soupe('Soupe'),
  croute('Croûte'),
  beton('Béton'),
  moquette('Moquette');

  const SnowType(this.label);
  final String label;
}

/// Une heure de météo utile au type de neige.
class SnowHour {
  const SnowHour({
    required this.time,
    required this.surface,
    this.temperature = double.nan,
    this.snowfall = 0,
    this.rain = 0,
    this.wind = double.nan,
  });
  final DateTime time;

  /// Température de la surface et de l'air à 2 m (°C).
  final double surface;
  final double temperature;

  /// Neige fraîche (cm) et pluie (mm) de l'heure.
  final double snowfall;
  final double rain;

  /// Vent moyen (km/h).
  final double wind;

  /// Surface en dégel : à 0 °C, ou mouillée par la pluie.
  bool get thaw => surface >= -0.5 || (rain >= 0.2 && temperature > 0);
}

/// Jours passés pris en compte.
const snowTypeDays = 7;

/// Heures de dégel, ou pluie (mm), à partir desquelles la neige est
/// considérée comme transformée en profondeur.
const snowTransformedHours = 12;
const snowTransformedRain = 5.0;

/// Type de neige à l'heure [now], ou null si aucun signal n'est net.
/// [hours] : heures successives, de la plus ancienne à la plus récente.
SnowType? snowTypeAt(List<SnowHour> hours, {DateTime? now}) {
  final t0 = now ?? DateTime.now();
  final from = t0.subtract(const Duration(days: snowTypeDays));
  final past = [
    for (final x in hours)
      if (!x.time.isAfter(t0) && x.time.isAfter(from) && !x.surface.isNaN) x,
  ];
  // Moins de 3 jours connus, ou dernière heure trop ancienne.
  if (past.length < 72 || t0.difference(past.last.time).inHours >= 2) {
    return null;
  }
  final cur = past.last;
  final lastThaw = past.lastIndexWhere((x) => x.thaw);
  final thawHours = past.where((x) => x.thaw).length;
  final rain = past.fold(0.0, (a, x) => a + x.rain);
  final transformed =
      thawHours >= snowTransformedHours || rain >= snowTransformedRain;

  if (!cur.thaw) {
    // Neige tombée depuis le dernier dégel, sur 3 jours au plus.
    final dry = past.sublist(math.max(lastThaw + 1, past.length - 72));
    final fresh = dry.fold(0.0, (a, x) => a + x.snowfall);
    if (fresh >= 10) {
      final first = dry.indexWhere((x) => x.snowfall >= 0.2);
      final windy = first >= 0 && dry.skip(first).any((x) => x.wind >= 30);
      return cur.surface < -1 && !windy ? SnowType.poudreuse : null;
    }
    // Trop de neige fraîche pour sentir la couche regelée, pas assez pour
    // parler de poudreuse.
    if (fresh >= 5) return null;
    if (lastThaw < 0 || cur.surface > -2) return null;
    // Regel récent : seule la surface a durci.
    final frozen = past.length - 1 - lastThaw;
    return transformed && frozen >= 4 ? SnowType.beton : SnowType.croute;
  }

  // Dégel en cours : depuis combien d'heures, et après quel regel ?
  var i = past.length - 1;
  var run = 0;
  while (i >= 0 && past[i].thaw) {
    run++;
    i--;
  }
  final rain6h = past.skip(past.length - 6).fold(0.0, (a, x) => a + x.rain);
  if (run >= 3 || rain6h >= 1) return SnowType.soupe;
  // Remontée de la surface vers 0 °C, puis heures de vrai regel.
  while (i >= 0 && !past[i].thaw && past[i].surface > -2) {
    i--;
  }
  var frozen = 0;
  while (i >= 0 && !past[i].thaw && past[i].surface <= -2) {
    frozen++;
    i--;
  }
  return transformed && frozen >= 6 ? SnowType.moquette : null;
}

/// Heures utiles d'une réponse d'Open-Meteo.
List<SnowHour> parseSnowHours(Map<String, dynamic> j) {
  final h = j['hourly'] as Map<String, dynamic>? ?? const {};
  final times = (h['time'] as List? ?? const []).cast<String>();
  double at(String k, int i, [double none = double.nan]) =>
      ((h[k] as List?)?[i] as num?)?.toDouble() ?? none;
  return [
    for (var i = 0; i < times.length; i++)
      SnowHour(
        time: DateTime.parse(times[i]),
        surface: at('surface_temperature', i),
        temperature: at('temperature_2m', i),
        snowfall: at('snowfall', i, 0),
        rain: at('rain', i, 0),
        wind: at('wind_speed_10m', i),
      ),
  ];
}

/// Type de neige probable en [p], null si aucun signal n'est net. Demande à
/// part de celle du météogramme (un appel), au modèle ECMWF à 9 km : ceux de
/// Météo-France ne donnent pas la température de la surface. Erreur si le
/// modèle ne la donne pas en [p].
Future<SnowType?> fetchSnowType(LatLng p, {http.Client? client}) async {
  final j = (await omFetch(
    points: [p],
    params: const {
      'hourly':
          'surface_temperature,temperature_2m,snowfall,rain,wind_speed_10m',
      'timezone': 'auto',
      'past_days': '$snowTypeDays',
      'forecast_days': '2',
    },
    models: const ['ecmwf_ifs'],
    client: client,
  )).first;
  final hours = parseSnowHours(j);
  if (hours.every((x) => x.surface.isNaN)) {
    throw Exception('Température de la surface absente.');
  }
  return snowTypeAt(hours);
}
