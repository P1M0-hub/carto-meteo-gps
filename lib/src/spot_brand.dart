import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'settings.dart';

/// Logo « Spot » v2, validé par François le 24/12/2026 : quatre lettres
/// blanches dessinées, toutes de la même épaisseur, et un soleil rond logé
/// dans le creux du « t ». Le soleil garde la même place sur l'accueil, la
/// carte et la page des options : c'est le bouton des options.

const spotYellow = Color(0xFFFFD400);

/// Orangé du bas des rayons du logo.
const spotOrange = Color(0xFFFF8A00);

/// Diamètre du point noir central, en fraction du point jaune.
const spotCoreRatio = 0.32;

/// Le logo de Spot (« I16 ») : soleil à 16 rayons jaunes sur fond noir,
/// disque jaune et cœur noir, découpé en rond.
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

/// Le soleil du logo dans [rect], pour l'inclure dans un autre dessin.
void paintSpotSun(Canvas canvas, Rect rect) {
  canvas
    ..save()
    ..translate(rect.left, rect.top);
  _SpotLogoPainter(spotYellow, false).paint(canvas, rect.size);
  canvas.restore();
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
    canvas.clipPath(Path()..addOval(rect));
    canvas.drawRect(rect, Paint()..color = Colors.black);
    final yellow = Paint()
      ..color = tint
      ..isAntiAlias = true;
    // 16 rayons en coins, centrés sur la verticale, qui sortent du rond.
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

/// Dessin du logo v2, dans son unité : y vers le haut, ligne de base à 0.
const _em = 2048.0; // corps des lettres
const _left = 49.0; // bord gauche du S
const _sunRadius = 295.0;
const _sunCenter = Offset(4834, 157);
const _markWidth = 4834 + _sunRadius - _left; // du S au bord du soleil
const _top = 1497.0; // haut du t
const _descent = 408.0; // bas du p

/// Les quatre lettres, avec les creux des ronds (remplissage pair-impair).
/// La hampe du p recouvre son rond : elle est tracée à part.
final List<Path> _letters = _spotLetters(notch: true);

/// Les mêmes lettres sans le soleil : le pied du t reste entier.
final List<Path> spotLetters = _spotLetters(notch: false);

List<Path> _spotLetters({required bool notch}) {
  Path oval(double x) => Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromLTRB(x + 45, -20, x + 1139, 1112))
    ..addOval(Rect.fromLTRB(x + 359, 294, x + 825, 798));
  const inner = Radius.circular(123), outer = Radius.circular(437);
  final s = Path()
    ..moveTo(486, 1434)
    ..lineTo(1061, 1434)
    ..lineTo(1061, 1120)
    ..lineTo(486, 1120)
    ..arcToPoint(const Offset(486, 874), radius: inner)
    ..lineTo(759, 874)
    ..arcToPoint(const Offset(759, 0), radius: outer, clockwise: false)
    ..lineTo(49, 0)
    ..lineTo(49, 314)
    ..lineTo(759, 314)
    ..arcToPoint(const Offset(759, 560), radius: inner)
    ..lineTo(486, 560)
    ..arcToPoint(const Offset(486, 1434), radius: outer, clockwise: false)
    ..close();
  // Le pied du t se creuse autour du soleil, à égale distance.
  const notchX = 829.3756;
  final t = Path()
    ..moveTo(620, 0)
    ..arcToPoint(
      const Offset(141, 479),
      radius: const Radius.circular(479),
      clockwise: false,
    )
    ..lineTo(141, 776)
    ..lineTo(20, 776)
    ..lineTo(20, 1090)
    ..lineTo(141, 1090)
    ..lineTo(141, 1497)
    ..lineTo(455, 1497)
    ..lineTo(455, 1090)
    ..lineTo(848, 1090)
    ..lineTo(848, 776)
    ..lineTo(455, 776)
    ..lineTo(455, 479)
    ..arcToPoint(const Offset(620, 314), radius: const Radius.circular(165))
    ..lineTo(notch ? notchX : 848, 314);
  if (notch) {
    t.arcToPoint(const Offset(notchX, 0), radius: const Radius.circular(357));
  } else {
    t.lineTo(848, 0);
  }
  t.close();
  return [
    s,
    oval(1312),
    Path()..addRect(const Rect.fromLTRB(1357, -408, 1671, 546)),
    oval(2498),
    t.shift(const Offset(3684, 0)),
  ];
}

/// Trace les lettres : [origin] est le bord gauche du S, sur la ligne de base.
void _paintLetters(Canvas canvas, Offset origin, double scale) {
  canvas
    ..save()
    ..translate(origin.dx, origin.dy)
    ..scale(scale, -scale)
    ..translate(-_left, 0);
  final white = Paint()..color = Colors.white;
  for (final p in _letters) {
    canvas.drawPath(p, white);
  }
  canvas.restore();
}

/// Le logo entier, mot et soleil, dans un autre dessin.
void paintSpotLogo(Canvas canvas, SpotLayout layout) {
  _paintLetters(canvas, layout.origin, layout.scale);
  paintSpotSun(canvas, layout.dot);
}

