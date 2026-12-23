import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:intl/intl.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'weather.dart';

/// Couleurs par paliers (valeur minimale du palier -> couleur).
typedef Scale = List<(double, Color)>;

const Scale temperatureScale = [
  (-20, Color(0xFF4A148C)),
  (-10, Color(0xFF283593)),
  (-5, Color(0xFF1E88E5)),
  (0, Color(0xFF4FC3F7)),
  (5, Color(0xFF80CBC4)),
  (10, Color(0xFFAED581)),
  (15, Color(0xFFFFF176)),
  (20, Color(0xFFFFB74D)),
  (25, Color(0xFFF4511E)),
  (30, Color(0xFFB71C1C)),
];

/// Précipitations (mm/h), échelle de type radar.
const Scale precipitationScale = [
  (0.2, Color(0xFF9E849A)),
  (1, Color(0xFF2A00FA)),
  (2, Color(0xFF2A933B)),
  (4, Color(0xFF49FF36)),
  (6, Color(0xFFFCFF2D)),
  (10, Color(0xFFFACA1E)),
  (20, Color(0xFFF87C00)),
  (40, Color(0xFFF70C00)),
  (60, Color(0xFFAC00DB)),
];

/// Précipitations tombant en neige (mm/h d'eau) : mêmes paliers que la
/// pluie, en bleus pâles et lilas, pour voir la neige et la pluie en même
/// temps sur la carte (comme MétéoSuisse).
const Scale snowPrecipScale = [
  (0.2, Color(0xFFD5E1F2)),
  (1, Color(0xFFB4CCF0)),
  (2, Color(0xFF93B2EF)),
  (4, Color(0xFF8E97F0)),
  (6, Color(0xFF7E7CE8)),
  (10, Color(0xFF6E5FDC)),
  (20, Color(0xFF5E43C8)),
  (40, Color(0xFF4C2AAE)),
  (60, Color(0xFF3A1590)),
];

/// Type de précipitation d'après la part tombée en neige.
enum PrecipKind { rain, mixed, snow }

PrecipKind precipKind(double snowShare) => snowShare.isNaN || snowShare < 0.3
    ? PrecipKind.rain
    : snowShare > 0.7
    ? PrecipKind.snow
    : PrecipKind.mixed;

/// Couleur des précipitations [mm] (mm/h) selon leur type : nuancier pluie,
/// nuancier neige à partir de la moitié en neige. Null sous 0,2 mm/h.
Color? precipColor(double mm, double snowShare) {
  if (mm.isNaN || mm < precipitationScale.first.$1) return null;
  final s = !snowShare.isNaN && snowShare >= 0.5
      ? snowPrecipScale
      : precipitationScale;
  Color c = s.first.$2;
  for (final (min, col) in s) {
    if (mm >= min) c = col;
  }
  return c;
}

/// Couleur d'une case de la grille à l'heure [h].
Color? cellColor(WeatherField f, GridCell c, int h) {
  final v = h < c.values.length ? c.values[h] : double.nan;
  if (f == WeatherField.precipitation) {
    return precipColor(v, _layerAt(c, 0, h));
  }
  return colorFor(f, v);
}

double _layerAt(GridCell c, int l, int h) =>
    l < c.layers.length && h < c.layers[l].length ? c.layers[l][h] : double.nan;

/// Nébulosité : nuages bas, moyens et hauts. Plus le ciel est couvert,
/// plus la couleur est opaque.
const cloudLowColor = Color(0xFF5882C1);
const cloudMidColor = Color(0xFF96A9C3);
const cloudHighColor = Color(0xFFECF2FA);

/// Utilisée seulement si le modèle ne détaille pas les trois étages.
const Scale cloudScale = [
  (10, Color(0xFFECF2FA)),
  (50, Color(0xFF96A9C3)),
  (90, Color(0xFF5882C1)),
];

/// Couleurs de la neige (hauteur et neige fraîche), comme sur whiterisk.
const _snowColors = [
  Color(0xFFCDFFCD),
  Color(0xFF99F0B2),
  Color(0xFF53BD9F),
  Color(0xFF3296B4),
  Color(0xFF0670B0),
  Color(0xFF054F8C),
  Color(0xFF610432),
  Color(0xFF4D020F),
];

final Scale snowScale = [
  for (final (i, v) in const [1, 20, 50, 80, 120, 200, 300, 400].indexed)
    (v.toDouble(), _snowColors[i]),
];

/// Vent (km/h) : rien sous 12 km/h.
const Scale windScale = [
  (0, Color(0xFFCCCCCC)),
  (12, Color(0xFF59CC00)),
  (24, Color(0xFF90CC00)),
  (36, Color(0xFFC7CC00)),
  (48, Color(0xFFCC9A00)),
  (60, Color(0xFFCC2C00)),
  (72, Color(0xFFCC000C)),
  (84, Color(0xFFCC0043)),
  (96, Color(0xFFCC007A)),
  (108, Color(0xFFCC00B1)),
];

const Scale sunshineScale = [
  (0, Color(0xFF546E7A)),
  (20, Color(0xFF90A4AE)),
  (40, Color(0xFFFFF9C4)),
  (60, Color(0xFFFFF176)),
  (75, Color(0xFFFFD54F)),
  (90, Color(0xFFFFA000)),
];

final Scale freshSnowScale = [
  for (final (i, v) in const [1, 10, 20, 30, 40, 60, 80, 100].indexed)
    (v.toDouble(), _snowColors[i]),
];

