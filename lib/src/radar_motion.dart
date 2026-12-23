import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;

import 'radar.dart';
import 'weather.dart';

/// Radar prolongé : le mouvement des pluies, mesuré entre les dernières
/// images radar, est poursuivi pendant 1 h 30. Au-delà, les modèles météo
/// font mieux (essai du 23/12/2026, notes/prevision-pluie-court-terme.md).
///
/// La méthode déplace les pluies sans les faire naître ni mourir : c'est une
/// estimation, à ne pas confondre avec une mesure.

const radarEstimateModel = WeatherModel(
  'radar_prolonge',
  'Radar prolongé',
  'mouvement du radar OPERA, 2 km',
);

/// Nombre d'images prolongées, une par quart d'heure.
const radarEstimateSteps = 6;

/// Marge autour de la carte : la pluie qui arrive vient de plus loin.
const _marginMeters = 300000.0;

/// Côté maximal du champ étudié (pixels).
const _maxSide = 480;

/// Intensité à partir de laquelle il pleut (mm/h).
const _wet = 0.2;

/// Intensité radar sur une grille régulière de la projection OPERA (NaN hors
/// de portée). Première ligne au nord.
class RadarField {
  RadarField(this.width, this.height, this.x0, this.y0, this.pixel, this.mm);
  final int width, height;

  /// Coin nord-ouest et taille du pixel (m).
  final double x0, y0, pixel;
  final Float32List mm;
}

/// Déplacement des pluies (pixels par quart d'heure) sur une grille de
/// blocs, régulièrement espacés de [step] pixels.
class RadarMotion {
  RadarMotion(this.cols, this.rows, this.first, this.step, this.dx, this.dy);
  final int cols, rows;

  /// Position du centre du premier bloc.
  final double first, step;
  final Float64List dx, dy;

  (double, double) at(double x, double y) {
    final fx = ((x - first) / step).clamp(0.0, cols - 1.0);
    final fy = ((y - first) / step).clamp(0.0, rows - 1.0);
    final x0 = fx.floor(), y0 = fy.floor();
    final x1 = math.min(x0 + 1, cols - 1), y1 = math.min(y0 + 1, rows - 1);
    final tx = fx - x0, ty = fy - y0;
    double mix(Float64List v) =>
        (v[y0 * cols + x0] * (1 - tx) + v[y0 * cols + x1] * tx) * (1 - ty) +
        (v[y1 * cols + x0] * (1 - tx) + v[y1 * cols + x1] * tx) * ty;
    return (mix(dx), mix(dy));
  }
}

/// Réduit [f] d'un facteur 2 (moyenne) ; les valeurs sont déjà en log.
(Float32List, int, int) _half(Float32List f, int w, int h) {
  final w2 = w ~/ 2, h2 = h ~/ 2;
  final out = Float32List(w2 * h2);
  for (var y = 0; y < h2; y++) {
    for (var x = 0; x < w2; x++) {
      final i = 2 * y * w + 2 * x;
      out[y * w2 + x] = (f[i] + f[i + 1] + f[i + w] + f[i + w + 1]) / 4;
    }
  }
  return (out, w2, h2);
}

/// Logarithme de l'intensité : les averses fortes n'écrasent pas le reste.
Float32List _log(Float32List mm) {
  final out = Float32List(mm.length);
  for (var i = 0; i < mm.length; i++) {
    final v = mm[i];
    out[i] = v.isNaN ? 0 : math.log(1 + 5 * math.min(v, 20));
  }
  return out;
}

/// Corrélation entre le bloc de [b] placé en ([bx], [by]) et le même bloc de
/// [a] pris ([dx], [dy]) pixels en amont. -1 s'il sort de l'image.
double _corr(
  Float32List a,
  Float32List b,
  int w,
  int h,
  int bx,
  int by,
  int side,
  int dx,
  int dy,
  int skip,
) {
  final ax = bx - dx, ay = by - dy;
  if (ax < 0 || ay < 0 || ax + side > w || ay + side > h) return -1;
  var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0;
  var n = 0;
  for (var y = 0; y < side; y += skip) {
    var i = (ay + y) * w + ax, j = (by + y) * w + bx;
    for (var x = 0; x < side; x += skip, i += skip, j += skip) {
      final u = a[i], v = b[j];
      sa += u;
      sb += v;
      saa += u * u;
      sbb += v * v;
      sab += u * v;
      n++;
    }
  }
  final va = saa - sa * sa / n, vb = sbb - sb * sb / n;
  if (va <= 1e-6 || vb <= 1e-6) return -1;
  return (sab - sa * sb / n) / math.sqrt(va * vb);
}

