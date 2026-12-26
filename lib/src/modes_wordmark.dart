import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'spot_brand.dart';

/// Noms des trois modes dessinés pour leur tuto : « Spot » dans les lettres du
/// logo, la suite construite avec les mêmes ronds et la même épaisseur.
///
/// Unité et repère du logo : y vers le haut, ligne de base à 0.
const _stem = 314.0; // épaisseur des traits
const _wide = 1094.0; // largeur d'un rond
const _mid = 546.0; // milieu des ronds
const _left = 49.0, _top = 1497.0, _bottom = -408.0;

/// Haut du mot et bas du p : le milieu est aussi celui des ronds, là où
/// « Spotidien » passe du blanc au noir.
const _half = (_top + _bottom) / 2;

/// Hauteur de l'image rapportée à sa largeur, la même pour les trois noms.
const wordmarkAspect = (_top - _bottom) / _span;
const _span = 10200.0;

const wordmarkYellow = spotYellow;
const wordmarkBlue = Color(0xFF1E7BFF);
const wordmarkSea = Color(0xFF19C3D6);

Path _rect(double l, double b, double r, double t) =>
    Path()..addRect(Rect.fromLTRB(l, b, r, t));

Path _join(Path a, Path b) => Path.combine(PathOperation.union, a, b);
Path _cut(Path a, Path b) => Path.combine(PathOperation.difference, a, b);

/// Le rond du o et du p, son bord gauche en [x].
Path _ring(double x) => Path()
  ..fillType = PathFillType.evenOdd
  ..addOval(Rect.fromLTRB(x, -20, x + _wide, 1112))
  ..addOval(Rect.fromLTRB(x + _stem, 294, x + 780, 798));

/// Chaque lettre rend son dessin et sa largeur.
typedef _Glyph = (Path, double);

_Glyph _i(double x) => (
  _rect(
    x,
    0,
    x + _stem,
    1000,
  )..addOval(Rect.fromCircle(center: Offset(x + _stem / 2, 1310), radius: 187)),
  _stem,
);

_Glyph _d(double x) =>
    (_join(_ring(x), _rect(x + 780, _mid, x + _wide, _top)), _wide);

_Glyph _n(double x) => (
  _join(
    _cut(_ring(x), _rect(x - 9, -30, x + _wide + 9, _mid)),
    _rect(x, 0, x + _stem, _mid + 1)
      ..addRect(Rect.fromLTRB(x + 780, 0, x + _wide, _mid + 1)),
  ),
  _wide,
);

_Glyph _e(double x) => (
  _join(
    _cut(_ring(x), _rect(x + _wide / 2, 294, x + _wide + 9, 452)),
    _rect(x + 200, 452, x + _wide - 8, 636),
  ),
  _wide,
);

_Glyph _g(double x) => (
  _join(
    _ring(x),
    Path()
      ..moveTo(x + _wide, _mid)
      ..lineTo(x + _wide, -70)
      ..arcToPoint(
        Offset(x + _wide - 338, _bottom),
        radius: const Radius.circular(338),
        clockwise: false,
      )
      ..lineTo(x + 130, _bottom)
      ..lineTo(x + 130, -140)
      ..lineTo(x + 700, -140)
      ..arcToPoint(Offset(x + 780, -60), radius: const Radius.circular(80))
      ..lineTo(x + 780, _mid)
      ..close(),
  ),
  _wide,
);

_Glyph _v(double x) => (
  Path()
    ..moveTo(x, 1090)
    ..lineTo(x + 345, 1090)
    ..lineTo(x + 585, 430)
    ..lineTo(x + 825, 1090)
    ..lineTo(x + 1170, 1090)
    ..lineTo(x + 755, 0)
    ..lineTo(x + 415, 0)
    ..close(),
  1170,
);

/// Le t du logo, dont le bord gauche est à 3704.
_Glyph _t(double x) => (spotLetters.last.shift(Offset(x - 3704, 0)), 828);