/// Pression au niveau de la mer (hPa) : teinte légère sous les isobares,
/// bleus pour les basses pressions, orangés pour les hautes.
const Scale pressureScale = [
  (980, Color(0xFF5E3C99)),
  (990, Color(0xFF3F6FB5)),
  (1000, Color(0xFF6BAED6)),
  (1008, Color(0xFFC6DBEF)),
  (1013, Color(0xFFF2F2E6)),
  (1018, Color(0xFFFDD0A2)),
  (1025, Color(0xFFFD8D3C)),
  (1032, Color(0xFFD94801)),
];

/// Orages : énergie disponible pour la convection (CAPE, J/kg). Rien sous
/// 300 J/kg ; au-delà de 1500 les orages peuvent être forts.
const Scale thunderScale = [
  (300, Color(0xFFFFE45C)),
  (800, Color(0xFFFFB000)),
  (1500, Color(0xFFFF6A00)),
  (2500, Color(0xFFE3001B)),
  (3500, Color(0xFFB0007A)),
];

Scale scaleFor(WeatherField f) => switch (f) {
  WeatherField.pressure => pressureScale,
  WeatherField.thunder => thunderScale,
  WeatherField.freshSnow => freshSnowScale,
  WeatherField.sunshine => sunshineScale,
  WeatherField.temperature => temperatureScale,
  WeatherField.precipitation => precipitationScale,
  WeatherField.cloudCover => cloudScale,
  WeatherField.snowDepth => snowScale,
  WeatherField.wind => windScale,
};

/// Couleur pour une valeur, ou null si rien à dessiner (sous le 1er palier).
Color? colorFor(WeatherField f, double v) {
  if (v.isNaN) return null;
  final s = scaleFor(f);
  if (f == WeatherField.wind) {
    if (v < 12) return null;
  } else if (f != WeatherField.temperature &&
      f != WeatherField.sunshine &&
      f != WeatherField.pressure &&
      v < s.first.$1) {
    return null;
  }
  Color c = s.first.$2;
  for (final (min, col) in s) {
    if (v >= min) c = col;
  }
  return c;
}

String _fmt(WeatherField f, double v) => switch (f) {
  WeatherField.precipitation => v < 10 ? v.toStringAsFixed(1) : '${v.round()}',
  _ => '${v.round()}',
};

/// Couches à placer dans la carte pour l'heure [hour] de la grille.
/// [labels] : écrire la valeur au centre de chaque case. [opacity] :
/// transparence des couleurs (réglable dans le bandeau du bas).
List<Widget> weatherMapLayers(
  WeatherGrid g,
  int hour, {
  bool labels = true,
  double opacity = 0.5,
  ui.Image? image,
}) {
  if (g.times.isEmpty) return const [];
  final h = hour.clamp(0, g.times.length - 1);
  final f = g.field;

  // Rendu lissé : une image d'un pixel par case, agrandie avec un filtrage
  // qui fond les cases entre elles.
  final colors = image != null
      ? <Widget>[
          Opacity(
            opacity: opacity,
            child: GridImageLayer(image: image, bounds: gridBounds(g)),
          ),
        ]
      : f == WeatherField.wind
      ? const <Widget>[]
      : <Widget>[
          Opacity(
            opacity: opacity,
            child: PolygonLayer(
              polygons: [
                for (final c in g.cells)
                  if (cellColor(f, c, h) case final col?)
                    Polygon(
                      points: [
                        LatLng(
                          c.center.latitude - g.dLat / 2,
                          c.center.longitude - g.dLon / 2,
                        ),
                        LatLng(
                          c.center.latitude - g.dLat / 2,
                          c.center.longitude + g.dLon / 2,
                        ),
                        LatLng(
                          c.center.latitude + g.dLat / 2,
                          c.center.longitude + g.dLon / 2,
                        ),
                        LatLng(
                          c.center.latitude + g.dLat / 2,
                          c.center.longitude - g.dLon / 2,
                        ),
                      ],
                      color: col,
                    ),
              ],
            ),
          ),
        ];

  if (f == WeatherField.wind) {
    // Couleurs en transparence, flèches par-dessus : direction = vers où
    // souffle le vent.
    return [
      ...colors,
      MarkerLayer(
        markers: [
          for (final c in g.cells)
            if (!c.values[h].isNaN && !c.windDir[h].isNaN)
              Marker(
                point: c.center,
                width: 56,
                height: 56,
                child: _WindArrow(speed: c.values[h], fromDeg: c.windDir[h]),
              ),
        ],
      ),
    ];
  }

  if (f == WeatherField.pressure) return [...colors, ..._isobarLayers(g, h)];

  if (f == WeatherField.precipitation) {
    // Symboles par-dessus les couleurs : flocon (neige), goutte (pluie),
    // les deux en alternance (pluie et neige mêlées).
    return [
      ...colors,
      PrecipSymbolsLayer(grid: g, hour: h),
      if (labels) _labelLayer(g, h),
    ];
  }

  if (f == WeatherField.thunder) {
    // Éclair là où le modèle prévoit un orage (codes WMO 95 à 99).
    return [
      ...colors,
      MarkerLayer(
        markers: [
          for (final c in g.cells)
            if (c.layers.isNotEmpty &&
                h < c.layers[0].length &&
                c.layers[0][h] >= 95)
              Marker(
                point: c.center,
                width: 28,
                height: 28,
                child: const Icon(
                  Icons.bolt,
                  size: 26,
                  color: Color(0xFFFFEB3B),
                  shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                ),
              ),
        ],
      ),
    ];
  }

  return [...colors, if (labels) _labelLayer(g, h)];
}

