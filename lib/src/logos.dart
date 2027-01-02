import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Logos du météogramme, de la météo en 3D et de la face, choisis par François
/// le 2 janvier 2027. Dessinés dans un carré de 48, à la taille voulue.
enum ViewLogo {
  gram(_gram),
  meteo3d(_meteo3d),
  face(_face);

  const ViewLogo(this._draw);
  final void Function(Canvas c) _draw;
}

class LogoIcon extends StatelessWidget {
  const LogoIcon(this.logo, {super.key, this.size = 24});
  final ViewLogo logo;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _LogoPainter(logo));
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.logo);
  final ViewLogo logo;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    logo._draw(canvas);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.logo != logo;
}

const _white = Color(0xFFFFFFFF);
const _blue = Color(0xFF4FA3FF);
const _shade = Color(0xFF7FB2EA);
const _sunYellow = Color(0xFFFFD400);
const _red = Color(0xFFFF6250);
const _night = Color(0xFF0A2540);

Paint _fill(Color c) => Paint()..color = c;

void _shape(Canvas c, Color color, List<(double, double)> points) => c.drawPath(
  Path()..addPolygon([for (final (x, y) in points) Offset(x, y)], true),
  _fill(color),
);

void _sun(Canvas c, Offset at, double r) {
  final ray = Paint()
    ..color = _sunYellow
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round;
  for (var i = 0; i < 8; i++) {
    final d = Offset.fromDirection(i * math.pi / 4);
    c.drawLine(at + d * (r + 1.8), at + d * (r + 4.6), ray);
  }
  c.drawCircle(at, r, _fill(_sunYellow));
}

void _cloud(Canvas c, Offset at, double scale) {
  Offset p(double x, double y) => at + Offset(x, y) * scale;
  Radius r(double v) => Radius.circular(v * scale);
  final start = p(6, 16);
  c.drawPath(
    Path()
      ..moveTo(start.dx, start.dy)
      ..arcToPoint(p(5.4, 5.1), radius: r(5.5))
      ..arcToPoint(p(19.6, 6.4), radius: r(7.5))
      ..arcToPoint(p(19.5, 16), radius: r(5))
      ..close(),
    _fill(_white),
  );
}

/// Soleil, nuage et barres de pluie.
void _gram(Canvas c) {
  _sun(c, const Offset(33, 11), 5);
  _cloud(c, const Offset(5, 7), 1.15);
  for (final (x, y) in const [
    (6.0, 36.0),
    (15.0, 30.0),
    (24.0, 33.0),
    (33.0, 38.0),
  ]) {
    c.drawRRect(
      RRect.fromLTRBR(x, y, x + 6, 45, const Radius.circular(1.6)),
      _fill(_blue),
    );
  }
}

/// Soleil et nuage sur « 3D ».
void _meteo3d(Canvas c) {
  _sun(c, const Offset(35, 9.5), 4);
  _cloud(c, const Offset(8, 2), 1.15);
  void text(Color color, double x, double y) {
    final t = TextPainter(
      text: TextSpan(
        text: '3D',
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: 25,
          fontWeight: FontWeight.w900,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final line = t.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    t
      ..paint(c, Offset(x - t.width / 2, y - line))
      ..dispose();
  }

  text(const Color(0xFF2F6FC0), 25.8, 45);
  text(_white, 24, 43.5);
}

/// Montagne et boussole.
void _face(Canvas c) {
  _shape(c, _white, const [(4, 42), (22, 8), (27, 16), (31, 13), (45, 42)]);
  _shape(c, _shade, const [
    (22, 8),
    (27, 16),
    (31, 13),
    (45, 42),
    (27, 42),
    (22, 32),
    (26, 24),
  ]);
  const centre = Offset(36, 13);
  c
    ..drawCircle(centre, 11, _fill(_night))
    ..drawCircle(
      centre,
      11,
      Paint()
        ..color = _white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  _shape(c, _red, const [(36, 4.5), (40, 13), (32, 13)]);
  _shape(c, _white, const [(36, 21.5), (40, 13), (32, 13)]);
}
