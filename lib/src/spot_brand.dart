import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'settings.dart';

/// Logo « Spot. » : texte blanc très épais (Inter Display Black), S un peu
/// plus dense, gros point jaune. Le point garde la même place sur l'accueil,
/// la carte et la page des options : c'est le bouton des options.

const spotYellow = Color(0xFFFFD400);

/// Orangé du bas des rayons du logo.
const spotOrange = Color(0xFFFF8A00);
const spotFont = 'SpotDisplay';

/// Diamètre du point noir central, en fraction du point jaune.
const spotCoreRatio = 0.32;

/// Arrondi des coins du logo, en fraction de son côté.
const spotCornerRatio = 0.2;

/// Le logo de Spot (« I16 ») : soleil à 16 rayons jaunes sur fond noir,
/// disque jaune et cœur noir, dans un carré aux coins arrondis.
class SpotLogo extends StatelessWidget {
  const SpotLogo({
    super.key,
    required this.size,
    this.tint = spotYellow,
    this.mono = false,
  });
  final double size;
  final Color tint;

  /// Version sobre en gris clair, sans dégradé (bouton des réglages des
  /// cartes).
  final bool mono;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _SpotLogoPainter(mono ? const Color(0xFFBDBDBD) : tint, mono),
  );
}

class _SpotLogoPainter extends CustomPainter {
  _SpotLogoPainter(this.tint, this.mono);
  final Color tint;
  final bool mono;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    // Centre un peu décalé vers le bas à gauche.
    final c = Offset(s * 0.44, s * 0.56);
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(s * spotCornerRatio)),
    );
    canvas.drawRect(rect, Paint()..color = Colors.black);
    final yellow = Paint()
      ..color = tint
      ..isAntiAlias = true;
    // 16 rayons en coins, centrés sur la verticale, qui sortent du carré.
    const n = 16;
    const half = math.pi / (2 * n);
    final far = s;
    final rays = Path();
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / n;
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
    // Rayons dégradés : jaunes en haut, orangés en bas (éclaircis avec
    // le reste pendant l'éclat : tint.b vaut 0 pour le jaune pur).
    canvas.drawPath(
      rays,
      Paint()
        ..shader = ui.Gradient.linear(Offset(0, s * 0.3), Offset(0, s), [
          tint,
          mono ? tint : Color.lerp(spotOrange, Colors.white, tint.b)!,
        ]),
    );
    // Anneau noir qui détache le disque des rayons.
    canvas.drawCircle(c, s * 0.19, Paint()..color = Colors.black);
    canvas.drawCircle(c, s * 0.175, yellow);
    canvas.drawCircle(c, s * 0.055, Paint()..color = Colors.black);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpotLogoPainter old) =>
      old.tint != tint || old.mono != mono;
}

/// Loupe de la recherche des villes : la lentille est le disque du logo
/// (jaune, cœur noir) et le manche un seul rayon du soleil, collé au cercle,
/// qui s'élargit vers l'extérieur et passe du jaune à l'orangé.
class SpotSearchIcon extends StatelessWidget {
  const SpotSearchIcon({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SearchIconPainter());
}

class _SearchIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final c = Offset(s * 0.36, s * 0.36);
    final r = s * 0.2;
    const a = math.pi / 4; // manche vers le bas à droite
    final len = r * 2.55;
    Offset at(double d, double b) =>
        c + Offset(d * math.cos(b), d * math.sin(b));
    // Le rayon part de l'intérieur du disque : il y est soudé.
    final ray = Path()
      ..moveTo(at(r * 0.6, a - 0.34).dx, at(r * 0.6, a - 0.34).dy)
      ..lineTo(at(len, a - 0.26).dx, at(len, a - 0.26).dy)
      ..lineTo(at(len, a + 0.26).dx, at(len, a + 0.26).dy)
      ..lineTo(at(r * 0.6, a + 0.34).dx, at(r * 0.6, a + 0.34).dy)
      ..close();
    canvas.drawPath(
      ray,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(at(r, a), at(len, a), [
          spotYellow,
          spotOrange,
        ]),
    );
    canvas.drawCircle(c, r, Paint()..color = spotYellow);
    canvas.drawCircle(c, r * 0.42, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(_SearchIconPainter old) => false;
}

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

  /// Même logo, de l'autre côté d'un écran de largeur [width] (gauchers).
  SpotLayout mirrored(double width) => SpotLayout(
    fontSize: fontSize,
    textOrigin: textOrigin,
    dot: Rect.fromLTWH(width - dot.right, dot.top, dot.width, dot.height),
  );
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
      style: TextStyle(letterSpacing: fontSize * _sStroke, foreground: sPaint),
    ),
    TextSpan(
      text: 'pot',
      style: TextStyle(color: rest),
    ),
  ],
);

final _cache = <Size, SpotLayout>{};

/// Largeur maximale du logo sur un écran en paysage (ordinateur, tablette
/// couchée) : au-delà, le mot et le point resteraient énormes.
const _landscapeMaxWidth = 440.0;

