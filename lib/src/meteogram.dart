import 'dart:math' as math;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'radar_point.dart';
import 'settings.dart' show SpotMode;
import 'weather.dart';
import 'weather_layers.dart'
    as layers
    show colorFor, radarColor, radarEstimateColor, windScale;
import 'wind_alert.dart';

/// Météogramme sur toute l'échéance (5 jours) en 4 bandeaux : température,
/// soleil, nuages par altitude avec les précipitations, vent en nœuds. En
/// mode Neige, l'isotherme 0 °C, la limite pluie-neige et les cm de neige
/// fraîche s'y ajoutent ; en mode Vent, le vent passe en premier et en grand.
/// Plus de 25 nœuds de vent moyen : alerte au-dessus et heures en rouge.
class Meteogram extends StatelessWidget {
  const Meteogram({
    super.key,
    required this.hours,
    required this.mode,
    this.sunrises = const [],
    this.sunsets = const [],
    this.pxPerHour = 7,
    this.fallbackName,
    this.radar = const [],
  });
  final List<HourlyWeather> hours;
  final SpotMode mode;

  /// Pluie du radar, heure par heure (alignée sur [hours]) : mesurée sur les
  /// heures passées, puis prolongée ; null là où la prévision reste.
  final List<RadarHour?> radar;
  final List<DateTime> sunrises;
  final List<DateTime> sunsets;
  final double pxPerHour;

  /// Nom du modèle qui complète la fin du météogramme, s'il y en a un.
  final String? fallbackName;

  @override
  Widget build(BuildContext context) {
    if (hours.length < 2) {
      return const Text('Pas assez de données pour le météogramme.');
    }
    final width = hours.length * pxPerHour + MeteogramPainter.left * 2;
    final height = MeteogramPainter.heightFor(mode);
    final strong = strongWinds(hours);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (strong.isNotEmpty) _WindAlert(hours, strong),
          SizedBox(
            height: height,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size(width, height),
                  painter: MeteogramPainter(
                    hours,
                    pxPerHour,
                    mode: mode,
                    sunrises: sunrises,
                    sunsets: sunsets,
                    fallbackName: fallbackName,
                    radar: radar,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _MeteogramKey(
              mode: mode,
              radar: radar.any((r) => r != null),
            ),
          ),
        ],
      ),
    );
  }
}

/// Alerte vent : les deux premières périodes de plus de 25 nœuds.
class _WindAlert extends StatelessWidget {
  const _WindAlert(this.hours, this.winds);
  final List<HourlyWeather> hours;
  final List<StrongWind> winds;

  @override
  Widget build(BuildContext context) {
    final day = DateFormat('EEEE', 'fr_FR');
    String period(StrongWind s) {
      final a = hours[s.from].time;
      // Une heure de prévision couvre l'heure qui suit.
      final b = hours[s.to].time.add(const Duration(hours: 1));
      final sameDay = a.day == b.day || b.hour == 0;
      return '${day.format(a)} de ${a.hour} h à '
          '${sameDay ? '' : '${day.format(b)} '}'
          '${b.hour == 0 ? 'minuit' : '${b.hour} h'}';
    }

    final max = winds.map((s) => s.kt).reduce(math.max).round();
    final more = winds.length - 2;
    return Container(
      margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: MeteogramPainter.alertColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber, color: Colors.white, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$strongWindText : jusqu\'à $max nœuds',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Vent moyen, ${winds.take(2).map(period).join(', ')}'
                  '${more > 0 ? ' et $more autre${more > 1 ? 's' : ''} fois' : ''}',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MeteogramKey extends StatelessWidget {
  const _MeteogramKey({required this.mode, this.radar = false});
  final SpotMode mode;
  final bool radar;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 11, color: Colors.black87);
    Widget dot(Color c, String t, {bool line = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: line ? 14 : 11,
          height: line ? 3 : 11,
          decoration: BoxDecoration(
            color: c,
            shape: line ? BoxShape.rectangle : BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(t, style: style),
      ],
    );
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (k, t) in const [
          (0, '10–30 %'),
          (1, '30–50 %'),
          (2, '50–70 %'),
          (3, '70–100 %'),
        ])
          dot(MeteogramPainter.cloudGrays[k], t),
        for (final (c, t) in const [
          (MeteogramPainter.rainColor, 'Pluie continue'),
          (MeteogramPainter.showerColor, 'Averses'),
          (MeteogramPainter.snowColor, 'Neige'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 12, height: 11, color: c),
              const SizedBox(width: 4),
              Text(t, style: style),
            ],
          ),
        if (radar) ...[
          dot(MeteogramPainter.radarColor, 'Radar mesuré', line: true),
          dot(
            MeteogramPainter.estimateColor,
            'Radar prolongé (estimation)',
            line: true,
          ),
        ],
        if (mode.showsSnow) ...[
          dot(MeteogramPainter.freezingColor, 'Isotherme 0 °C', line: true),
          dot(
            MeteogramPainter.limitColor,
            'Limite pluie-neige (estimée)',
            line: true,
          ),
        ],
        dot(MeteogramPainter.sunColor, 'Soleil'),
        dot(
          mode == SpotMode.vent
              ? MeteogramPainter.meanWindColor
              : MeteogramPainter.windColor,
          mode == SpotMode.vent
              ? 'Vent moyen (couleurs de la carte)'
              : 'Vent moyen',
          line: true,
        ),
        dot(MeteogramPainter.gustColor, 'Rafales', line: true),
      ],
    );
  }
}