/// Isobares : lignes d'égale pression tracées par la méthode des carrés
/// (marching squares) sur la grille affinée 4 fois, une ligne tous les
/// 2 hPa (4 hPa si l'écart est grand), valeur écrite sur chaque ligne,
/// et A / D aux maxima et minima de la zone.
List<Widget> _isobarLayers(WeatherGrid g, int h) {
  final key = (g, h);
  final cached = _isobarCache;
  if (cached != null && cached.$1 == key) return cached.$2;
  final b = gridBounds(g);
  final cols = ((b.east - b.west) / g.dLon).round();
  final rows = ((b.north - b.south) / g.dLat).round();
  if (cols < 2 || rows < 2) return const [];
  final v = Float64List(cols * rows)..fillRange(0, cols * rows, double.nan);
  for (final c in g.cells) {
    final x = ((c.center.longitude - b.west) / g.dLon - 0.5).round();
    final y = ((b.north - c.center.latitude) / g.dLat - 0.5).round();
    if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
    v[y * cols + x] = h < c.values.length ? c.values[h] : double.nan;
  }
  var lo = double.infinity, hi = double.negativeInfinity;
  for (final x in v) {
    if (x.isNaN) continue;
    lo = math.min(lo, x);
    hi = math.max(hi, x);
  }
  if (lo > hi) return const [];

  // Grille affinée (interpolation bilinéaire) pour des lignes plus souples.
  const k = 4;
  final fc = (cols - 1) * k + 1, fr = (rows - 1) * k + 1;
  final f = Float64List(fc * fr);
  for (var y = 0; y < fr; y++) {
    final y0 = y ~/ k, ty = (y % k) / k;
    final y1 = math.min(y0 + 1, rows - 1);
    for (var x = 0; x < fc; x++) {
      final x0 = x ~/ k, tx = (x % k) / k;
      final x1 = math.min(x0 + 1, cols - 1);
      f[y * fc + x] =
          v[y0 * cols + x0] * (1 - tx) * (1 - ty) +
          v[y0 * cols + x1] * tx * (1 - ty) +
          v[y1 * cols + x0] * (1 - tx) * ty +
          v[y1 * cols + x1] * tx * ty;
    }
  }
  // Position géographique d'un point de la grille affinée.
  final lat0 = b.north - g.dLat / 2, lon0 = b.west + g.dLon / 2;
  LatLng at(double x, double y) =>
      LatLng(lat0 - y / k * g.dLat, lon0 + x / k * g.dLon);

  final step = hi - lo > 24 ? 4.0 : 2.0;
  final lines = <Polyline>[];
  final labels = <Marker>[];
  for (var lev = (lo / step).ceil() * step; lev <= hi; lev += step) {
    final segs = <(LatLng, LatLng)>[];
    for (var y = 0; y < fr - 1; y++) {
      for (var x = 0; x < fc - 1; x++) {
        final a = f[y * fc + x], bb = f[y * fc + x + 1];
        final c = f[(y + 1) * fc + x + 1], d = f[(y + 1) * fc + x];
        if (a.isNaN || bb.isNaN || c.isNaN || d.isNaN) continue;
        // Points où la ligne coupe les 4 côtés de la case.
        final pts = <LatLng>[];
        void edge(
          double p,
          double q,
          double x1,
          double y1,
          double x2,
          double y2,
        ) {
          if ((p < lev) == (q < lev)) return;
          final t = (lev - p) / (q - p);
          pts.add(at(x1 + (x2 - x1) * t, y1 + (y2 - y1) * t));
        }

        edge(a, bb, x + 0.0, y + 0.0, x + 1.0, y + 0.0);
        edge(bb, c, x + 1.0, y + 0.0, x + 1.0, y + 1.0);
        edge(d, c, x + 0.0, y + 1.0, x + 1.0, y + 1.0);
        edge(a, d, x + 0.0, y + 0.0, x + 0.0, y + 1.0);
        if (pts.length >= 2) segs.add((pts[0], pts[1]));
        if (pts.length == 4) segs.add((pts[2], pts[3]));
      }
    }
    if (segs.isEmpty) continue;
    for (final (p, q) in segs) {
      lines.add(
        Polyline(
          points: [p, q],
          color: const Color(0xDD1A1A1A),
          strokeWidth: lev % 4 == 0 ? 1.8 : 1.1,
        ),
      );
    }
    // Valeur écrite au milieu de la ligne.
    final (p, q) = segs[segs.length ~/ 2];
    labels.add(
      Marker(
        point: LatLng(
          (p.latitude + q.latitude) / 2,
          (p.longitude + q.longitude) / 2,
        ),
        width: 40,
        height: 18,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            color: const Color(0xCCFFFFFF),
            child: Text(
              '${lev.round()}',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // A (anticyclone) et D (dépression) : extremums locaux à l'intérieur.
  for (var y = 1; y < rows - 1; y++) {
    for (var x = 1; x < cols - 1; x++) {
      final c = v[y * cols + x];
      if (c.isNaN) continue;
      var isMax = true, isMin = true;
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          if (dx == 0 && dy == 0) continue;
          final n = v[(y + dy) * cols + x + dx];
          if (n.isNaN) continue;
          if (n >= c) isMax = false;
          if (n <= c) isMin = false;
        }
      }
      if (!isMax && !isMin) continue;
      labels.add(
        Marker(
          point: at(x * k + 0.0, y * k + 0.0),
          width: 44,
          height: 40,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isMax ? 'A' : 'D',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: isMax
                      ? const Color(0xFFD94801)
                      : const Color(0xFF1F4E9C),
                  shadows: const [Shadow(color: Colors.white, blurRadius: 4)],
                ),
              ),
              Text(
                '${c.round()}',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  shadows: [Shadow(color: Colors.white, blurRadius: 3)],
                ),
              ),
            ],
          ),
        ),
      );
    }
  }
  final out = <Widget>[
    IgnorePointer(child: PolylineLayer(polylines: lines)),
    MarkerLayer(markers: labels),
  ];
  _isobarCache = (key, out);
  return out;
}

