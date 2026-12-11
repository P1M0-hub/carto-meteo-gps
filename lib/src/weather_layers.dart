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

const Scale precipitationScale = [
  (0.1, Color(0xFFB3E5FC)),
  (0.5, Color(0xFF4FC3F7)),
  (1, Color(0xFF1E88E5)),
  (2, Color(0xFF3949AB)),
  (5, Color(0xFF8E24AA)),
  (10, Color(0xFFD81B60)),
];

const Scale cloudScale = [
  (10, Color(0xFFECEFF1)),
  (30, Color(0xFFCFD8DC)),
  (50, Color(0xFFB0BEC5)),
  (70, Color(0xFF90A4AE)),
  (90, Color(0xFF607D8B)),
];

const Scale snowScale = [
  (1, Color(0xFFE1F5FE)),
  (10, Color(0xFFB3E5FC)),
  (30, Color(0xFF81D4FA)),
  (60, Color(0xFF29B6F6)),
  (100, Color(0xFF0288D1)),
  (200, Color(0xFF01579B)),
];

const Scale windScale = [
  (0, Color(0xFF66BB6A)),
  (15, Color(0xFFC0CA33)),
  (30, Color(0xFFFFB300)),
  (50, Color(0xFFF4511E)),
  (70, Color(0xFFC62828)),
  (90, Color(0xFF6A1B9A)),
];

const Scale sunshineScale = [
  (0, Color(0xFF546E7A)),
  (20, Color(0xFF90A4AE)),
  (40, Color(0xFFFFF9C4)),
  (60, Color(0xFFFFF176)),
  (75, Color(0xFFFFD54F)),
  (90, Color(0xFFFFA000)),
];

const Scale freshSnowScale = [
  (1, Color(0xFFE1F5FE)),
  (5, Color(0xFF81D4FA)),
  (10, Color(0xFF29B6F6)),
  (20, Color(0xFF3949AB)),
  (30, Color(0xFF8E24AA)),
  (50, Color(0xFFD81B60)),
];