/// Remplissage sous la courbe de température, par tranches de 2 °C :
/// verts au-dessus de 0, bleus clairs en dessous.
Color _tempBand(double t) {
  if (t < 0) {
    const blues = [Color(0xFFBDEFFA), Color(0xFF9EE4F5), Color(0xFF7FD8F0)];
    return blues[math.min(2, (-t - 1) ~/ 2)];
  }
  const greens = [
    Color(0xFF00E676),
    Color(0xFF00D56C),
    Color(0xFF00C462),
    Color(0xFF00B058),
    Color(0xFF009C4E),
    Color(0xFF008844),
  ];
  return greens[math.min(5, t ~/ 2)];
}

class MeteogramPainter extends CustomPainter {
  MeteogramPainter(
    this.h,
    this.px, {
    required this.mode,
    this.sunrises = const [],
    this.sunsets = const [],
    this.fallbackName,
    this.radar = const [],
    DateTime? now,
  }) : now = now ?? DateTime.now();
  final SpotMode mode;
  bool get _windFirst => mode == SpotMode.vent;
  final List<RadarHour?> radar;
  RadarHour? _radar(int i) => i < radar.length ? radar[i] : null;
  final List<HourlyWeather> h;
  final double px;
  final List<DateTime> sunrises;
  final List<DateTime> sunsets;
  final String? fallbackName;
  final DateTime now;

  static const left = 34.0;
  static const headerH = 34.0;
  static const tempH = 130.0;
  static const sunH = 46.0;

  /// Plus haut en mode Neige, pour séparer l'isotherme de la limite
  /// pluie-neige (souvent 150 à 400 m au-dessous).
  double get cloudH => mode.showsSnow ? 180 : 120;

  /// Espace entre deux bandeaux : heures, puis unité du suivant.
  static const _gap = 22.0;

  // Haut de chaque bandeau, dans l'ordre du mode. Le soleil demande 12 px de
  // plus au-dessus de lui pour les heures de lever et de coucher.
  double get tempTop => _windFirst ? sunTop + sunH + _gap : headerH;
  double get sunTop =>
      (_windFirst ? cloudTop + cloudH : tempTop + tempH) + _gap + 12;
  double get cloudTop => (_windFirst ? windTop + windH : sunTop + sunH) + _gap;
  double get windTop => _windFirst ? headerH : cloudTop + cloudH + _gap;
  double get windH => _windFirst ? 200 : 104;

  /// Hauteur totale du dessin.
  static double heightFor(SpotMode mode) {
    final p = MeteogramPainter(const [], 1, mode: mode);
    return (p._windFirst ? p.tempTop + tempH : p.windTop + p.windH) + 18;
  }

  static const sunColor = Color(0xFFF2B800);
  static const windColor = Color(0xFF4FB3F7);
  static const meanWindColor = Color(0xFF37474F);
  static const gustColor = Color(0xFF14968C);

  /// Barres de précipitations : la couleur donne le type, la hauteur
  /// l'intensité. Neige en fuchsia.
  static const snowColor = Color(0xFFE6007E);
  static const rainColor = Color(0xFF1F3BFF);
  static const showerColor = Color(0xFF6EC3F7);

  /// Repères des heures venues du radar : mesurées, puis prolongées.
  static const radarColor = layers.radarColor;
  static const estimateColor = layers.radarEstimateColor;

  /// Nuages façon meteoblue : 4 gris, du moins au plus couvert, pour
  /// 10–30 %, 30–50 %, 50–70 % et 70–100 %.
  static const cloudThresholds = [10.0, 30.0, 50.0, 70.0];
  static const cloudGrays = [
    Color(0xFFDCDCDC),
    Color(0xFFB4B4B4),
    Color(0xFF8A8A8A),
    Color(0xFF5A5A5A),
  ];
  static const freezingColor = Color(0xFF0D47A1);

  /// Limite pluie-neige, et alerte vent.
  static const limitColor = Color(0xFFE65100);
  static const alertColor = Color(0xFFC62828);