/// Place le logo pour un écran de taille [s] : le texte et son point
/// occupent toute la largeur, en bas de l'écran. En paysage, ils gardent une
/// taille de téléphone, calés en bas à droite.
SpotLayout spotLayout(Size s) => _cache.putIfAbsent(s, () {
  TextPainter paint(double fs) =>
      TextPainter(text: _spot(fs), textDirection: TextDirection.ltr)..layout();
  final w = s.width > s.height
      ? math.min(s.width, _landscapeMaxWidth)
      : s.width;
  final dx = s.width - w;
  const ref = 100.0;
  final refW = paint(ref).width + ref * (_dotGap + 2 * _dotRadius + _sStroke);
  final avail = w * (1 - 2 * _margin);
  final fs = ref * avail / refW;
  final tp = paint(fs);
  final baseline = s.height - w * _bottom;
  final ascent = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  final stroke = fs * _sStroke;
  final x = dx + w * _margin + stroke;
  final r = fs * _dotRadius;
  final cx = x + tp.width + fs * _dotGap + r;
  return SpotLayout(
    fontSize: fs,
    textOrigin: Offset(x, baseline - ascent),
    dot: Rect.fromCircle(center: Offset(cx, baseline - r), radius: r),
  );
});

/// Place du logo soleil sur la carte et les pages : à droite, ou à gauche
/// pour un gaucher.
SpotLayout handLayout(Size s) =>
    leftHanded.value ? spotLayout(s).mirrored(s.width) : spotLayout(s);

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
/// [pulses] : nombre d'éclats lumineux pour attirer l'œil (null = sans fin,
/// 0 = aucun).
class SpotDot extends StatefulWidget {
  const SpotDot({
    super.key,
    required this.layout,
    this.onTap,
    this.onLongPress,
    this.outlined = false,
    this.tooltip,
    this.pulses = 0,
  });
  final SpotLayout layout;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool outlined;
  final String? tooltip;
  final int? pulses;

  @override
  State<SpotDot> createState() => _SpotDotState();
}

class _SpotDotState extends State<SpotDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  int _count = 0;

  @override
  void initState() {
    super.initState();
    if (widget.pulses != 0) {
      _c.addStatusListener((s) {
        if (s != AnimationStatus.completed || !mounted) return;
        _count++;
        if (widget.pulses == null || _count < widget.pulses!) {
          // Petite pause entre deux éclats.
          Future.delayed(const Duration(milliseconds: 700), () {
            if (mounted) _c.forward(from: 0);
          });
        } else {
          _c.value = 0;
        }
      });
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _c.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.layout.dot;
    final r = d.width / 2;
    // Zone de toucher plus large que le point ; laisse aussi la place à
    // l'éclat.
    final pad = math.max(10.0, r * 1.2);
    Widget dot = AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = Curves.easeOut.transform(_c.value);
        final glow = _c.value == 0 ? 0.0 : 1 - t;
        final scale = 1 + 0.12 * math.sin(math.pi * _c.value);
        return Transform.scale(
          scale: scale,
          child: Container(
            width: d.width,
            height: d.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(d.width * spotCornerRatio),
              border: widget.outlined
                  ? Border.all(color: Colors.black, width: 2.5)
                  : null,
              boxShadow: [
                if (widget.outlined)
                  const BoxShadow(blurRadius: 6, color: Colors.black38),
                if (glow > 0)
                  BoxShadow(
                    color: spotYellow.withValues(alpha: 0.85 * glow),
                    blurRadius: r * (0.6 + 1.4 * t),
                    spreadRadius: r * 1.1 * t,
                  ),
              ],
            ),
            child: SpotLogo(
              size: d.width,
              tint: Color.lerp(spotYellow, Colors.white, 0.35 * glow)!,
            ),
          ),
        );
      },
    );
    if (widget.tooltip != null) {
      dot = Tooltip(
        message: widget.tooltip!,
        triggerMode: TooltipTriggerMode.manual,
        child: dot,
      );
    }
    return Positioned(
      left: d.left - pad,
      top: d.top - pad,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                HapticFeedback.mediumImpact();
                widget.onLongPress!();
              },
        child: Padding(padding: EdgeInsets.all(pad), child: dot),
      ),
    );
  }
}

/// Petit « spot. » pour l'en-tête de la page des options.
class SpotSmall extends StatelessWidget {
  const SpotSmall({super.key, this.size = 34, this.rec = false});
  final double size;

  /// Spot REC (Ma sortie) : point rouge plein à la place du soleil jaune.
  final bool rec;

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
              child: rec
                  ? Container(
                      width: size * _dotRadius * 2,
                      height: size * _dotRadius * 2,
                      decoration: const BoxDecoration(
                        color: Color(0xFFE53935),
                        shape: BoxShape.circle,
                      ),
                    )
                  : SpotLogo(size: size * _dotRadius * 2),
            ),
          ),
        ],
      ),
    );
  }
}
