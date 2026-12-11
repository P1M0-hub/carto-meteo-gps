import 'package:material_ui/material_ui.dart';

/// Logo « Spot. » : texte blanc très épais (Inter Display Black), S un peu
/// plus dense, gros point jaune. Le point garde la même place sur l'accueil,
/// la carte et la page des options : c'est le bouton des options.

const spotYellow = Color(0xFFFFD400);
const spotFont = 'SpotDisplay';

/// Proportions de la maquette (écran de référence de 1080 px de large).
const _margin = 16 / 1080; // marge de chaque côté
const _bottom = 180 / 1080; // ligne de base au-dessus du bas de l'écran
const _sStroke = 6 / 396; // épaississement du S, en fraction de la taille
const _dotRadius = 0.13; // rayon du point, en fraction de la taille
const _dotGap = 0.05; // espace avant le point

class SpotLayout {
  SpotLayout({
    required this.fontSize,
    required this.textOrigin,
    required this.dot,
  });
  final double fontSize;

  /// Coin haut-gauche du texte.
  final Offset textOrigin;
  final Rect dot;
}

TextSpan _spot(double fontSize, {Paint? sPaint, Color? rest}) => TextSpan(
  style: TextStyle(
    fontFamily: spotFont,
    fontWeight: FontWeight.w900,
    fontSize: fontSize,
    height: 1,
    color: sPaint == null ? Colors.white : null,
  ),
  children: [
    TextSpan(
      text: 'S',
      style: TextStyle(
        letterSpacing: fontSize * _sStroke,
        foreground: sPaint,
      ),
    ),
    TextSpan(
      text: 'pot',
      style: TextStyle(color: rest),
    ),
  ],
);

final _cache = <Size, SpotLayout>{};

/// Place le logo pour un écran de taille [s] : le texte et son point
/// occupent toute la largeur, en bas de l'écran.
SpotLayout spotLayout(Size s) => _cache.putIfAbsent(s, () {
  TextPainter paint(double fs) =>
      TextPainter(text: _spot(fs), textDirection: TextDirection.ltr)..layout();
  const ref = 100.0;
  final refW = paint(ref).width + ref * (_dotGap + 2 * _dotRadius + _sStroke);
  final avail = s.width * (1 - 2 * _margin);
  final fs = ref * avail / refW;
  final tp = paint(fs);
  final baseline = s.height - s.width * _bottom;
  final ascent = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  final stroke = fs * _sStroke;
  final x = s.width * _margin + stroke;
  final r = fs * _dotRadius;
  final cx = x + tp.width + fs * _dotGap + r;
  return SpotLayout(
    fontSize: fs,
    textOrigin: Offset(x, baseline - ascent),
    dot: Rect.fromCircle(center: Offset(cx, baseline - r), radius: r),
  );
});

/// Le mot « Spot » (sans le point), à la position calculée.
class SpotWord extends StatelessWidget {
  const SpotWord({super.key, required this.layout});
  final SpotLayout layout;

  @override
  Widget build(BuildContext context) {
    final fs = layout.fontSize;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = fs * _sStroke * 2
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    return Positioned(
      left: layout.textOrigin.dx,
      top: layout.textOrigin.dy,
      child: Stack(
        children: [
          RichText(text: _spot(fs), textDirection: TextDirection.ltr),
          // Contour blanc du S seul : le rend plus dense.
          RichText(
            text: _spot(fs, sPaint: stroke, rest: Colors.transparent),
            textDirection: TextDirection.ltr,
          ),
        ],
      ),
    );
  }
}

/// Le point jaune, à sa place. [outlined] : cerclé de noir (sur la carte).
class SpotDot extends StatelessWidget {
  const SpotDot({
    super.key,
    required this.layout,
    this.onTap,
    this.outlined = false,
    this.tooltip,
  });
  final SpotLayout layout;
  final VoidCallback? onTap;
  final bool outlined;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final d = layout.dot;
    // Zone de toucher un peu plus large que le point.
    const pad = 10.0;
    Widget dot = Container(
      width: d.width,
      height: d.height,
      decoration: BoxDecoration(
        color: spotYellow,
        shape: BoxShape.circle,
        border: outlined ? Border.all(color: Colors.black, width: 2.5) : null,
        boxShadow: outlined
            ? const [BoxShadow(blurRadius: 6, color: Colors.black38)]
            : null,
      ),
    );
    if (tooltip != null) dot = Tooltip(message: tooltip!, child: dot);
    return Positioned(
      left: d.left - pad,
      top: d.top - pad,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(pad), child: dot),
      ),
    );
  }
}

/// Petit « spot. » pour l'en-tête de la page des options.
class SpotSmall extends StatelessWidget {
  const SpotSmall({super.key, this.size = 34});
  final double size;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        text: 'Spot',
        style: TextStyle(
          fontFamily: spotFont,
          fontWeight: FontWeight.w900,
          fontSize: size,
          height: 1,
          color: Colors.white,
        ),
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Padding(
              padding: EdgeInsets.only(left: size * _dotGap),
              child: Container(
                width: size * _dotRadius * 2,
                height: size * _dotRadius * 2,
                decoration: const BoxDecoration(
                  color: spotYellow,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