/// « Spot » puis les lettres données, chacune avec l'espace qui la précède.
Path _word(List<(double, _Glyph Function(double))> rest) {
  var all = spotLetters.reduce(_join);
  var x = 4532.0; // bord droit du t
  for (final (gap, glyph) in rest) {
    final (path, width) = glyph(x + gap);
    all = _join(all, path);
    x += gap + width;
  }
  // Centré dans la largeur commune.
  return all.shift(Offset((_span - (x - _left)) / 2 - _left, 0));
}

final _words = <SpotMode, Path>{};

Path _wordOf(SpotMode m) => _words.putIfAbsent(
  m,
  () => _word(switch (m) {
    SpotMode.simple => [(140, _i), (130, _d), (170, _i), (130, _e), (120, _n)],
    SpotMode.neige => [(430, _n), (130, _e), (130, _i), (130, _g), (120, _e)],
    SpotMode.vent => [(430, _v), (60, _e), (120, _n), (90, _t)],
  }),
);

/// Dessine le nom de [mode] dans toute la largeur donnée. [time], en
/// secondes, fait tourner les rayons et avancer les vagues.
class WordmarkPainter extends CustomPainter {
  const WordmarkPainter(this.mode, this.time);
  final SpotMode mode;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / _span;
    final word = _wordOf(mode);
    canvas
      ..save()
      ..scale(scale, -scale)
      ..translate(0, -_top);
    switch (mode) {
      case SpotMode.simple:
        // Coupé à mi-hauteur : blanc sur noir, puis noir sur une bande blanche
        // qui va d'un bord à l'autre de l'écran.
        const far = 99999.0;
        const top = Rect.fromLTRB(-far, _half, far, far);
        const low = Rect.fromLTRB(-far, _bottom - 150, far, _half);
        final white = Paint()..color = Colors.white;
        canvas
          ..drawRect(low, white)
          ..save()
          ..clipRect(top)
          ..drawPath(word, white)
          ..restore()
          ..save()
          ..clipRect(low)
          ..drawPath(word, Paint()..color = Colors.black)
          ..restore();
      case SpotMode.neige:
        canvas.clipPath(word);
        _rays(canvas);
      case SpotMode.vent:
        canvas.clipPath(word);
        _waves(canvas);
    }
    canvas.restore();
  }

  /// Rayons du soleil du logo, jaunes et bleus en alternance.
  void _rays(Canvas canvas) {
    const n = 44, far = 12000.0;
    // Soleil sous le mot : les rayons restent larges dans les lettres.
    const c = Offset(_span * 0.5, -2600);
    canvas.drawRect(
      const Rect.fromLTRB(0, _bottom, _span, _top),
      Paint()..color = wordmarkBlue,
    );
    final rays = Path();
    for (var i = 0; i < n; i++) {
      final a = time * 0.05 + i * 2 * math.pi / n;
      const half = math.pi / (2 * n);
      rays
        ..moveTo(c.dx, c.dy)
        ..lineTo(
          c.dx + far * math.cos(a - half),
          c.dy + far * math.sin(a - half),
        )
        ..lineTo(
          c.dx + far * math.cos(a + half),
          c.dy + far * math.sin(a + half),
        )
        ..close();
    }
    canvas.drawPath(rays, Paint()..color = wordmarkYellow);
  }

  /// Vagues poussées par le vent, blanches et turquoise en alternance.
  void _waves(Canvas canvas) {
    const pitch = 420.0, length = 2300.0, height = 95.0;
    canvas.drawRect(
      const Rect.fromLTRB(0, _bottom, _span, _top),
      Paint()..color = Colors.white,
    );
    double y(double x) =>
        height * math.sin((x / length - time * 0.22) * 2 * math.pi);
    final sea = Path();
    for (var b = _bottom - pitch; b < _top + pitch; b += pitch) {
      sea.moveTo(0, b + y(0));
      for (var x = 100.0; x <= _span; x += 100) {
        sea.lineTo(x, b + y(x));
      }
      for (var x = _span; x >= 0; x -= 100) {
        sea.lineTo(x, b + pitch / 2 + y(x));
      }
      sea.close();
    }
    canvas.drawPath(sea, Paint()..color = wordmarkSea);
  }

  @override
  bool shouldRepaint(WordmarkPainter old) =>
      old.mode != mode || (old.time != time && mode != SpotMode.simple);
}
