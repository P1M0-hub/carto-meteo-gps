import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'radar.dart';
import 'radar_motion.dart';
import 'weather.dart';

/// Une image radar lue en quelques points : heure (UTC), mesurée ou
/// prolongée (estimation), et pluie (mm/h) au plus près de chaque point,
/// NaN hors de portée des radars.
class RadarSample {
  const RadarSample(this.time, this.values, {this.estimate = false});
  final DateTime time;
  final List<double> values;
  final bool estimate;
}

/// Radar des trois dernières heures puis son prolongement d'1 h 30 aux
/// points [pts], dans l'ordre du temps. Vide si le radar ne couvre pas la
/// zone ou ne répond pas.
Future<List<RadarSample>> radarTimeline(List<LatLng> pts) async {
  var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
  for (final p in pts) {
    if (p.latitude < s) s = p.latitude;
    if (p.latitude > n) n = p.latitude;
    if (p.longitude < w) w = p.longitude;
    if (p.longitude > e) e = p.longitude;
  }
  final bounds = LatLngBounds(
    LatLng(s - 0.02, w - 0.03),
    LatLng(n + 0.02, e + 0.03),
  );
  final radar = await fetchRadar(bounds, snowShare: (_) => 0);
  if (radar.isEmpty) return const [];
  final estimate = await fetchRadarEstimate(bounds, radar);
  // Même grille pour toutes les images : case la plus proche de chaque point.
  final cells = radar.first.cells;
  final nearest = [
    for (final p in pts)
      () {
        var best = 0, d = double.infinity;
        for (var i = 0; i < cells.length; i++) {
          final dy = cells[i].center.latitude - p.latitude;
          final dx = cells[i].center.longitude - p.longitude;
          final q = dx * dx + dy * dy;
          if (q < d) {
            d = q;
            best = i;
          }
        }
        return best;
      }(),
  ];
  RadarSample sample(WeatherGrid g, bool est) =>
      RadarSample(g.times[0].toUtc(), [
        for (final i in nearest)
          i < g.cells.length ? g.cells[i].values[0] : double.nan,
      ], estimate: est);
  return [
    for (final g in radar) sample(g, false),
    for (final g in estimate) sample(g, true),
  ];
}

/// Pluie d'une heure d'après le radar (mm dans l'heure, mesurée ou estimée).
class RadarHour {
  const RadarHour(this.mm, {required this.estimate});
  final double mm;
  final bool estimate;
}

/// Cumul horaire, comme les modèles : l'heure H couvre ]H - 1 h, H]. Les
/// images de 15 min y donnent un débit (mm/h) ; leur moyenne donne les mm
/// de l'heure. Il faut au moins 2 images valides dans l'heure, sinon la
/// prévision reste. L'heure est « estimée » dès qu'une image l'est.
RadarHour? radarHourAt(
  List<RadarSample> samples,
  int point,
  DateTime hourEndUtc,
) {
  final start = hourEndUtc.subtract(const Duration(hours: 1));
  var sum = 0.0, count = 0;
  var est = false;
  for (final f in samples) {
    if (!f.time.isAfter(start) || f.time.isAfter(hourEndUtc)) continue;
    final v = f.values[point];
    if (v.isNaN) continue;
    sum += v;
    count++;
    est |= f.estimate;
  }
  if (count < 2) return null;
  return RadarHour(sum / count, estimate: est);
}
