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

/// Milieu entre le haut du mot et le bas du p, qui est aussi celui des ronds :
/// là où les couleurs de « Spot neige » et « Spot vent » s'inversent.
const _half = (_top + _bottom) / 2;

/// Hauteur de l'image rapportée à sa largeur, la même pour les trois noms.
const wordmarkAspect = (_top - _bottom) / _span;
const _span = 10200.0;

const _blue = Color(0xFF1E7BFF);

/// Soleil à la place du point des i de « Spotidien ».
const _sunRadius = 245.0, _sunY = 1290.0;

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

/// Un i dont le point sera un soleil.
_Glyph _iSun(double x) => (_rect(x, 0, x + _stem, 980), _stem);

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

/// Un nom de mode, et les centres de ses soleils.
typedef _Word = (Path, List<Offset>);

/// « Spot » puis les lettres données, chacune avec l'espace qui la précède.
_Word _word(List<(double, _Glyph Function(double))> rest) {
  var all = spotLetters.reduce(_join);
  final suns = <Offset>[];
  var x = 4532.0; // bord droit du t
  for (final (gap, glyph) in rest) {
    final (path, width) = glyph(x + gap);
    all = _join(all, path);
    if (glyph == _iSun) suns.add(Offset(x + gap + _stem / 2, _sunY));
    x += gap + width;
  }
  // Centré dans la largeur commune.
  final shift = Offset((_span - (x - _left)) / 2 - _left, 0);
  return (all.shift(shift), [for (final s in suns) s + shift]);
}

final _words = <SpotMode, _Word>{};

_Word _wordOf(SpotMode m) => _words.putIfAbsent(
  m,
  () => _word(switch (m) {
    SpotMode.simple => [
      (190, _iSun),
      (150, _d),
      (220, _iSun),
      (150, _e),
      (120, _n),
    ],
    SpotMode.neige => [(430, _n), (130, _e), (130, _i), (130, _g), (120, _e)],
    SpotMode.vent => [(430, _v), (60, _e), (120, _n), (90, _t)],
  }),
);

/// Dessine le nom de [mode] dans toute la largeur donnée.
class WordmarkPainter extends CustomPainter {
  const WordmarkPainter(this.mode, {this.fullWidth = true});
  final SpotMode mode;

  /// Les bandes partent du bord gauche de l'écran, et non du début du nom.
  final bool fullWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / _span;
    final (word, suns) = _wordOf(mode);
    canvas
      ..save()
      ..scale(scale, -scale)
      ..translate(0, -_top);
    switch (mode) {
      case SpotMode.simple:
        // Comme le logo : lettres blanches, soleils jaunes.
        canvas.drawPath(word, Paint()..color = Colors.white);
      case SpotMode.neige:
        _halves(canvas, word, letters: _blue, band: Colors.white);
      case SpotMode.vent:
        _halves(canvas, word, letters: Colors.white, band: _blue);
    }
    canvas.restore();
    for (final s in suns) {
      paintSpotSun(
        canvas,
        Rect.fromCircle(
          center: Offset(s.dx, _top - s.dy) * scale,
          radius: _sunRadius * scale,
        ),
      );
    }
  }

  /// Nom coupé à mi-hauteur : [letters] sur [band] en haut, l'inverse en bas.
  void _halves(
    Canvas canvas,
    Path word, {
    required Color letters,
    required Color band,
  }) {
    const far = 99999.0, margin = 150.0;
    final left = fullWidth ? -far : -500.0;
    final low = Rect.fromLTRB(left, _bottom - margin, far, _half);
    canvas
      ..drawRect(
        Rect.fromLTRB(left, _bottom - margin, far, _top + margin),
        Paint()..color = band,
      )
      ..drawPath(word, Paint()..color = letters)
      ..clipRect(low)
      ..drawRect(low, Paint()..color = letters)
      ..drawPath(word, Paint()..color = band);
  }

  @override
  bool shouldRepaint(WordmarkPainter old) =>
      old.mode != mode || old.fullWidth != fullWidth;
}