/// Mouvement entre les images successives [fields] (même grille), séparées
/// de [gaps] quarts d'heure. Null s'il n'est pas mesurable.
RadarMotion? radarMotion(List<RadarField> fields, List<int> gaps) {
  final w = fields.first.width, h = fields.first.height;
  const side = 96, step = 32;
  // Recherche jusqu'à environ 140 km/h, à demi-résolution.
  int reachOf(int gap) => (35000 * gap / fields.first.pixel / 2).ceil();
  // Les blocs restent assez loin du bord pour que toute la recherche tienne
  // dans l'image : sinon les grands déplacements y seraient exclus.
  final edge = 2 * reachOf(gaps.reduce(math.max)) + 4;
  final fw = w - side - 2 * edge, fh = h - side - 2 * edge;
  if (fw < 0 || fh < 0) return null;
  final cols = fw ~/ step + 1, rows = fh ~/ step + 1;
  final n = cols * rows;
  final su = Float64List(n), sv = Float64List(n), sq = Float64List(n);
  final logs = [for (final f in fields) _log(f.mm)];
  final wetLog = math.log(1 + 5 * _wet);

  for (var k = 0; k < gaps.length; k++) {
    final a = logs[k], b = logs[k + 1], gap = gaps[k];
    final (a2, w2, h2) = _half(a, w, h);
    final (b2, _, _) = _half(b, w, h);
    final reach = reachOf(gap);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final bx = edge + c * step, by = edge + r * step;
        var wet = 0;
        for (var y = 0; y < side; y += 2) {
          for (var x = 0; x < side; x += 2) {
            if (b[(by + y) * w + bx + x] >= wetLog) wet++;
          }
        }
        // Trop peu de pluie dans le bloc pour y suivre un mouvement.
        if (wet < side * side ~/ 4 * 0.02) continue;
        // Recherche grossière à demi-résolution, puis au pixel près.
        var best = -1.0, mx = 0, my = 0;
        for (var dy = -reach; dy <= reach; dy++) {
          for (var dx = -reach; dx <= reach; dx++) {
            final q = _corr(
              a2,
              b2,
              w2,
              h2,
              bx ~/ 2,
              by ~/ 2,
              side ~/ 2,
              dx,
              dy,
              2, //
            );
            if (q > best) (best, mx, my) = (q, dx, dy);
          }
        }
        if (best < 0) continue;
        final cx = 2 * mx, cy = 2 * my;
        best = -1;
        for (var dy = cy - 2; dy <= cy + 2; dy++) {
          for (var dx = cx - 2; dx <= cx + 2; dx++) {
            final q = _corr(a, b, w, h, bx, by, side, dx, dy, 2);
            if (q > best) (best, mx, my) = (q, dx, dy);
          }
        }
        if (best <= 0.2) continue;
        // Sommet de la parabole : précision meilleure que le pixel.
        double peak(int ex, int ey) {
          final l = _corr(a, b, w, h, bx, by, side, mx - ex, my - ey, 2);
          final r = _corr(a, b, w, h, bx, by, side, mx + ex, my + ey, 2);
          final d = l - 2 * best + r;
          if (l < 0 || r < 0 || d >= -1e-9) return 0;
          return ((l - r) / (2 * d)).clamp(-0.5, 0.5);
        }

        final i = r * cols + c, q = best * best;
        su[i] += q * (mx + peak(1, 0)) / gap;
        sv[i] += q * (my + peak(0, 1)) / gap;
        sq[i] += q;
      }
    }
  }

  final us = <double>[], vs = <double>[];
  for (var i = 0; i < n; i++) {
    if (sq[i] <= 0) continue;
    su[i] /= sq[i];
    sv[i] /= sq[i];
    us.add(su[i]);
    vs.add(sv[i]);
  }
  if (us.isEmpty) return null;
  us.sort();
  vs.sort();
  final mu = us[us.length ~/ 2], mv = vs[vs.length ~/ 2];
  // Écarte les blocs très différents du mouvement général (fausses
  // ressemblances), puis lisse ; loin des pluies, mouvement général.
  final limit = 20000 / fields.first.pixel;
  final dx = Float64List(n), dy = Float64List(n);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      const base = 0.05;
      var u = base * mu, v = base * mv, ws = base;
      for (var r2 = math.max(0, r - 4); r2 < math.min(rows, r + 5); r2++) {
        for (var c2 = math.max(0, c - 4); c2 < math.min(cols, c + 5); c2++) {
          final i = r2 * cols + c2;
          if (sq[i] <= 0) continue;
          final eu = su[i] - mu, ev = sv[i] - mv;
          if (eu * eu + ev * ev > limit * limit) continue;
          final d2 = (r - r2) * (r - r2) + (c - c2) * (c - c2);
          final g = sq[i] * math.exp(-d2 / 4.5);
          u += g * su[i];
          v += g * sv[i];
          ws += g;
        }
      }
      dx[r * cols + c] = u / ws;
      dy[r * cols + c] = v / ws;
    }
  }
  return RadarMotion(cols, rows, edge + side / 2, step.toDouble(), dx, dy);
}