/// Place du soleil à côté de lettres tracées par [_paintLetters].
Rect _sunRect(Offset origin, double scale) => Rect.fromCircle(
  center: origin + Offset(_sunCenter.dx - _left, -_sunCenter.dy) * scale,
  radius: _sunRadius * scale,
);

class SpotLayout {
  SpotLayout({required this.origin, required this.scale, required this.dot});

  /// Bord gauche du S, sur la ligne de base.
  final Offset origin;

  /// Pixels par unité du dessin.
  final double scale;
  final Rect dot;

  /// Le logo dans une largeur de [width], son coin haut gauche en [at].
  factory SpotLayout.at(Offset at, double width) {
    final scale = width / _markWidth;
    final origin = at + Offset(0, _top * scale);
    return SpotLayout(
      origin: origin,
      scale: scale,
      dot: _sunRect(origin, scale),
    );
  }

  double get width => _markWidth * scale;

  /// Haut du mot « Spot » (haut du t).
  double get wordTop => origin.dy - _top * scale;

  /// Bas du mot « Spot » (bas du p).
  double get wordBottom => origin.dy + _descent * scale;

  /// Même logo, de l'autre côté d'un écran de largeur [width] (gauchers).
  SpotLayout mirrored(double width) => SpotLayout(
    origin: origin,
    scale: scale,
    dot: Rect.fromLTWH(width - dot.right, dot.top, dot.width, dot.height),
  );
}

final _cache = <Size, SpotLayout>{};

/// Largeur maximale du logo sur un écran en paysage (ordinateur, tablette
/// couchée) : au-delà, le mot et le point resteraient énormes.
const _landscapeMaxWidth = 440.0;

/// Place le logo pour un écran de taille [s] : le texte et son point
/// occupent toute la largeur, en bas de l'écran. En paysage, ils gardent une
/// taille de téléphone, calés en bas à droite.
SpotLayout spotLayout(Size s) => _cache.putIfAbsent(s, () {
  final w = s.width > s.height
      ? math.min(s.width, _landscapeMaxWidth)
      : s.width;
  final dx = s.width - w;
  final scale = w * (1 - 2 * _margin) / _markWidth;
  final origin = Offset(dx + w * _margin, s.height - w * _bottom);
  return SpotLayout(origin: origin, scale: scale, dot: _sunRect(origin, scale));
});

/// Place du logo soleil sur la carte et les pages : à droite, ou à gauche
/// pour un gaucher.
SpotLayout handLayout(Size s) =>
    leftHanded.value ? spotLayout(s).mirrored(s.width) : spotLayout(s);

/// Le mot « Spot » (sans le soleil), à la position calculée.
class SpotWord extends StatelessWidget {
  const SpotWord({super.key, required this.layout});
  final SpotLayout layout;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: Semantics(
      label: 'Spot',
      child: CustomPaint(painter: _WordPainter(layout.origin, layout.scale)),
    ),
  );
}

class _WordPainter extends CustomPainter {
  _WordPainter(this.origin, this.scale);
  final Offset origin;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) => _paintLetters(canvas, origin, scale);

  @override
  bool shouldRepaint(_WordPainter old) =>
      old.origin != origin || old.scale != scale;
}

/// Le soleil, à sa place. [outlined] : cerclé de noir (sur la carte).
/// [halo] : lueur jaune permanente du logo v2 (sur l'accueil).
/// [pulses] : nombre d'éclats lumineux pour attirer l'œil (null = sans fin,
/// 0 = aucun).
class SpotDot extends StatefulWidget {
  const SpotDot({
    super.key,
    required this.layout,
    this.onTap,
    this.onLongPress,
    this.outlined = false,
    this.halo = false,
    this.tooltip,
    this.pulses = 0,
  });
  final SpotLayout layout;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool outlined;
  final bool halo;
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
              shape: BoxShape.circle,
              border: widget.outlined
                  ? Border.all(color: Colors.black, width: 2.5)
                  : null,
              boxShadow: [
                if (widget.outlined)
                  const BoxShadow(blurRadius: 6, color: Colors.black38),
                if (widget.halo)
                  BoxShadow(
                    color: spotYellow.withValues(alpha: 0.4),
                    blurRadius: r * 0.3,
                  ),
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

/// Petit logo « Spot » des en-têtes, dans une hauteur de [size].
class SpotSmall extends StatelessWidget {
  const SpotSmall({super.key, this.size = 34, this.rec = false});
  final double size;

  /// Spot REC (Ma sortie) : point rouge plein à la place du soleil jaune.
  final bool rec;

  @override
  Widget build(BuildContext context) {
    final scale = size / _em;
    // Lettres centrées en hauteur, du haut du t au bas du p.
    final origin = Offset(0, (_em + _top - _descent) / 2 * scale);
    return Semantics(
      label: 'Spot',
      child: SizedBox(
        width: _markWidth * scale,
        height: size,
        child: CustomPaint(
          painter: _WordPainter(origin, scale),
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: _sunRect(origin, scale),
                child: rec
                    ? const DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xFFE53935),
                          shape: BoxShape.circle,
                        ),
                      )
                    : SpotLogo(size: 2 * _sunRadius * scale),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
