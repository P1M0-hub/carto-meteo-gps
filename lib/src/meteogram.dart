import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'weather.dart';
import 'weather_layers.dart' show colorFor;

/// Météogramme : nébulosité, température, précipitations et vent heure par
/// heure, pour toute l'échéance du modèle choisi.
class Meteogram extends StatelessWidget {
  const Meteogram({super.key, required this.hours, this.pxPerHour = 14});
  final List<HourlyWeather> hours;
  final double pxPerHour;

  @override
  Widget build(BuildContext context) {
    if (hours.length < 2) {
      return const Text('Pas assez de données pour le météogramme.');
    }
    final width = hours.length * pxPerHour + 80;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 270,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: CustomPaint(
              size: Size(width, 270),
              painter: _MeteogramPainter(hours, pxPerHour),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            _Key(color: Color(0xFFD32F2F), text: 'Température °C'),
            _Key(color: Color(0xFF1E88E5), text: 'Pluie/neige mm'),
            _Key(color: Color(0xFF90A4AE), text: 'Nuages'),
            _Key(
              color: Color(0xFF6D4C41),
              text: 'Vent km/h (flèche = vers où il va)',
            ),
          ],
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.text});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 10, height: 10, color: color),
      const SizedBox(width: 4),
      Text(text, style: const TextStyle(fontSize: 11)),
    ],
  );
}

class _MeteogramPainter extends CustomPainter {
  _MeteogramPainter(this.h, this.px);
  final List<HourlyWeather> h;
  final double px;

  static const left = 36.0;
  static const cloudTop = 18.0;
  static const cloudH = 14.0;
  static const plotTop = 42.0;
  static const plotH = 150.0;
  static const windTop = plotTop + plotH + 8;

  void _text(
    Canvas c,
    String s,
    Offset at, {
    double size = 10,
    Color color = Colors.black87,
    bool center = true,
    FontWeight weight = FontWeight.normal,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, at - Offset(center ? tp.width / 2 : 0, tp.height / 2));
  }

  @override
  void paint(Canvas c, Size size) {
    final n = h.length;
    double x(int i) => left + i * px + px / 2;

    // Températures : échelle arrondie à 5 °C.
    final temps = h.map((e) => e.temperature).where((v) => !v.isNaN);
    var tMin = (temps.reduce(math.min) / 5).floor() * 5.0;
    var tMax = (temps.reduce(math.max) / 5).ceil() * 5.0;
    if (tMax - tMin < 10) tMax = tMin + 10;
    double yT(double t) => plotTop + plotH * (1 - (t - tMin) / (tMax - tMin));

    final rains = h.map((e) => e.precipitation).where((v) => !v.isNaN);
    final rMax = math.max(2.0, rains.isEmpty ? 0.0 : rains.reduce(math.max));
    double yR(double r) => plotTop + plotH * (1 - r / rMax);

    final grid = Paint()
      ..color = Colors.black12
      ..strokeWidth = 1;
    final dayLine = Paint()
      ..color = Colors.black38
      ..strokeWidth = 1;

    // Grille horizontale + axe température.
    for (var t = tMin; t <= tMax; t += 5) {
      c.drawLine(
        Offset(left, yT(t)),
        Offset(left + n * px, yT(t)),
        t == 0
            ? (Paint()
                ..color = Colors.blue.shade200
                ..strokeWidth = 1.5)
            : grid,
      );
      _text(
        c,
        '${t.round()}°',
        Offset(left - 14, yT(t)),
        color: const Color(0xFFD32F2F),
      );
    }
    // Axe pluie à droite.
    for (final r in [0.0, rMax / 2, rMax]) {
      _text(
        c,
        r.toStringAsFixed(r < 10 ? 1 : 0),
        Offset(left + n * px + 16, yR(r)),
        color: const Color(0xFF1E88E5),
      );
    }

    // Jours et heures.
    final dayFmt = DateFormat('EEE d MMM', 'fr_FR');
    for (var i = 0; i < n; i++) {
      final t = h[i].time;
      final x0 = left + i * px;
      // Libellé du jour (pas pour un premier jour trop court).
      if (t.hour == 0 || (i == 0 && t.hour <= 17)) {
        if (t.hour == 0) {
          c.drawLine(Offset(x0, 0), Offset(x0, windTop + 40), dayLine);
        }
        _text(
          c,
          dayFmt.format(t),
          Offset(x0 + 4, 6),
          center: false,
          weight: FontWeight.bold,
        );
      }
      if (t.hour % 6 == 0) {
        _text(
          c,
          '${t.hour}h',
          Offset(x(i), plotTop + plotH + 2),
          size: 9,
          color: Colors.black54,
        );
      }
    }

    // Bande de nébulosité.
    for (var i = 0; i < n; i++) {
      final cc = h[i].cloudCover;
      if (cc.isNaN) continue;
      c.drawRect(
        Rect.fromLTWH(left + i * px, cloudTop, px, cloudH),
        Paint()
          ..color = Color.lerp(
            const Color(0xFFFFF8E1),
            const Color(0xFF546E7A),
            cc / 100,
          )!,
      );
    }
    _text(c, 'nuages', Offset(left - 18, cloudTop + cloudH / 2), size: 8);

    // Barres de précipitations.
    final rainPaint = Paint()..color = const Color(0xCC1E88E5);
    for (var i = 0; i < n; i++) {
      final r = h[i].precipitation;
      if (r.isNaN || r <= 0) continue;
      c.drawRect(
        Rect.fromLTRB(
          left + i * px + 1,
          yR(r),
          left + (i + 1) * px - 1,
          plotTop + plotH,
        ),
        rainPaint,
      );
    }

    // Courbe de température.
    final path = Path();
    var started = false;
    for (var i = 0; i < n; i++) {
      final t = h[i].temperature;
      if (t.isNaN) {
        started = false;
        continue;
      }
      if (!started) {
        path.moveTo(x(i), yT(t));
        started = true;
      } else {
        path.lineTo(x(i), yT(t));
      }
    }
    c.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFD32F2F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // Vent : une flèche toutes les 3 heures.
    for (var i = 0; i < n; i++) {
      if (h[i].time.hour % 3 != 0) continue;
      final s = h[i].windSpeed;
      final d = h[i].windDirection;
      if (s.isNaN) continue;
      final col = colorFor(WeatherField.wind, s) ?? Colors.brown;
      if (!d.isNaN) {
        c.save();
        c.translate(x(i), windTop + 10);
        c.rotate((d + 180) * math.pi / 180);
        final arrow = Path()
          ..moveTo(0, -8)
          ..lineTo(5, 6)
          ..lineTo(0, 3)
          ..lineTo(-5, 6)
          ..close();
        c.drawPath(arrow, Paint()..color = col);
        c.restore();
      }
      _text(c, '${s.round()}', Offset(x(i), windTop + 26), size: 9);
      final g = h[i].windGusts;
      if (!g.isNaN && g - s >= 15) {
        _text(
          c,
          '${g.round()}',
          Offset(x(i), windTop + 38),
          size: 8,
          color: Colors.red.shade700,
        );
      }
    }
    _text(c, 'vent', Offset(left - 18, windTop + 10), size: 8);
    _text(
      c,
      'rafales',
      Offset(left - 18, windTop + 38),
      size: 7,
      color: Colors.red.shade700,
    );
  }

  @override
  bool shouldRepaint(covariant _MeteogramPainter old) =>
      old.h != h || old.px != px;
}
