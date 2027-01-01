import 'dart:math' as math;

/// Valeur d'une réponse d'Open-Meteo ; NaN si elle manque.
double seriesValue(dynamic v) => (v as num?)?.toDouble() ?? double.nan;

/// Première valeur connue, NaN si aucune ne l'est.
double firstKnown(Iterable<double> vs) =>
    vs.firstWhere((v) => !v.isNaN, orElse: () => double.nan);

/// Série d'une variable : avec plusieurs modèles, pour chaque heure la
/// valeur du premier (le plus précis) qui la donne.
List<double> pickSeries(
  Map<String, dynamic> h,
  String key,
  List<String> models,
) {
  if (models.length == 1) {
    return [for (final v in (h[key] as List?) ?? const []) seriesValue(v)];
  }
  final series = [
    for (final m in models) (h['${key}_$m'] as List?) ?? const [],
  ];
  final n = series.fold<int>(0, (a, s) => math.max(a, s.length));
  return [
    for (var k = 0; k < n; k++)
      firstKnown([
        for (final s in series) k < s.length ? seriesValue(s[k]) : double.nan,
      ]),
  ];
}