Scale scaleFor(WeatherField f) => switch (f) {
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
  if (f != WeatherField.temperature &&
      f != WeatherField.wind &&
      f != WeatherField.sunshine &&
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
/// [labels] : écrire la valeur au centre de chaque case.
List<Widget> weatherMapLayers(
  WeatherGrid g,
  int hour, {
  bool labels = true,
  double alpha = 0.45,
  ui.Image? image,
}) {
  if (g.times.isEmpty) return const [];
  final h = hour.clamp(0, g.times.length - 1);
  final f = g.field;

  // Rendu lissé : une image d'un pixel par case, agrandie avec un filtrage
  // qui fond les cases entre elles.
  if (image != null && f != WeatherField.wind) {
    return [
      GridImageLayer(image: image, bounds: gridBounds(g)),
      if (labels) _labelLayer(g, h),
    ];
  }

  if (f == WeatherField.wind) {
    // Flèches statiques : direction = vers où souffle le vent, couleur et
    // taille selon la force.
    return [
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

  return [
    PolygonLayer(
      polygons: [
        for (final c in g.cells)
          if (colorFor(f, c.values[h]) case final col?)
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
              color: col.withValues(alpha: alpha),
            ),
      ],
    ),
    if (labels) _labelLayer(g, h),
  ];
}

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

/// Image de la grille pour l'heure [hour] : un pixel par case, transparent
/// là où il n'y a rien à montrer.
Future<ui.Image?> gridImage(WeatherGrid g, int hour, {double alpha = 0.5}) {
  if (g.cells.isEmpty || g.times.isEmpty) return Future.value();
  final h = hour.clamp(0, g.times.length - 1);
  final b = gridBounds(g);
  final cols = ((b.east - b.west) / g.dLon).round();
  final rows = ((b.north - b.south) / g.dLat).round();
  if (cols <= 0 || rows <= 0 || cols * rows > 200000) return Future.value();
  final px = Uint8List(cols * rows * 4);
  for (final c in g.cells) {
    final col = colorFor(g.field, c.values[h]);
    if (col == null) continue;
    final x = ((c.center.longitude - b.west) / g.dLon - 0.5).round();
    final y = ((b.north - c.center.latitude) / g.dLat - 0.5).round();
    if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
    final i = (y * cols + x) * 4;
    px[i] = (col.r * 255).round();
    px[i + 1] = (col.g * 255).round();
    px[i + 2] = (col.b * 255).round();
    px[i + 3] = (alpha * 255).round();
  }
  final done = Completer<ui.Image?>();
  ui.decodeImageFromPixels(
    px,
    cols,
    rows,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

/// Calque d'image lissée posé sur l'emprise [bounds].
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
                  filterQuality: FilterQuality.high,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Échelle de tirets sous le curseur du temps : un tiret par heure (ou par
/// jour), un grand tiret et le nom du jour à chaque changement de jour.
class TimeTicks extends StatelessWidget {
  const TimeTicks({
    super.key,
    required this.times,
    required this.daily,
    this.inset = 12,
    this.current,
  });
  final List<DateTime> times;
  final bool daily;
  final double inset;
  final int? current;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24,
    child: CustomPaint(
      size: Size.infinite,
      painter: _TicksPainter(times, daily, inset, current),
    ),
  );
}

class _TicksPainter extends CustomPainter {
  _TicksPainter(this.times, this.daily, this.inset, this.current);
  final List<DateTime> times;
  final bool daily;
  final double inset;
  final int? current;

  @override
  void paint(Canvas canvas, Size size) {
    final n = times.length;
    if (n < 2) return;
    final w = size.width - 2 * inset;
    double xOf(num i) => inset + w * i / (n - 1);
    final thin = Paint()
      ..color = Colors.black38
      ..strokeWidth = 1;
    final thick = Paint()
      ..color = Colors.black87
      ..strokeWidth = 1.6;
    final fmt = DateFormat(daily ? 'EEE d' : 'EEE', 'fr_FR');
    void label(String t, double x, {bool bold = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
            fontSize: 9.5,
            color: Colors.black87,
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
    var dayStart = 0;
    for (var i = 0; i < n; i++) {
      final x = xOf(i);
      final newDay = i > 0 && times[i].day != times[i - 1].day;
      if (newDay) {
        canvas.drawLine(Offset(x, 0), Offset(x, 10), thick);
        label(fmt.format(times[i - 1]), (xOf(dayStart) + xOf(i)) / 2);
        dayStart = i;
      } else {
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
      old.times != times || old.current != current;
}

class _WindArrow extends StatelessWidget {
  const _WindArrow({required this.speed, required this.fromDeg});
  final double speed;
  final double fromDeg;

  @override
  Widget build(BuildContext context) {
    final col = colorFor(WeatherField.wind, speed)!;
    final size = 18 + math.min(speed, 80) / 80 * 18;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // L'icône pointe vers le haut ; on la tourne vers où va le vent.
        Transform.rotate(
          angle: (fromDeg + 180) * math.pi / 180,
          child: Icon(
            Icons.navigation,
            size: size,
            color: col,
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

/// Légende horizontale des couleurs.
class WeatherLegend extends StatelessWidget {
  const WeatherLegend({super.key, required this.field});
  final WeatherField field;

  @override
  Widget build(BuildContext context) {
    final s = scaleFor(field);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (min, col) in s)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            color: col.withValues(alpha: 0.8),
            child: Text(
              min == min.roundToDouble() ? '${min.round()}' : '$min',
              style: TextStyle(
                fontSize: 10,
                color: col.computeLuminance() > 0.4
                    ? Colors.black
                    : Colors.white,
              ),
            ),
          ),
        const SizedBox(width: 4),
        Text(field.unit, style: const TextStyle(fontSize: 11)),
      ],
    );
  }
}