((WeatherGrid, int), List<Widget>)? _isobarCache;

Widget _labelLayer(WeatherGrid g, int h) {
  final f = g.field;
  return MarkerLayer(
    markers: [
      for (final c in g.cells)
        if (!c.values[h].isNaN &&
            (f == WeatherField.temperature ||
                f == WeatherField.sunshine ||
                colorFor(f, c.values[h]) != null))
          Marker(
            point: c.center,
            width: 48,
            height: 22,
            child: Center(
              child: Text(
                _fmt(f, c.values[h]),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                  shadows: [Shadow(color: Colors.white, blurRadius: 3)],
                ),
              ),
            ),
          ),
    ],
  );
}

/// Emprise de la grille (bords des cases).
LatLngBounds gridBounds(WeatherGrid g) {
  var s = 90.0, n = -90.0, w = 180.0, e = -180.0;
  for (final c in g.cells) {
    s = math.min(s, c.center.latitude);
    n = math.max(n, c.center.latitude);
    w = math.min(w, c.center.longitude);
    e = math.max(e, c.center.longitude);
  }
  return LatLngBounds(
    LatLng(s - g.dLat / 2, w - g.dLon / 2),
    LatLng(n + g.dLat / 2, e + g.dLon / 2),
  );
}

/// Nébulosité d'une case : nuages hauts (blancs), puis moyens, puis bas
/// (bleus) par-dessus ; chaque étage d'autant plus opaque qu'il est couvert.
/// Renvoie (rouge, vert, bleu, alpha) entre 0 et 1, ou null.
(double, double, double, double)? cloudPixel(GridCell c, int h) {
  final ls = c.layers;
  final List<(double, Color)> stack;
  if (ls.length == 3 && ls.any((l) => h < l.length && !l[h].isNaN)) {
    double v(int k) => h < ls[k].length && !ls[k][h].isNaN ? ls[k][h] : 0;
    stack = [
      (v(2), cloudHighColor),
      (v(1), cloudMidColor),
      (v(0), cloudLowColor),
    ];
  } else {
    final v = c.values[h];
    if (v.isNaN) return null;
    stack = [(v, cloudHighColor)];
  }
  var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
  for (final (cov, col) in stack) {
    final x = (cov.clamp(0, 100) / 100) * 0.9;
    if (x <= 0) continue;
    final na = x + a * (1 - x);
    r = (col.r * x + r * a * (1 - x)) / na;
    g = (col.g * x + g * a * (1 - x)) / na;
    b = (col.b * x + b * a * (1 - x)) / na;
    a = na;
  }
  return a < 0.02 ? null : (r, g, b, a);
}

/// Nébulosité arrondie par paliers de 20 %, pour des limites nettes.
double _cloudStep(double v) => v.isNaN ? v : (v / 20).floor() * 20.0;