/// Intensité de [f] en ([x], [y]) (pixels, centre du premier en 0,5).
double _sample(RadarField f, double x, double y) {
  final fx = x - 0.5, fy = y - 0.5;
  final nx = fx.round(), ny = fy.round();
  if (nx < 0 || ny < 0 || nx >= f.width || ny >= f.height) return double.nan;
  if (f.mm[ny * f.width + nx].isNaN) return double.nan;
  final x0 = fx.floor(), y0 = fy.floor();
  var sum = 0.0, ws = 0.0;
  for (var j = 0; j < 2; j++) {
    for (var i = 0; i < 2; i++) {
      final cx = x0 + i, cy = y0 + j;
      if (cx < 0 || cy < 0 || cx >= f.width || cy >= f.height) continue;
      final v = f.mm[cy * f.width + cx];
      if (v.isNaN) continue;
      final k =
          (i == 0 ? 1 - (fx - x0) : fx - x0) *
          (j == 0 ? 1 - (fy - y0) : fy - y0);
      sum += k * v;
      ws += k;
    }
  }
  return ws > 0 ? sum / ws : double.nan;
}

/// Demande de calcul, transmise à un fil séparé.
class RadarEstimateInput {
  RadarEstimateInput(this.fields, this.gaps, this.xs, this.ys);

  /// Images de la plus ancienne à la plus récente, et leurs écarts en quarts
  /// d'heure.
  final List<RadarField> fields;
  final List<int> gaps;

  /// Points voulus (m, projection OPERA).
  final Float64List xs, ys;
}

/// Intensité aux points voulus, pour chaque quart d'heure à venir. Vide si
/// le mouvement n'est pas mesurable.
List<Float32List> extrapolateRadar(RadarEstimateInput q) {
  final last = q.fields.last;
  final motion = radarMotion(q.fields, q.gaps);
  if (motion == null) {
    // Temps sec partout : il le reste. Sinon, mieux vaut ne rien montrer.
    final wet = last.mm.where((v) => v >= _wet).length;
    if (wet > last.mm.length * 0.0005) return const [];
  }
  final n = q.xs.length;
  final x = Float64List(n), y = Float64List(n);
  for (var i = 0; i < n; i++) {
    x[i] = (q.xs[i] - last.x0) / last.pixel;
    y[i] = (last.y0 - q.ys[i]) / last.pixel;
  }
  final out = <Float32List>[];
  for (var k = 0; k < radarEstimateSteps; k++) {
    final v = Float32List(n);
    for (var i = 0; i < n; i++) {
      // Remonte le mouvement : d'où vient la pluie qui sera ici ?
      if (motion != null) {
        final (dx, dy) = motion.at(x[i], y[i]);
        x[i] -= dx;
        y[i] -= dy;
      }
      v[i] = _sample(last, x[i], y[i]);
    }
    out.add(v);
  }
  return out;
}

/// Images radar prolongées d'1 h 30 après la dernière de [radar] (résultat
/// de fetchRadar pour la même zone). Vide si le mouvement n'est pas
/// mesurable ou si le radar est trop ancien.
Future<List<WeatherGrid>> fetchRadarEstimate(
  LatLngBounds bounds,
  List<WeatherGrid> radar, {
  DateTime? now,
  http.Client? client,
}) async {
  if (radar.length < 2) return const [];
  final t = radar.last.times[0].toUtc();
  final age = (now ?? DateTime.now()).difference(t);
  if (age > const Duration(minutes: 45)) return const [];
  // Les trois dernières images, ou deux si l'une manque.
  final recent = [
    for (final g in radar)
      if (t.difference(g.times[0].toUtc()) <= radarStep * 2) g.times[0].toUtc(),
  ];
  if (recent.length < 2) return const [];
  final c = client ?? http.Client();
  try {
    final fields = await Future.wait([
      for (final f in recent)
        fetchRadarField(
          f,
          bounds,
          margin: _marginMeters,
          maxSide: _maxSide,
          client: c,
        ),
    ]);
    if (fields.any((f) => f == null)) return const [];
    final last = radar.last;
    final xs = Float64List(last.cells.length), ys = Float64List(xs.length);
    for (var i = 0; i < xs.length; i++) {
      final (x, y) = operaProject(last.cells[i].center);
      xs[i] = x;
      ys[i] = y;
    }
    final values = await compute(
      extrapolateRadar,
      RadarEstimateInput(
        [for (final f in fields) f!],
        [
          for (var i = 1; i < recent.length; i++)
            recent[i].difference(recent[i - 1]).inMinutes ~/
                radarStep.inMinutes,
        ],
        xs,
        ys,
      ),
    );
    return [
      for (var k = 0; k < values.length; k++)
        WeatherGrid(
          field: WeatherField.precipitation,
          model: radarEstimateModel,
          times: [last.times[0].add(radarStep * (k + 1))],
          cells: [
            for (var i = 0; i < xs.length; i++)
              GridCell(
                last.cells[i].center,
                [values[k][i]],
                const [],
                layers: last.cells[i].layers,
              ),
          ],
          dLat: last.dLat,
          dLon: last.dLon,
        ),
    ];
  } catch (_) {
    return const []; // facultatif : le radar et la prévision restent
  } finally {
    if (client == null) c.close();
  }
}
