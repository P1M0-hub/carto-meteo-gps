import 'dart:math' as math;

/// Type de neige probable en un point, d'après la météo des 7 derniers
/// jours. Mêmes noms que dans la saisie des sorties (`sortieNeiges`) ;
/// « Damé » et « Trafolée » dépendent des dameuses et des skieurs : la météo
/// ne permet pas de les reconnaître.
///
/// - Poudre : neige des 3 derniers jours restée froide et peu ventée, en
///   quatre niveaux selon l'épaisseur (voir [powderLevels]). De 5 à 10 cm sur
///   une couche regelée, celle-ci est nommée (« Petite poudre sur béton »).
/// - Croûte : fine couche regelée, après un dégel court ou un regel récent.
/// - Béton : neige transformée, regelée en profondeur.
/// - Moquette : béton qui commence à dégeler.
/// - Soupe : neige molle et humide.
/// - Vieille neige froide : pas de dégel, et l'air est resté froid.
/// - Tassée : pas de dégel, mais la température a varié.
/// - Travaillée par le vent : neige froide soufflée.
enum SnowType {
  petitePoudre('Petite poudre'),
  petitePoudreBeton('Petite poudre sur béton'),
  petitePoudreCroute('Petite poudre sur croûte'),
  poudreuse('Poudreuse'),
  superPowder('Super powder'),
  superCanadian('Super canadian powder'),
  soupe('Soupe'),
  croute('Croûte'),
  beton('Béton'),
  moquette('Moquette'),
  vieilleFroide('Vieille neige froide'),
  tassee('Tassée'),
  ventee('Travaillée par le vent');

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
    this.gust = double.nan,
  });
  final DateTime time;

  /// Température de la surface et de l'air à 2 m (°C).
  final double surface;
  final double temperature;

  /// Neige fraîche (cm) et pluie (mm) de l'heure.
  final double snowfall;
  final double rain;

  /// Rafales (km/h). Le vent moyen d'ECMWF est bien trop faible en montagne
  /// (jamais 30 km/h dans les Alpes sur 6 semaines d'hiver) pour servir ici.
  final double gust;

  /// Surface en dégel : à 0 °C, ou mouillée par la pluie.
  bool get thaw => surface >= -0.5 || (rain >= 0.2 && temperature > 0);
}

/// Jours passés pris en compte.
const snowTypeDays = 7;

/// Heures de dégel, ou pluie (mm), à partir desquelles la neige est
/// considérée comme transformée en profondeur.
const snowTransformedHours = 12;
const snowTransformedRain = 5.0;

/// Niveaux de poudre : fraîche minimale (cm) de chacun.
const powderLevels = <(double, SnowType)>[
  (40, SnowType.superCanadian),
  (20, SnowType.superPowder),
  (10, SnowType.poudreuse),
  (5, SnowType.petitePoudre),
];

/// Rang d'un niveau de poudre (0 pour les autres types).
int powderRank(SnowType t) => switch (t) {
  SnowType.superCanadian => 4,
  SnowType.superPowder => 3,
  SnowType.poudreuse => 2,
  SnowType.petitePoudre ||
  SnowType.petitePoudreBeton ||
  SnowType.petitePoudreCroute => 1,
  _ => 0,
};

/// Rafales (km/h) et nombre d'heures à partir desquels la neige froide est
/// travaillée par le vent.
const snowWindGust = 60.0;
const snowWindHours = 3;

/// Air à 2 m (°C) : la neige est restée froide si toutes les heures sont sous
/// cette température.
const snowColdAir = -2.0;

/// Type de neige à l'heure [now], ou null s'il manque des données.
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
  // Dégel en cours : depuis combien d'heures ?
  final beforeThaw = past.lastIndexWhere((x) => !x.thaw);
  final run = past.length - 1 - beforeThaw;
  if (run == 0) return _coldSnow(past);
  final rain6h = past.skip(past.length - 6).fold(0.0, (a, x) => a + x.rain);
  if (run >= 3 || rain6h >= 1) return SnowType.soupe;
  // Début de dégel : le béton devient moquette, le reste n'a pas encore
  // changé.
  final before = past.sublist(0, beforeThaw + 1);
  final frozen = beforeThaw - before.lastIndexWhere((x) => x.thaw);
  final type = _coldSnow(before);
  return type == SnowType.beton && frozen >= 6 ? SnowType.moquette : type;
}

bool _windy(Iterable<SnowHour> hours) =>
    hours.where((x) => x.gust >= snowWindGust).length >= snowWindHours;

/// Type de neige quand la dernière heure de [past] n'est pas en dégel.
SnowType _coldSnow(List<SnowHour> past) {
  final lastThaw = past.lastIndexWhere((x) => x.thaw);
  // Neige tombée depuis le dernier dégel, sur 3 jours au plus.
  final dry = past.sublist(math.max(lastThaw + 1, past.length - 72));
  final fresh = dry.fold(0.0, (a, x) => a + x.snowfall);
  // Seul compte le vent qui a soufflé depuis le début de la chute.
  final first = dry.indexWhere((x) => x.snowfall >= 0.2);
  final blown = _windy(dry.skip(math.max(0, first)));
  if (fresh >= 10 && blown) return SnowType.ventee;
  if (!blown) {
    for (final (cm, type) in powderLevels) {
      if (fresh < cm) continue;
      if (type != SnowType.petitePoudre || lastThaw < 0) return type;
      // Peu de fraîche : la couche regelée se sent encore dessous.
      return switch (_refrozenSnow(past, lastThaw)) {
        SnowType.beton => SnowType.petitePoudreBeton,
        SnowType.croute => SnowType.petitePoudreCroute,
        final t => t,
      };
    }
  }
  if (lastThaw < 0) {
    if (_windy(dry)) return SnowType.ventee;
    return past.any((x) => x.temperature >= snowColdAir)
        ? SnowType.tassee
        : SnowType.vieilleFroide;
  }
  return _refrozenSnow(past, lastThaw);
}

/// Couche regelée (ou encore molle) après le dégel fini à [lastThaw].
SnowType _refrozenSnow(List<SnowHour> past, int lastThaw) {
  final frozen = past.length - 1 - lastThaw;
  final thawHours = past.where((x) => x.thaw).length;
  final rain = past.fold(0.0, (a, x) => a + x.rain);
  final transformed =
      thawHours >= snowTransformedHours || rain >= snowTransformedRain;
  if (transformed && frozen >= 4) return SnowType.beton;
  // Fin de dégel : tant que la surface n'a pas vraiment regelé, une neige
  // bien humide reste molle.
  if (frozen <= 2 && past.last.surface > -2) {
    var run = 0;
    for (var i = lastThaw; i >= 0 && past[i].thaw; i--) {
      run++;
    }
    if (run >= 3) return SnowType.soupe;
  }
  // Regel récent ou dégel court : seule la surface a durci.
  return SnowType.croute;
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
        gust: at('wind_gusts_10m', i),
      ),
  ];
}