/// Image de la grille pour l'heure [hour], transparente là où il n'y a rien
/// à montrer. Les valeurs sont interpolées entre les cases, puis classées
/// dans les paliers de l'échelle : les formes restent douces mais chaque
/// couleur a une limite nette, sans fondu. [k] : pixels par case (calculé
/// si absent). [missing] : couleur des cases sans donnée (rien par défaut).
Future<ui.Image?> gridImage(
  WeatherGrid g,
  int hour, {
  double alpha = 1,
  int? k,
  Color? missing,
}) {
  if (g.cells.isEmpty || g.times.isEmpty) return Future.value();
  final h = hour.clamp(0, g.times.length - 1);
  final b = gridBounds(g);
  final cols = ((b.east - b.west) / g.dLon).round();
  final rows = ((b.north - b.south) / g.dLat).round();
  if (cols <= 0 || rows <= 0 || cols * rows > 200000) return Future.value();
  final clouds = g.field == WeatherField.cloudCover;
  final precip = g.field == WeatherField.precipitation;
  final nv = clouds ? 4 : (precip ? 2 : 1);
  // Valeurs par case (NaN = case absente).
  final grid = List.generate(
    nv,
    (_) => Float64List(cols * rows)..fillRange(0, cols * rows, double.nan),
  );
  for (final c in g.cells) {
    final x = ((c.center.longitude - b.west) / g.dLon - 0.5).round();
    final y = ((b.north - c.center.latitude) / g.dLat - 0.5).round();
    if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
    final i = y * cols + x;
    grid[0][i] = h < c.values.length ? c.values[h] : double.nan;
    for (var l = 0; l < nv - 1; l++) {
      grid[l + 1][i] = _layerAt(c, l, h);
    }
  }
  // Environ 900 px sur le plus grand côté, sans dépasser 1,5 Mpx.
  final kk =
      k ??
      math.max(
        1,
        math.min(
          (900 / math.max(cols, rows)).floor(),
          math.sqrt(1500000 / (cols * rows)).floor(),
        ),
      );
  final w = cols * kk, hh = rows * kk;
  final px = Uint8List(w * hh * 4);
  final v = Float64List(nv);
  for (var py = 0; py < hh; py++) {
    final fy = ((py + 0.5) / kk - 0.5).clamp(0.0, rows - 1.0);
    final y0 = fy.floor(), y1 = math.min(y0 + 1, rows - 1);
    final ty = fy - y0;
    for (var qx = 0; qx < w; qx++) {
      final fx = ((qx + 0.5) / kk - 0.5).clamp(0.0, cols - 1.0);
      final x0 = fx.floor(), x1 = math.min(x0 + 1, cols - 1);
      final tx = fx - x0;
      // Case la plus proche : rien à montrer si elle est absente.
      final near = (ty < 0.5 ? y0 : y1) * cols + (tx < 0.5 ? x0 : x1);
      if (grid[0][near].isNaN && !clouds) {
        if (missing != null) {
          final i = (py * w + qx) * 4;
          px[i] = (missing.r * 255).round();
          px[i + 1] = (missing.g * 255).round();
          px[i + 2] = (missing.b * 255).round();
          px[i + 3] = (missing.a * alpha * 255).round();
        }
        continue;
      }
      for (var l = 0; l < nv; l++) {
        final gl = grid[l];
        var sum = 0.0, ws = 0.0;
        void add(int i, double wt) {
          final x = gl[i];
          if (wt <= 0 || x.isNaN) return;
          sum += x * wt;
          ws += wt;
        }

        add(y0 * cols + x0, (1 - tx) * (1 - ty));
        add(y0 * cols + x1, tx * (1 - ty));
        add(y1 * cols + x0, (1 - tx) * ty);
        add(y1 * cols + x1, tx * ty);
        v[l] = ws > 0 ? sum / ws : double.nan;
      }
      final double r, gg, bb, a;
      if (clouds) {
        final cell = GridCell(
          const LatLng(0, 0),
          [_cloudStep(v[0])],
          const [],
          layers: [
            for (var l = 1; l < 4; l++) [_cloudStep(v[l])],
          ],
        );
        final p = cloudPixel(cell, 0);
        if (p == null) continue;
        (r, gg, bb, a) = p;
      } else {
        final col = precip ? precipColor(v[0], v[1]) : colorFor(g.field, v[0]);
        if (col == null) continue;
        (r, gg, bb, a) = (col.r, col.g, col.b, 1.0);
      }
      final i = (py * w + qx) * 4;
      px[i] = (r * 255).round();
      px[i + 1] = (gg * 255).round();
      px[i + 2] = (bb * 255).round();
      px[i + 3] = (a * alpha * 255).round();
    }
  }
  final done = Completer<ui.Image?>();
  ui.decodeImageFromPixels(px, w, hh, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// Calque d'image posé sur l'emprise [bounds], sans lissage (limites
/// nettes entre les couleurs).
class GridImageLayer extends StatelessWidget {
  const GridImageLayer({super.key, required this.image, required this.bounds});
  final ui.Image image;
  final LatLngBounds bounds;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final r = Rect.fromPoints(
      camera.projectAtZoom(bounds.northWest) - camera.pixelOrigin,
      camera.projectAtZoom(bounds.southEast) - camera.pixelOrigin,
    );
    return MobileLayerTransformer(
      child: IgnorePointer(
        child: ClipRect(
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: r,
                child: RawImage(
                  image: image,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Repère du radar sur l'échelle du temps et dans la date affichée.
const radarColor = Color(0xFF4DD0E1);

/// Repère du radar prolongé (estimation).
const radarEstimateColor = Color(0xFFFFB74D);

/// Voile gris des zones hors de portée des radars.
const radarMissingColor = Color(0x66808890);

/// Échelle de tirets sous le curseur du temps : un tiret par heure (ou par
/// jour), un grand tiret et le nom du jour à chaque changement de jour.
/// Part de la barre du temps réservée au radar (demande de François).
const radarShare = 0.25;

/// Part de la barre réservée au radar prolongé (1 h 30), quand il est là.
const estimateShare = 0.15;

/// Place du cran [i] sur la barre du temps, de 0 à 1. Les [radar] premiers
/// crans (mesures) occupent [radarShare] de la barre, les [estimate] suivants
/// [estimateShare], la prévision le reste.
double timePosition(int i, int count, int radar, [int estimate = 0]) {
  if (count < 2) return 0;
  if (radar < 2 || radar >= count) return i / (count - 1);
  final last = radar - 1;
  if (i <= last) return radarShare * i / last;
  // Rien après le radar prolongé : il prend toute la place restante.
  final forecast = count - radar - estimate;
  final share = estimate == 0
      ? 0.0
      : forecast == 0
      ? 1 - radarShare
      : estimateShare;
  if (i <= last + estimate) return radarShare + share * (i - last) / estimate;
  final start = radarShare + share;
  return start + (1 - start) * (i - last - estimate) / forecast;
}

/// Cran le plus proche de la position [x] (de 0 à 1).
int timeIndexAt(double x, int count, int radar, [int estimate = 0]) {
  var best = 0;
  for (var i = 1; i < count; i++) {
    if ((timePosition(i, count, radar, estimate) - x).abs() <
        (timePosition(best, count, radar, estimate) - x).abs()) {
      best = i;
    }
  }
  return best;
}

class TimeTicks extends StatelessWidget {
  const TimeTicks({
    super.key,
    required this.times,
    required this.daily,
    this.inset = 12,
    this.current,
    this.color,
    this.radarCount = 0,
    this.estimateCount = 0,
  });

  /// Nombre de crans du radar prolongé, juste après ceux du radar.
  final int estimateCount;

  /// Nombre de crans du radar au début : ils sont soulignés.
  final int radarCount;
  final List<DateTime> times;
  final bool daily;
  final double inset;
  final int? current;

  /// Couleur des tirets et des jours (par défaut : celle du texte autour).
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24,
    child: CustomPaint(
      size: Size.infinite,
      painter: _TicksPainter(
        times,
        daily,
        inset,
        current,
        color ?? DefaultTextStyle.of(context).style.color ?? Colors.black87,
        radarCount,
        estimateCount,
      ),
    ),
  );
}

class _TicksPainter extends CustomPainter {
  _TicksPainter(
    this.times,
    this.daily,
    this.inset,
    this.current,
    this.color,
    this.radarCount,
    this.estimateCount,
  );
  final int radarCount, estimateCount;
  final List<DateTime> times;
  final bool daily;
  final double inset;
  final int? current;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final n = times.length;
    if (n < 2) return;
    final w = size.width - 2 * inset;
    double xOf(int i) =>
        inset + w * timePosition(i, n, radarCount, estimateCount);
    final thin = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    final thick = Paint()
      ..color = color
      ..strokeWidth = 1.6;
    final fmt = DateFormat(daily ? 'EEE d' : 'EEE', 'fr_FR');
    void label(String t, double x, {bool bold = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
            fontSize: 9.5,
            color: color,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final lx = (x - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(lx, 11));
    }

    if (daily) {
      for (var i = 0; i < n; i++) {
        final x = xOf(i);
        canvas.drawLine(Offset(x, 0), Offset(x, 8), thick);
        label(fmt.format(times[i]), x, bold: i == current);
      }
      return;
    }
    if (radarCount > 1) {
      void line(int from, int to, Color c) => canvas.drawLine(
        Offset(xOf(from), 1.5),
        Offset(xOf(to), 1.5),
        Paint()
          ..color = c
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      final last = radarCount - 1;
      if (estimateCount > 0) {
        line(last, last + estimateCount, radarEstimateColor);
      }
      line(0, last, radarColor);
    }
    var dayStart = 0;
    for (var i = 0; i < n; i++) {
      final x = xOf(i);
      final newDay = i > 0 && times[i].day != times[i - 1].day;
      if (newDay) {
        canvas.drawLine(Offset(x, 0), Offset(x, 10), thick);
        label(fmt.format(times[i - 1]), (xOf(dayStart) + xOf(i)) / 2);
        dayStart = i;
      } else {
        if (times[i].minute != 0) continue;
        final h = times[i].hour;
        canvas.drawLine(Offset(x, 0), Offset(x, h % 6 == 0 ? 6 : 3), thin);
      }
    }
    if (n - 1 - dayStart >= 3) {
      label(fmt.format(times[n - 1]), (xOf(dayStart) + xOf(n - 1)) / 2);
    }
  }

  @override
  bool shouldRepaint(_TicksPainter old) =>
      old.times != times ||
      old.current != current ||
      old.radarCount != radarCount ||
      old.estimateCount != estimateCount ||
      old.color != color;
}

class _WindArrow extends StatelessWidget {
  const _WindArrow({required this.speed, required this.fromDeg});
  final double speed;
  final double fromDeg;

  @override
  Widget build(BuildContext context) {
    final size = 16 + math.min(speed, 80) / 80 * 14;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // L'icône pointe vers le haut ; on la tourne vers où va le vent.
        Transform.rotate(
          angle: (fromDeg + 180) * math.pi / 180,
          child: Icon(
            Icons.navigation,
            size: size,
            color: Colors.black87,
            shadows: const [Shadow(color: Colors.white, blurRadius: 4)],
          ),
        ),
        Text(
          '${speed.round()}',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            shadows: [Shadow(color: Colors.white, blurRadius: 3)],
          ),
        ),
      ],
    );
  }
}

/// Légende horizontale des couleurs : une barre continue, les valeurs
/// écrites aux limites des paliers, l'unité au bout (comme whiterisk).
class WeatherLegend extends StatelessWidget {
  const WeatherLegend({super.key, required this.field});
  final WeatherField field;

  @override
  Widget build(BuildContext context) {
    if (field == WeatherField.cloudCover) return const CloudLegend();
    if (field == WeatherField.precipitation) return const PrecipLegend();
    final s = scaleFor(field);
    if (field == WeatherField.thunder) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          LegendBar(
            colors: [for (final (_, c) in s) c],
            labels: [for (final (v, _) in s) legendNumber(v)],
            unit: 'J/kg (CAPE)',
            segment: 30,
          ),
          const SizedBox(width: 30),
          const Icon(Icons.bolt, size: 16, color: Color(0xFFFFC400)),
          const Text('orage prévu', style: TextStyle(fontSize: 9.5)),
        ],
      );
    }
    return LegendBar(
      colors: [for (final (_, c) in s) c],
      labels: [for (final (v, _) in s) legendNumber(v)],
      unit: field.unit,
    );
  }
}

String legendNumber(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toString().replaceAll('.', ',');

class LegendBar extends StatelessWidget {
  const LegendBar({
    super.key,
    required this.colors,
    required this.labels,
    required this.unit,
    this.segment = 26,
    this.textColor,
  });
  final List<Color> colors;
  final List<String> labels;
  final String unit;
  final double segment;

  /// Couleur du texte (par défaut : celle du texte autour).
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final w = colors.length * segment;
    final textColor =
        this.textColor ??
        DefaultTextStyle.of(context).style.color ??
        Colors.black87;
    return SizedBox(
      width: w + 40,
      height: 24,
      child: CustomPaint(
        painter: _LegendBarPainter(colors, labels, unit, segment, textColor),
      ),
    );
  }
}

class _LegendBarPainter extends CustomPainter {
  _LegendBarPainter(
    this.colors,
    this.labels,
    this.unit,
    this.segment,
    this.textColor,
  );
  final List<Color> colors;
  final List<String> labels;
  final String unit;
  final double segment;
  final Color textColor;

  @override
  void paint(Canvas c, Size size) {
    const x0 = 2.0;
    for (var i = 0; i < colors.length; i++) {
      c.drawRect(
        Rect.fromLTWH(x0 + i * segment, 0, segment + 0.5, 9),
        Paint()..color = colors[i],
      );
    }
    void text(String t, double x, {bool left = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(fontSize: 9.5, color: textColor),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(left ? x : x - tp.width / 2, 11));
    }

    for (var i = 0; i < labels.length; i++) {
      text(labels[i], x0 + i * segment, left: i == 0);
    }
    text(unit, x0 + colors.length * segment + 6, left: true);
  }

  @override
  bool shouldRepaint(_LegendBarPainter old) =>
      old.colors != colors ||
      old.labels != labels ||
      old.textColor != textColor;
}

/// Légende de la nébulosité : un dégradé par étage de nuages.
class CloudLegend extends StatelessWidget {
  const CloudLegend({super.key, this.textColor});

  /// Couleur du texte (par défaut : celle du texte autour).
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final textColor =
        this.textColor ??
        DefaultTextStyle.of(context).style.color ??
        Colors.black87;
    Widget row(String t, Color col) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 44,
          child: Text(t, style: TextStyle(fontSize: 9.5, color: textColor)),
        ),
        Container(
          width: 160,
          height: 7,
          margin: const EdgeInsets.symmetric(vertical: 1),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [col.withValues(alpha: 0), col.withValues(alpha: 0.9)],
            ),
            border: Border.all(
              color: textColor.withValues(alpha: 0.15),
              width: 0.5,
            ),
          ),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row('Bas', cloudLowColor),
        row('Moyen', cloudMidColor),
        row('Élevé', cloudHighColor),
        Padding(
          padding: const EdgeInsets.only(left: 44),
          child: SizedBox(
            width: 160,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final t in ['0 %', '50 %', '100 %'])
                  Text(t, style: TextStyle(fontSize: 9, color: textColor)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Légende des précipitations : une barre pour la pluie, une pour la neige,
/// chacune précédée de son symbole.
class PrecipLegend extends StatelessWidget {
  const PrecipLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final textColor =
        DefaultTextStyle.of(context).style.color ?? Colors.black87;
    Widget row(PrecipKind k, Scale s, String unit) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 16,
          height: 14,
          child: CustomPaint(
            painter: _SymbolPainter(k, const Color(0xFF5A6B80)),
          ),
        ),
        const SizedBox(width: 4),
        LegendBar(
          colors: [for (final (_, c) in s) c],
          labels: [for (final (v, _) in s) legendNumber(v)],
          unit: unit,
          segment: 22,
          textColor: textColor,
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(PrecipKind.rain, precipitationScale, 'mm/h pluie'),
        const SizedBox(height: 2),
        row(PrecipKind.snow, snowPrecipScale, 'mm/h neige'),
      ],
    );
  }
}

