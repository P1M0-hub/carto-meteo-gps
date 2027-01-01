import 'dart:math' as math;

import 'hourly_series.dart';

/// Pluie ou neige : la seule règle de Spot, pour la carte, le radar, le
/// météogramme et la vue 3D.
///
/// La page 3D (assets/meteo3d/meteo3d.html) calcule elle-même ses heures, mais
/// avec les nombres d'ici ([rainSnowRule]) : pour changer la règle, changer
/// seulement ces trois constantes. Garder leur écriture « const nom = valeur; »,
/// que tool/meteo3d_web.sh relit pour la version web.

/// Neige fraîche d'Open-Meteo : 1 mm d'eau donne 0,7 cm de neige (7 cm pour
/// 10 mm).
const snowCmPerMm = 0.7;

/// Température (°C) jusqu'à laquelle tout tombe en neige, et à partir de
/// laquelle tout tombe en pluie.
const onlySnowUpTo = 0;
const onlyRainFrom = 2;

/// Part de neige d'après la température (°C) : de tout en neige
/// ([onlySnowUpTo]) à tout en pluie ([onlyRainFrom]). 0 si elle est inconnue.
double snowShareFromTemperature(double t) => t.isNaN
    ? 0
    : ((onlyRainFrom - t) / (onlyRainFrom - onlySnowUpTo)).clamp(0.0, 1.0);

/// Part de neige de chaque heure : celle du premier modèle qui donne à la fois
/// des précipitations et la neige (les deux doivent venir du même modèle), à
/// défaut d'après la température.
List<double> snowShareSeries(Map<String, dynamic> h, List<String> models) {
  final mm = pickSeries(h, 'precipitation', models);
  final temp = pickSeries(h, 'temperature_2m', models);
  double at(List? l, int k) =>
      l != null && k < l.length ? seriesValue(l[k]) : double.nan;
  final byModel = [
    for (final s in models.length == 1 ? [''] : [for (final m in models) '_$m'])
      (h['precipitation$s'] as List?, h['snowfall$s'] as List?),
  ];
  return [
    for (var k = 0; k < mm.length; k++)
      if (!(mm[k] > 0))
        0
      else
        firstKnown([
          for (final (p, s) in byModel)
            at(p, k) > 0 && !at(s, k).isNaN
                ? precipSnowShare(at(p, k), at(s, k))
                : double.nan,
          snowShareFromTemperature(at(temp, k)),
        ]),
  ];
}

/// Part des précipitations [mm] tombée en neige, d'après la neige
/// fraîche [snowCm] du même modèle ([snowCmPerMm]). 0 si rien ne tombe ou
/// si le modèle ne donne pas la neige.
double precipSnowShare(double mm, double snowCm) {
  if (mm.isNaN || mm <= 0 || snowCm.isNaN || snowCm <= 0) return 0;
  return math.min(1, snowCm / snowCmPerMm / mm);
}

/// Nombres de la règle, donnés à la page 3D.
const rainSnowRule = {
  'snowCmPerMm': snowCmPerMm,
  'onlySnowUpTo': onlySnowUpTo,
  'onlyRainFrom': onlyRainFrom,
};

/// Type de précipitation d'après la part tombée en neige.
enum PrecipKind { rain, mixed, snow }

PrecipKind precipKind(double snowShare) => snowShare.isNaN || snowShare < 0.3
    ? PrecipKind.rain
    : snowShare > 0.7
    ? PrecipKind.snow
    : PrecipKind.mixed;

/// Plutôt de la neige que de la pluie (couleurs de la carte).
bool mostlySnow(double snowShare) => !snowShare.isNaN && snowShare >= 0.5;

/// Limite pluie-neige estimée (m) d'une heure, d'après l'isotherme 0 °C : les
/// flocons deviennent gouttes à mi-chemin entre tout en neige et tout en
/// pluie. Même raisonnement que snowLine() de la page 3D, qui part du profil
/// complet de température : les deux peuvent différer d'une centaine de mètres.
///
/// [snowShare] : part de neige du modèle quand il tombe quelque chose (NaN
/// sinon) ; elle décale la limite de 1,5 °C au plus. [drop] : abaissement par
/// isothermie ([isothermyDrop]) ; les modèles en rendent déjà une partie, on
/// garde la plus basse des deux limites.
double rainSnowLimit({
  required double freezingLevel,
  double temperature = double.nan,
  double snowShare = double.nan,
  double drop = 0,
}) {
  if (freezingLevel.isNaN) return double.nan;
  final t = temperature, s = snowShare;
  final shift = t.isNaN || s.isNaN
      ? 0.0
      : (s >= 0.95
                ? math.max(onlySnowUpTo, t) - onlySnowUpTo
                : s <= 0.05
                ? math.min(0, t - onlyRainFrom)
                : t - (onlyRainFrom - (onlyRainFrom - onlySnowUpTo) * s))
            .clamp(-1.5, 1.5)
            .toDouble();
  const melting = (onlySnowUpTo + onlyRainFrom) / 2;
  double at(double off) => freezingLevel - (melting + off) / 6.5 * 1000;
  final z = drop > 0 ? math.min(at(shift), at(0) - drop) : at(shift);
  return math.max(0, z);
}

/// Abaissement (m) de la limite par isothermie : la fonte des flocons
/// refroidit l'air. [melt] : mm tombés sur les heures qui se suivent à plus de
/// 2 mm/h, pondérés par le calme du vent. Voir isothermy() de la page 3D ;
/// l'effet supplémentaire des vallées étroites n'est compté que là-bas.
double isothermyDrop(double melt) =>
    melt <= 0 ? 0 : (0.5 * 305 * math.sqrt(melt) - 150).clamp(0, 1000);