  void _text(
    Canvas c,
    String s,
    Offset at, {
    double size = 10,
    Color color = Colors.black87,
    bool center = true,
    FontWeight weight = FontWeight.normal,
    Color? background,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: size,
          color: color,
          fontWeight: weight,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final o = at - Offset(center ? tp.width / 2 : 0, tp.height / 2);
    if (background != null) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(o.dx - 3, o.dy - 1, tp.width + 6, tp.height + 2),
          const Radius.circular(3),
        ),
        Paint()..color = background,
      );
    }
    tp.paint(c, o);
  }

  /// Petit flocon (6 branches), dessiné : la police n'a pas le caractère.
  void _flake(Canvas c, Offset o, double r, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 3; k++) {
      final a = k * math.pi / 3 + math.pi / 2;
      final d = Offset(math.cos(a) * r, math.sin(a) * r);
      c.drawLine(o - d, o + d, p);
    }
  }

  /// Abscisse d'un instant.
  double _xt(DateTime t) =>
      left + (t.difference(h.first.time).inMinutes / 60) * px + px / 2;

  @override
  void paint(Canvas c, Size size) {
    final n = h.length;
    double x(num i) => left + i * px + px / 2;
    final right = left + n * px;
    final panels = [
      (tempTop, tempH),
      (sunTop, sunH),
      (cloudTop, cloudH),
      (windTop, windH),
    ];

    // Fonds blancs, journée en jaune pâle, cadres.
    final frame = Paint()
      ..color = Colors.black38
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final dayPaint = Paint()..color = const Color(0x22FFD400);
    for (final (top, ph) in panels) {
      int? from;
      for (var i = 0; i <= n; i++) {
        final d = i < n && _isDay(i);
        if (d && from == null) from = i;
        if (!d && from != null) {
          c.drawRect(
            Rect.fromLTRB(left + from * px, top, left + i * px, top + ph),
            dayPaint,
          );
          from = null;
        }
      }
    }

    // Jours : séparateurs, noms, heures.
    final dayName = DateFormat('EEEE', 'fr_FR');
    final dayDate = DateFormat('dd.MM', 'fr_FR');
    final sep = Paint()
      ..color = Colors.black45
      ..strokeWidth = 1;
    var dayStart = 0;
    void dayLabel(int a, int b) {
      if (b - a < 5) return;
      final mid = (x(a) + x(b)) / 2;
      _text(c, dayName.format(h[a].time), Offset(mid, 9), size: 11.5);
      _text(c, dayDate.format(h[a].time), Offset(mid, 23), size: 11);
    }

    for (var i = 0; i < n; i++) {
      final t = h[i].time;
      if (i > 0 && t.day != h[i - 1].time.day) {
        final x0 = left + i * px;
        for (final (top, ph) in panels) {
          c.drawLine(Offset(x0, top), Offset(x0, top + ph), sep);
        }
        dayLabel(dayStart, i);
        dayStart = i;
      }
      if (t.hour % 6 == 0) {
        final label = t.hour == 0
            ? DateFormat('EEE', 'fr_FR').format(t)
            : t.hour.toString().padLeft(2, '0');
        for (final (top, ph) in panels) {
          _text(
            c,
            label,
            Offset(x(i), top + ph + 7),
            size: 8.5,
            color: Colors.black54,
          );
        }
      }
    }
    dayLabel(dayStart, n - 1);

    _paintTemperature(c, x, right);
    _paintSun(c, x, right);
    _paintClouds(c, x, right);
    _paintWind(c, x, right);

    for (final (top, ph) in panels) {
      c.drawRect(Rect.fromLTRB(left, top, right, top + ph), frame);
    }

    // Modèles utilisés : nom du premier en haut à gauche, puis un trait
    // violet et le nom du suivant à chaque changement.
    const violet = Color(0xFF7E57C2);
    final fp = Paint()
      ..color = violet
      ..strokeWidth = 1.4;
    String? prev;
    for (var i = 0; i < n; i++) {
      final src = h[i].source ?? (h[i].fromFallback ? fallbackName : null);
      if (src == null || src == prev) continue;
      final xf = left + i * px;
      if (prev != null) {
        c.drawRect(
          Rect.fromLTRB(xf, headerH - 2, right, headerH),
          Paint()..color = violet,
        );
        for (final (top, ph) in panels) {
          c.drawLine(Offset(xf, top), Offset(xf, top + ph), fp);
        }
      }
      _text(
        c,
        src,
        Offset(xf + 4, headerH + 8),
        size: 9,
        color: const Color(0xFF5E35B1),
        center: false,
        weight: FontWeight.bold,
        background: const Color(0xCCFFFFFF),
      );
      prev = src;
    }

    // Maintenant : trait pointillé.
    final xn = _xt(now);
    if (xn > left && xn < right) {
      final dash = Paint()
        ..color = Colors.black
        ..strokeWidth = 1.4;
      for (final (top, ph) in panels) {
        for (var y = top; y < top + ph; y += 7) {
          c.drawLine(
            Offset(xn, y),
            Offset(xn, math.min(y + 4, top + ph)),
            dash,
          );
        }
      }
    }
  }

  bool _isDay(int i) {
    final d = h[i].isDay;
    if (d != null) return d;
    final t = h[i].time.add(const Duration(minutes: 30));
    for (var k = 0; k < sunrises.length && k < sunsets.length; k++) {
      if (t.isAfter(sunrises[k]) && t.isBefore(sunsets[k])) return true;
    }
    return sunrises.isEmpty && t.hour >= 8 && t.hour < 17;
  }

  // ------------------------------------------------------------ Température

  void _paintTemperature(Canvas c, double Function(num) x, double right) {
    final n = h.length;
    final temps = h.map((e) => e.temperature).where((v) => !v.isNaN);
    if (temps.isEmpty) return;
    var tMin = (temps.reduce(math.min) / 2).floor() * 2.0 - 2;
    var tMax = (temps.reduce(math.max) / 2).ceil() * 2.0 + 6;
    if (tMax - tMin < 12) tMax = tMin + 12;
    double yT(double t) => tempTop + tempH * (1 - (t - tMin) / (tMax - tMin));

    // Remplissage sous la courbe, par tranches de 2 °C.
    final curve = Path();
    final under = Path()..moveTo(x(0), tempTop + tempH);
    var started = false;
    for (var i = 0; i < n; i++) {
      final t = h[i].temperature;
      if (t.isNaN) continue;
      if (!started) {
        curve.moveTo(x(i), yT(t));
        started = true;
      } else {
        curve.lineTo(x(i), yT(t));
      }
      under.lineTo(x(i), yT(t));
    }
    under
      ..lineTo(x(n - 1), tempTop + tempH)
      ..close();
    c.save();
    c.clipPath(under);
    for (var t = tMin; t < tMax; t += 2) {
      c.drawRect(
        Rect.fromLTRB(left, yT(t + 2), right, yT(t)),
        Paint()..color = _tempBand(t),
      );
    }
    c.restore();

    // Axe et ligne du 0 °C.
    for (var t = (tMin / 5).ceil() * 5.0; t <= tMax; t += 5) {
      _text(c, '${t.round()}', Offset(left - 12, yT(t)), size: 9.5);
      if (t == 0) {
        final p = Paint()
          ..color = const Color(0xFF1E88E5)
          ..strokeWidth = 1;
        for (var xx = left; xx < right; xx += 6) {
          c.drawLine(Offset(xx, yT(0)), Offset(xx + 3, yT(0)), p);
        }
      }
    }
    _text(
      c,
      '°C',
      Offset(left - 12, tempTop - 6),
      size: 9,
      color: Colors.black54,
    );

    c.drawPath(
      curve,
      Paint()
        ..color = const Color(0xFFD32F2F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );

    // Min et max de chaque jour.
    var a = 0;
    for (var i = 1; i <= n; i++) {
      if (i < n && h[i].time.day == h[a].time.day) continue;
      final idx = [
        for (var k = a; k < i; k++)
          if (!h[k].temperature.isNaN) k,
      ];
      if (idx.length >= 6) {
        final hi = idx.reduce(
          (p, q) => h[p].temperature >= h[q].temperature ? p : q,
        );
        final lo = idx.reduce(
          (p, q) => h[p].temperature <= h[q].temperature ? p : q,
        );
        _text(
          c,
          '${h[hi].temperature.round()}',
          Offset(x(hi), yT(h[hi].temperature) - 9),
          size: 11,
          weight: FontWeight.bold,
        );
        _text(
          c,
          '${h[lo].temperature.round()}',
          Offset(x(lo), yT(h[lo].temperature) + 10),
          size: 11,
          weight: FontWeight.bold,
        );
      }
      a = i;
    }

    // Pictos du ciel toutes les 6 heures, au-dessus de la courbe.
    for (var i = 0; i < n; i++) {
      if (h[i].time.hour % 6 != 2) continue;
      final t = h[i].temperature;
      if (t.isNaN) continue;
      // Au-dessus du plus haut point de la courbe alentour (et du max écrit).
      var near = t;
      for (var k = math.max(0, i - 3); k <= math.min(n - 1, i + 3); k++) {
        if (!h[k].temperature.isNaN) near = math.max(near, h[k].temperature);
      }
      final y = math.max(tempTop + 13, yT(near) - 36);
      _paintSky(c, Offset(x(i), y), h[i], _isDay(i));
    }
  }

  void _paintSky(Canvas c, Offset o, HourlyWeather w, bool day) {
    final code = w.weatherCode;
    final cc = w.cloudCover;
    final cloudy = (code != null && code >= 2) || (!cc.isNaN && cc >= 40);
    final overcast =
        code == 3 || (code != null && code >= 45) || (!cc.isNaN && cc >= 85);
    final rain =
        code != null &&
        ((code >= 51 && code <= 67) ||
            (code >= 80 && code <= 82) ||
            code >= 95);
    final snow =
        code != null &&
        ((code >= 71 && code <= 77) || code == 85 || code == 86);
    final storm = code != null && code >= 95;

    if (!overcast) {
      final so = cloudy ? o + const Offset(-4, -4) : o;
      if (day) {
        final ray = Paint()
          ..color = sunColor
          ..strokeWidth = 1.6;
        for (var k = 0; k < 8; k++) {
          final a = k * math.pi / 4;
          c.drawLine(
            so + Offset(math.cos(a) * 8, math.sin(a) * 8),
            so + Offset(math.cos(a) * 11, math.sin(a) * 11),
            ray,
          );
        }
        c.drawCircle(so, 6, Paint()..color = const Color(0xFFFFD400));
      } else {
        final moon = Path()
          ..addOval(Rect.fromCircle(center: so, radius: 7))
          ..fillType = PathFillType.evenOdd;
        final cut = Path()
          ..addOval(
            Rect.fromCircle(center: so + const Offset(4, -3), radius: 6),
          );
        final crescent = Path.combine(PathOperation.difference, moon, cut);
        c.drawPath(crescent, Paint()..color = Colors.white);
        c.drawPath(
          crescent,
          Paint()
            ..color = Colors.black87
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }
    if (cloudy || overcast || rain || snow) {
      final co = o + const Offset(3, 3);
      final fill = Paint()
        ..color = overcast ? const Color(0xFFCFD8DC) : Colors.white;
      final line = Paint()
        ..color = const Color(0xFF546E7A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      final cloud = Path()
        ..addOval(Rect.fromCircle(center: co + const Offset(-6, 2), radius: 5))
        ..addOval(Rect.fromCircle(center: co + const Offset(1, -2), radius: 7))
        ..addOval(Rect.fromCircle(center: co + const Offset(7, 2), radius: 5))
        ..addRect(Rect.fromLTRB(co.dx - 6, co.dy + 1, co.dx + 7, co.dy + 7));
      final merged = Path.combine(PathOperation.union, cloud, Path());
      c.drawPath(merged, fill);
      c.drawPath(merged, line);
      if (rain) {
        final drop = Paint()
          ..color = const Color(0xFF2A00FA)
          ..strokeWidth = 1.6;
        for (final dx in [-4.0, 1.0, 6.0]) {
          c.drawLine(co + Offset(dx, 10), co + Offset(dx - 2, 15), drop);
        }
      }
      if (snow) {
        for (final dx in [-4.0, 1.0, 6.0]) {
          c.drawCircle(co + Offset(dx, 12), 1.6, Paint()..color = snowColor);
        }
      }
      if (storm) {
        final bolt = Path()
          ..moveTo(co.dx + 1, co.dy + 7)
          ..lineTo(co.dx - 2, co.dy + 13)
          ..lineTo(co.dx + 1, co.dy + 13)
          ..lineTo(co.dx - 1, co.dy + 18)
          ..lineTo(co.dx + 4, co.dy + 11)
          ..lineTo(co.dx + 1, co.dy + 11)
          ..close();
        c.drawPath(bolt, Paint()..color = const Color(0xFFFFB300));
      }
    }
  }

  // ------------------------------------------------------------------ Soleil

  void _paintSun(Canvas c, double Function(num) x, double right) {
    final n = h.length;
    double yS(double m) => sunTop + sunH * (1 - m / 60);
    final grid = Paint()
      ..color = Colors.black12
      ..strokeWidth = 1;
    c.drawLine(Offset(left, yS(30)), Offset(right, yS(30)), grid);
    for (final m in [0, 30, 60]) {
      _text(c, '$m', Offset(left - 12, yS(m.toDouble())), size: 9);
    }
    _text(
      c,
      'soleil',
      Offset(2, sunTop - 9),
      size: 8.5,
      color: Colors.black54,
      center: false,
    );
    final bar = Paint()..color = sunColor;
    for (var i = 0; i < n; i++) {
      final m = h[i].sunshine;
      if (m.isNaN || m < 1) continue;
      c.drawRect(
        Rect.fromLTRB(
          left + i * px + 0.6,
          yS(math.min(60, m)),
          left + (i + 1) * px - 0.6,
          sunTop + sunH,
        ),
        bar,
      );
    }
    // Lever et coucher.
    final hm = DateFormat('HH:mm');
    final last = h.last.time;
    const brown = Color(0xFF7A5A00);
    // Petit triangle (lever vers le haut, coucher vers le bas) et l'heure.
    void mark(DateTime t, bool up) {
      final xx = _xt(t);
      if (t.isBefore(h.first.time) || t.isAfter(last) || xx < left + 30) {
        return;
      }
      final y = sunTop - 8;
      final tri = Path()
        ..moveTo(xx - 18, up ? y + 4 : y - 4)
        ..lineTo(xx - 14, up ? y - 4 : y + 4)
        ..lineTo(xx - 10, up ? y + 4 : y - 4)
        ..close();
      c.drawPath(tri, Paint()..color = brown);
      _text(
        c,
        hm.format(t),
        Offset(xx - 7, y),
        size: 9,
        color: brown,
        center: false,
      );
    }

    for (final t in sunrises) {
      mark(t, true);
    }
    for (final t in sunsets) {
      mark(t, false);
    }
    // Total de soleil de chaque journée, écrit le soir.
    var a = 0;
    for (var i = 1; i <= n; i++) {
      if (i < n && h[i].time.day == h[a].time.day) continue;
      final ms = [for (var k = a; k < i; k++) h[k].sunshine]
          .where((v) => !v.isNaN);
      final evening = [
        for (var k = a; k < i; k++)
          if (h[k].time.hour == 20) k,
      ];
      if (ms.isNotEmpty && evening.isNotEmpty) {
        final tot = ms.fold<double>(0, (p, q) => p + q).round();
        _text(
          c,
          '${tot ~/ 60} h ${(tot % 60).toString().padLeft(2, '0')}',
          Offset(x(evening.first), sunTop + sunH / 2),
          size: 9.5,
          color: brown,
          weight: FontWeight.bold,
        );
      }
      a = i;
    }
  }

  // -------------------------------------------------------- Nuages et pluie

  void _paintClouds(Canvas c, double Function(num) x, double right) {
    final n = h.length;
    const maxKm = 10.0;
    double yA(double km) => cloudTop + cloudH * (1 - km / maxKm);
    // Limites entre niveaux : à mi-chemin des altitudes voisines.
    final bounds = <double>[0];
    for (var k = 0; k < cloudLevelsKm.length - 1; k++) {
      bounds.add((cloudLevelsKm[k] + cloudLevelsKm[k + 1]) / 2);
    }
    bounds.add(maxKm);
    // Nuages : un champ continu, interpolé entre les heures et les niveaux
    // d'altitude, puis découpé en 4 gris (10, 30, 50, 70 %) : des contours
    // arrondis comme sur meteoblue plutôt que des cases.
    double cloudAt(double hour, double km) {
      final i0 = hour.floor().clamp(0, n - 1), i1 = (i0 + 1).clamp(0, n - 1);
      final ft = (hour - i0).clamp(0.0, 1.0);
      double atHour(int i) {
        final lv = h[i].cloudLevels;
        if (lv.isEmpty) return 0;
        double v(int k) =>
            k < lv.length && !lv[k].isNaN ? lv[k].clamp(0, 100).toDouble() : 0;
        const lk = cloudLevelsKm;
        if (km <= lk.first) return v(0);
        for (var k = 0; k < lk.length - 1; k++) {
          if (km <= lk[k + 1]) {
            final f = (km - lk[k]) / (lk[k + 1] - lk[k]);
            return v(k) * (1 - f) + v(k + 1) * f;
          }
        }
        // Au-dessus du dernier niveau : s'efface jusqu'à 10 km.
        final f = ((km - lk.last) / (maxKm - lk.last)).clamp(0.0, 1.0);
        return v(lk.length - 1) * (1 - f);
      }

      return atHour(i0) * (1 - ft) + atHour(i1) * ft;
    }

    int cls(double v) {
      var k = -1;
      for (var s = 0; s < cloudThresholds.length; s++) {
        if (v >= cloudThresholds[s]) k = s;
      }
      return k;
    }

    const step = 2.0;
    final paints = [for (final g in cloudGrays) Paint()..color = g];
    for (var y = cloudTop; y < cloudTop + cloudH; y += step) {
      final km = maxKm * (1 - (y + step / 2 - cloudTop) / cloudH);
      var runStart = left;
      var runCls = -1;
      for (var xx = left; xx <= right; xx += step) {
        final k = xx >= right
            ? -1
            : cls(cloudAt((xx + step / 2 - left) / px - 0.5, km));
        if (k != runCls) {
          if (runCls >= 0) {
            c.drawRect(
              Rect.fromLTRB(runStart, y, xx + 0.3, y + step + 0.3),
              paints[runCls],
            );
          }
          runStart = xx;
          runCls = k;
        }
      }
    }
    for (final km in [0, 2, 4, 6, 8]) {
      _text(c, '$km', Offset(right + 9, yA(km.toDouble())), size: 9);
    }
    _text(
      c,
      'km',
      Offset(right + 9, cloudTop - 6),
      size: 8.5,
      color: Colors.black54,
    );

    // Précipitations en barres : la hauteur donne l'intensité (mm/h), la
    // couleur le type. Pluie continue, averses puis neige empilées.
    // Heures du radar : sa pluie remplace la prévision ; le type (pluie ou
    // neige) reste celui du modèle, le radar ne mesurant que l'intensité.
    final totals = [
      for (final (i, e) in h.indexed)
        _radar(i)?.mm ??
            (e.precipitation.isNaN
                ? double.nan
                : _orZero(e.rainWater) + e.showerWater + _orZero(e.snowWater)),
    ];
    final ok = totals.where((v) => !v.isNaN);
    final rMax = math.max(
      4.0,
      ok.isEmpty ? 0.0 : ok.reduce(math.max).ceilToDouble(),
    );
    double yR(double r) => cloudTop + cloudH * (1 - math.min(r, rMax) / rMax);
    for (var i = 0; i < n; i++) {
      final w = h[i];
      if (totals[i].isNaN || totals[i] < 0.1) continue;
      final x0 = left + i * px + 0.8;
      final x1 = left + (i + 1) * px - 0.8;
      final r = _radar(i);
      final share = r == null ? 0.0 : _snowShare(w);
      // Estimation : barres plus pâles.
      final alpha = r != null && r.estimate ? 0.5 : 1.0;
      var base = 0.0;
      for (final (v, col)
          in r != null
              ? [(r.mm * (1 - share), rainColor), (r.mm * share, snowColor)]
              : [
                  (_orZero(w.rainWater), rainColor),
                  (w.showerWater, showerColor),
                  (_orZero(w.snowWater), snowColor),
                ]) {
        if (v < 0.02) continue;
        c.drawRect(
          Rect.fromLTRB(x0, yR(base + v), x1, yR(base)),
          Paint()..color = col.withValues(alpha: alpha),
        );
        base += v;
      }
    }

    if (mode.showsSnow) {
      // Limite d'abord : là où les deux se touchent, l'isotherme reste lisible.
      _paintAltitude(
        c,
        x,
        right,
        yA,
        rainSnowLimits(h),
        limitColor,
        below: true,
      );
      _paintAltitude(c, x, right, yA, [
        for (final w in h) w.freezingLevel,
      ], freezingColor);
      _paintDailySnow(c, x);
    }
    for (final r in [0.0, rMax / 2, rMax]) {
      _text(
        c,
        r == r.roundToDouble() ? '${r.round()}' : r.toStringAsFixed(1),
        Offset(left - 12, yR(r)),
        size: 9,
        color: const Color(0xFF2A00FA),
      );
    }
    _paintRadarStrip(c);
    _text(
      c,
      'mm/h',
      Offset(2, cloudTop - 9),
      size: 8.5,
      color: const Color(0xFF2A00FA),
      center: false,
    );
  }

  /// Une altitude (isotherme 0 °C, limite pluie-neige) heure par heure, sur
  /// l'échelle en km du bandeau des nuages, et sa valeur vers midi chaque
  /// jour : au-dessus du trait, ou au-dessous ([below]).
  void _paintAltitude(
    Canvas c,
    double Function(num) x,
    double right,
    double Function(double) yA,
    List<double> meters,
    Color color, {
    bool below = false,
  }) {
    double y(double m) => yA((m / 1000).clamp(0, 10));
    final line = Path();
    var started = false;
    for (final (i, m) in meters.indexed) {
      if (m.isNaN) {
        started = false;
        continue;
      }
      started ? line.lineTo(x(i), y(m)) : line.moveTo(x(i), y(m));
      started = true;
    }
    c.save();
    c.clipRect(Rect.fromLTRB(left, cloudTop, right, cloudTop + cloudH));
    for (final (col, w) in [(Colors.white, 4.5), (color, 2.2)]) {
      c.drawPath(
        line,
        Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeJoin = StrokeJoin.round,
      );
    }
    c.restore();
    for (final (i, m) in meters.indexed) {
      if (h[i].time.hour != 13 || m.isNaN) continue;
      // Près du bord, l'étiquette reste dans le bandeau.
      final at = (y(m) + (below ? 11 : -9)).clamp(
        cloudTop + 8,
        cloudTop + cloudH - 8,
      );
      _text(
        c,
        '${(m / 100).round() * 100} m',
        Offset(x(i), at),
        size: 9.5,
        color: color,
        weight: FontWeight.bold,
        background: const Color(0xDDFFFFFF),
      );
    }
    if (!below && meters.every((m) => m.isNaN)) {
      _text(
        c,
        'isotherme 0 °C non fournie',
        Offset(left + 6, cloudTop + 9),
        size: 9,
        color: Colors.black54,
        center: false,
      );
    }
  }

  /// Neige fraîche de chaque jour, en haut du bandeau des nuages.
  void _paintDailySnow(Canvas c, double Function(num) x) {
    final n = h.length;
    var a = 0;
    for (var i = 1; i <= n; i++) {
      if (i < n && h[i].time.day == h[a].time.day) continue;
      var cm = 0.0;
      for (var k = a; k < i; k++) {
        final w = h[k];
        if (!w.snowfall.isNaN) {
          cm += w.snowfall;
        } else if (!w.snowWater.isNaN) {
          cm += w.snowWater * snowCmPerMm;
        }
      }
      if (cm >= 0.5 && i - a >= 5) {
        final mid = (x(a) + x(i - 1)) / 2;
        _text(
          c,
          '${cm < 1.5 ? '1' : cm.round()} cm',
          Offset(mid + 6, cloudTop + 10),
          size: 11,
          color: snowColor,
          weight: FontWeight.bold,
          background: const Color(0xDDFFFFFF),
        );
        _flake(c, Offset(mid - 20, cloudTop + 10), 5, snowColor);
      }
      a = i;
    }
  }

  /// Bande au-dessus des nuages : bleu sur les heures mesurées par le radar,
  /// orange sur les heures où il est prolongé, avec leur nom.
  void _paintRadarStrip(Canvas c) {
    var i = 0;
    var cursor =
        0.0; // fin du dernier nom écrit : les noms ne se chevauchent pas
    while (i < h.length) {
      final r = _radar(i);
      if (r == null) {
        i++;
        continue;
      }
      var j = i;
      while (j + 1 < h.length && _radar(j + 1)?.estimate == r.estimate) {
        j++;
      }
      final col = r.estimate ? estimateColor : radarColor;
      final x0 = left + i * px, x1 = left + (j + 1) * px;
      c.drawRect(
        Rect.fromLTRB(x0, cloudTop - 5, x1, cloudTop - 1),
        Paint()..color = col,
      );
      final name = r.estimate ? 'estimé' : 'radar';
      final at = math.max(x0, cursor + 5);
      cursor = at + name.length * 5.2;
      _text(
        c,
        name,
        Offset(at, cloudTop - 12),
        size: 8.5,
        color: col,
        weight: FontWeight.bold,
        center: false,
      );
      i = j + 1;
    }
  }

  /// Part de neige pour la pluie du radar : celle du modèle s'il prévoit des
  /// précipitations, sinon d'après la température.
  static double _snowShare(HourlyWeather w) {
    if (!w.precipitation.isNaN && w.precipitation > 0) return w.snowShare;
    final t = w.temperature;
    if (t.isNaN) return 0;
    return t <= 0 ? 1 : (t >= 2 ? 0 : 1 - t / 2);
  }

  // -------------------------------------------------------------------- Vent

  void _paintWind(Canvas c, double Function(num) x, double right) {
    final n = h.length;
    double kn(double v) => v / kmhPerKnot;
    final gusts = h.map((e) => e.windGusts).where((v) => !v.isNaN).map(kn);
    final speeds = h.map((e) => e.windSpeed).where((v) => !v.isNaN).map(kn);
    final top = [...gusts, ...speeds].fold<double>(10, math.max);
    final wMax = math.max(15.0, (top / 5).ceil() * 5.0 + 5);
    // En haut : les flèches ; en mode vent, aussi le nom du modèle au-dessus
    // et la direction en lettres dessous.
    final arrowY = windTop + (_windFirst ? 27 : 11);
    final plotTop = windTop + (_windFirst ? 50 : 22);
    final plotH = windTop + windH - plotTop;
    double yW(double v) => plotTop + plotH * (1 - v / wMax);
    final step = wMax <= 20 ? 5 : (wMax <= 40 ? 10 : 20);
    for (var v = 0; v <= wMax; v += step) {
      _text(c, '$v', Offset(left - 12, yW(v.toDouble())), size: 9);
    }
    if (_windFirst) {
      final grid = Paint()
        ..color = Colors.black12
        ..strokeWidth = 1;
      for (var v = step; v <= wMax; v += step) {
        final y = yW(v.toDouble());
        c.drawLine(Offset(left, y), Offset(right, y), grid);
      }
      // Vent moyen heure par heure, aux couleurs de la couche Vent.
      for (var i = 0; i < n; i++) {
        final v = h[i].windSpeed;
        if (v.isNaN) continue;
        c.drawRect(
          Rect.fromLTRB(
            left + i * px,
            yW(kn(v)),
            left + (i + 1) * px + 0.3,
            windTop + windH,
          ),
          Paint()
            ..color =
                layers.colorFor(WeatherField.wind, v) ??
                layers.windScale.first.$2.withValues(alpha: 0.35),
        );
      }
    }
    // Alerte vent : heures au-dessus de 25 nœuds de vent moyen.
    for (final s in strongWinds(h)) {
      final x0 = left + s.from * px, x1 = left + (s.to + 1) * px;
      c.drawRect(
        Rect.fromLTRB(x0, windTop, x1, windTop + windH),
        Paint()..color = alertColor.withValues(alpha: 0.16),
      );
      c.drawRect(
        Rect.fromLTRB(x0, windTop - 4, x1, windTop),
        Paint()..color = alertColor,
      );
    }
    _text(
      c,
      'nœuds',
      Offset(2, windTop - 9),
      size: 8.5,
      color: Colors.black54,
      center: false,
    );

    Path line(double Function(HourlyWeather) f) {
      final p = Path();
      var started = false;
      for (var i = 0; i < n; i++) {
        final v = f(h[i]);
        if (v.isNaN) {
          started = false;
          continue;
        }
        if (!started) {
          p.moveTo(x(i), yW(kn(v)));
          started = true;
        } else {
          p.lineTo(x(i), yW(kn(v)));
        }
      }
      return p;
    }

    c.drawPath(
      line((e) => e.windGusts),
      Paint()
        ..color = gustColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _windFirst ? 2.6 : 1.8,
    );
    c.drawPath(
      line((e) => e.windSpeed),
      Paint()
        ..color = _windFirst ? meanWindColor : windColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = _windFirst ? 1.6 : 3,
    );

    if (_windFirst) {
      // Plus forte rafale de chaque jour.
      var a = 0;
      for (var i = 1; i <= n; i++) {
        if (i < n && h[i].time.day == h[a].time.day) continue;
        final idx = [
          for (var k = a; k < i; k++)
            if (!h[k].windGusts.isNaN) k,
        ];
        if (idx.length >= 5) {
          final k = idx.reduce(
            (p, q) => h[p].windGusts >= h[q].windGusts ? p : q,
          );
          final v = kn(h[k].windGusts);
          _text(
            c,
            '${v.round()}',
            Offset(x(k), yW(v) - 9),
            size: 12,
            color: gustColor,
            weight: FontWeight.bold,
            background: const Color(0xDDFFFFFF),
          );
        }
        a = i;
      }
    }

    // Flèches toutes les 3 heures : vers où va le vent.
    final ap = Paint()..color = Colors.black;
    for (var i = 0; i < n; i++) {
      if (h[i].time.hour % 3 != 0) continue;
      final d = h[i].windDirection;
      if (d.isNaN) continue;
      c.save();
      c.translate(x(i), arrowY);
      c.rotate((d + 180) * math.pi / 180);
      c.drawLine(
        const Offset(0, 7),
        const Offset(0, -3),
        ap..strokeWidth = 1.8,
      );
      c.drawPath(
        Path()
          ..moveTo(0, -8)
          ..lineTo(4, -1)
          ..lineTo(-4, -1)
          ..close(),
        ap,
      );
      c.restore();
      // D'où vient le vent, en lettres.
      if (_windFirst && h[i].time.hour % 6 == 0) {
        _text(
          c,
          windDirectionName(d),
          Offset(x(i), arrowY + 15),
          size: 9,
          color: Colors.black87,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant MeteogramPainter old) =>
      old.h != h ||
      old.px != px ||
      old.mode != mode ||
      old.fallbackName != fallbackName ||
      old.radar != radar;

  static double _orZero(double v) => v.isNaN ? 0 : v;
}