class _SymbolPainter extends CustomPainter {
  _SymbolPainter(this.kind, this.color);
  final PrecipKind kind;
  final Color color;

  @override
  void paint(Canvas c, Size size) {
    final o = size.center(Offset.zero);
    if (kind == PrecipKind.snow) {
      drawSnowflake(c, o, 5.5, color, null);
    } else {
      drawRaindrop(c, o, 6, color, null);
    }
  }

  @override
  bool shouldRepaint(_SymbolPainter old) =>
      old.kind != kind || old.color != color;
}

/// Flocon à six branches de rayon [r] centré en [o].
void drawSnowflake(Canvas c, Offset o, double r, Color color, Color? halo) {
  void spokes(Paint p) {
    for (var i = 0; i < 3; i++) {
      final a = i * math.pi / 3 + math.pi / 2;
      final d = Offset(math.cos(a), math.sin(a)) * r;
      c.drawLine(o - d, o + d, p);
      // Petites barbes au bout de chaque branche.
      for (final sgn in [-1.0, 1.0]) {
        final tip = o + d * sgn, base = o + d * sgn * 0.55;
        final n = Offset(-d.dy, d.dx) / r * (r * 0.3);
        c.drawLine(base + n, tip, p);
        c.drawLine(base - n, tip, p);
      }
    }
  }

  if (halo != null) {
    spokes(
      Paint()
        ..color = halo
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }
  spokes(
    Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round,
  );
}

/// Goutte de hauteur [h] centrée en [o], pointe en haut.
void drawRaindrop(Canvas c, Offset o, double h, Color color, Color? halo) {
  final r = h * 0.36;
  final cy = o.dy + h / 2 - r;
  final path = ui.Path()
    ..moveTo(o.dx, o.dy - h / 2)
    ..quadraticBezierTo(o.dx + r * 1.1, cy - r * 0.2, o.dx + r, cy)
    ..arcToPoint(Offset(o.dx - r, cy), radius: Radius.circular(r))
    ..quadraticBezierTo(o.dx - r * 1.1, cy - r * 0.2, o.dx, o.dy - h / 2)
    ..close();
  if (halo != null) {
    c.drawPath(
      path,
      Paint()
        ..color = halo
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
  c.drawPath(path, Paint()..color = color);
}

/// Valeurs interpolées de la grille à une position (précipitations et part
/// de neige), pour poser les symboles entre les centres des cases.
class _PrecipSampler {
  _PrecipSampler(WeatherGrid g, int h)
    : b = gridBounds(g),
      dLat = g.dLat,
      dLon = g.dLon {
    cols = ((b.east - b.west) / dLon).round();
    rows = ((b.north - b.south) / dLat).round();
    final n = math.max(0, cols * rows);
    mm = Float64List(n)..fillRange(0, n, double.nan);
    share = Float64List(n)..fillRange(0, n, double.nan);
    for (final c in g.cells) {
      final x = ((c.center.longitude - b.west) / dLon - 0.5).round();
      final y = ((b.north - c.center.latitude) / dLat - 0.5).round();
      if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
      mm[y * cols + x] = h < c.values.length ? c.values[h] : double.nan;
      share[y * cols + x] = _layerAt(c, 0, h);
    }
  }

  final LatLngBounds b;
  final double dLat, dLon;
  late final int cols, rows;
  late final Float64List mm, share;

  /// (mm/h, part de neige) au point, ou null hors de la grille.
  (double, double)? at(LatLng p) {
    if (cols <= 0 || rows <= 0) return null;
    final fx = (p.longitude - b.west) / dLon - 0.5;
    final fy = (b.north - p.latitude) / dLat - 0.5;
    if (fx < -0.5 || fy < -0.5 || fx > cols - 0.5 || fy > rows - 0.5) {
      return null;
    }
    final cx = fx.clamp(0.0, cols - 1.0), cy = fy.clamp(0.0, rows - 1.0);
    final x0 = cx.floor(), y0 = cy.floor();
    final x1 = math.min(x0 + 1, cols - 1), y1 = math.min(y0 + 1, rows - 1);
    final tx = cx - x0, ty = cy - y0;
    // Case la plus proche absente : rien (même règle que l'image).
    final near = (ty < 0.5 ? y0 : y1) * cols + (tx < 0.5 ? x0 : x1);
    if (mm[near].isNaN) return null;
    double lerp(Float64List v) {
      var sum = 0.0, ws = 0.0;
      void add(int i, double w) {
        if (w <= 0 || v[i].isNaN) return;
        sum += v[i] * w;
        ws += w;
      }

      add(y0 * cols + x0, (1 - tx) * (1 - ty));
      add(y0 * cols + x1, tx * (1 - ty));
      add(y1 * cols + x0, (1 - tx) * ty);
      add(y1 * cols + x1, tx * ty);
      return ws > 0 ? sum / ws : double.nan;
    }

    return (lerp(mm), lerp(share));
  }
}

(WeatherGrid, int, _PrecipSampler)? _samplerCache;

/// Symboles des précipitations posés sur un quadrillage régulier de
/// l'écran (fixe par rapport à la carte quand on la déplace) : flocon pour
/// la neige, goutte pour la pluie, les deux en alternance quand elles se
/// mêlent. Rien sous 0,2 mm/h.
class PrecipSymbolsLayer extends StatelessWidget {
  const PrecipSymbolsLayer({super.key, required this.grid, required this.hour});
  final WeatherGrid grid;
  final int hour;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final cached = _samplerCache;
    final sampler = cached != null && cached.$1 == grid && cached.$2 == hour
        ? cached.$3
        : (_samplerCache = (grid, hour, _PrecipSampler(grid, hour))).$3;
    return MobileLayerTransformer(
      child: IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _PrecipSymbolsPainter(camera, sampler),
        ),
      ),
    );
  }
}

