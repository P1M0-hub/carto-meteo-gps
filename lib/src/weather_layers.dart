import 'dart:math' as math;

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

Scale scaleFor(WeatherField f) => switch (f) {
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
}) {
  if (g.times.isEmpty) return const [];
  final h = hour.clamp(0, g.times.length - 1);
  final f = g.field;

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
    if (labels)
      MarkerLayer(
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
    ),
  ];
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