class _PrecipSymbolsPainter extends CustomPainter {
  _PrecipSymbolsPainter(this.camera, this.sampler);
  final MapCamera camera;
  final _PrecipSampler sampler;

  static const _step = 32.0;
  static const _ink = Color(0xE6FFFFFF);
  static const _halo = Color(0x59000000);

  @override
  void paint(Canvas c, Size size) {
    final origin = camera.pixelOrigin;
    // Marge pour couvrir les coins quand la carte est tournée.
    final m = size.longestSide * 0.3;
    final iy0 = ((origin.dy - m) / _step).floor();
    final iy1 = ((origin.dy + size.height + m) / _step).ceil();
    final ix0 = ((origin.dx - m) / _step).floor();
    final ix1 = ((origin.dx + size.width + m) / _step).ceil();
    for (var iy = iy0; iy <= iy1; iy++) {
      // Rangées décalées d'un demi-pas : motif en quinconce.
      final shift = iy.isOdd ? _step / 2 : 0.0;
      for (var ix = ix0; ix <= ix1; ix++) {
        final world = Offset(ix * _step + shift, iy * _step);
        final v = sampler.at(camera.unprojectAtZoom(world));
        if (v == null) continue;
        final (mm, share) = v;
        if (mm.isNaN || mm < 0.2) continue;
        final o = world - origin;
        switch (precipKind(share)) {
          case PrecipKind.snow:
            drawSnowflake(c, o, 6, _ink, _halo);
          case PrecipKind.rain:
            drawRaindrop(c, o, 9, _ink, _halo);
          case PrecipKind.mixed:
            if ((ix + iy).isEven) {
              drawSnowflake(c, o, 6, _ink, _halo);
            } else {
              drawRaindrop(c, o, 9, _ink, _halo);
            }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PrecipSymbolsPainter old) =>
      old.camera != camera || old.sampler != sampler;
}
