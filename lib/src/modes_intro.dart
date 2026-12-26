import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_animations.dart';
import 'modes_scenery.dart';
import 'modes_wordmark.dart';
import 'settings.dart';
import 'spot_brand.dart';

/// Tuto « Les trois modes » : Spot Neige, Spot Vent et Spotidien, avec leur
/// slogan. Il est dessiné par l'appli et non lu depuis le site comme les
/// autres : il peut ainsi passer dès la toute première ouverture, sans réseau.
const modesIntroTitle = 'Les trois modes';
const _kSeen = 'modesIntroSeen';

/// À montrer à l'ouverture : jamais vu, et tuto à l'ouverture pas désactivé.
Future<bool> modesIntroDue() async {
  if (!homeAnimationsEnabled.value) return false;
  final p = await SharedPreferences.getInstance();
  return !(p.getBool(_kSeen) ?? false);
}

Future<void> markModesIntroSeen() async {
  final p = await SharedPreferences.getInstance();
  await p.setBool(_kSeen, true);
}

/// Icône de chaque mode, ici et dans le Menu.
IconData modeIcon(SpotMode m) => switch (m) {
  SpotMode.neige => Icons.ac_unit,
  SpotMode.vent => Icons.air,
  SpotMode.simple => Icons.wb_sunny_outlined,
};

/// L'animation des trois modes, en noir et blanc. Le logo monte de sa place à
/// l'accueil ([from]) et sort en haut ; « Spotidien » monte et reçoit ses
/// soleils ; une bande blanche puis une bande noire révèlent les deux autres
/// noms. À la fin, [onDone] est appelé.
class ModesIntro extends StatefulWidget {
  const ModesIntro({super.key, required this.from, required this.onDone});
  final SpotLayout from;
  final VoidCallback onDone;

  static const duration = Duration(seconds: 16);

  @override
  State<ModesIntro> createState() => _ModesIntroState();
}

class _ModesIntroState extends State<ModesIntro>
    with SingleTickerProviderStateMixin {
  late final _c =
      AnimationController(
          vsync: this,
          duration: ModesIntro.duration,
          // Animations réduites sur le téléphone : le temps de lire reste.
          animationBehavior: AnimationBehavior.preserve,
        )
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onDone();
        })
        ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label:
        '$_title. '
        '${[for (final m in _order) '${m.title} : ${m.slogan}.'].join(' ')}',
    child: CustomPaint(
      size: Size.infinite,
      painter: ModesIntroPainter(
        clock: _c,
        from: widget.from,
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
      ),
    ),
  );
}

const _title = '3 modes au choix';

/// Ordre des noms, de haut en bas.
const _order = [SpotMode.simple, SpotMode.neige, SpotMode.vent];

/// Places des trois noms, fixes : seuls « Spotidien », les slogans et les
/// bandes bougent.
class _Places {
  _Places(Size s)
    : unit = math.min(1.7, math.min(s.width / 412, s.height / 609)) {
    name = Size(376 * unit, 376 * wordmarkAspect * unit);
    left = (s.width - name.width) / 2;
    // Un nom et son slogan forment un bloc ; le reste de la hauteur va
    // surtout entre les blocs.
    final block = name.height + (_sloganGap + _sloganSize * 1.21) * unit;
    // « Spotidien » s'arrête après avoir monté 70 % de l'écran.
    final first = s.height * 0.3 - name.height / 2;
    final free = s.height - first - 3 * block;
    // Sous le dernier, de quoi loger le bord de mer.
    below = math.max(free * 0.28, math.min(94 * unit, free * 0.42));
    gap = (free - below) / 2;
    tops = [for (var i = 0; i < 3; i++) first + i * (block + gap)];
  }

  static const _sloganGap = 8.0, _sloganSize = 24.0;

  final double unit;
  late final Size name;
  late final double left, gap, below;
  late final List<double> tops;

  double get sloganSize => _sloganSize * unit;
  double slogan(int i) => tops[i] + name.height + _sloganGap * unit;
}

/// Dessine l'animation à l'instant de [clock].
class ModesIntroPainter extends CustomPainter {
  ModesIntroPainter({
    required this.clock,
    required this.from,
    required this.pixelRatio,
  }) : super(repaint: clock);
  final Animation<double> clock;
  final SpotLayout from;
  final double pixelRatio;

  /// Avancement (0 à 1) entre les secondes [a] et [b].
  double _at(double a, double b, [Curve curve = Curves.easeInOutSine]) {
    final t = clock.value * ModesIntro.duration.inSeconds;
    return curve.transform(((t - a) / (b - a)).clamp(0, 1));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final places = _Places(size);
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = Colors.black);

    final nameTop = _mix(size.height, places.tops[0], _at(3.9, 5.9));
    _logoAndTitle(canvas, size, places, nameTop);
    _spotidien(canvas, size, places, nameTop);
    _sweep(canvas, size, places, 1, 8);
    _sweep(canvas, size, places, 2, 11);
  }

  /// Le logo traverse l'écran à vitesse régulière. Le titre, fixe au milieu,
  /// n'est visible qu'entre le bas du logo et le haut de « Spotidien ».
  void _logoAndTitle(Canvas canvas, Size size, _Places p, double nameTop) {
    if (nameTop <= p.tops[0]) return;
    final rise = _at(0, 3.2, const _SteadyRise());
    final width = _mix(
      from.width,
      math.min(from.width, 380 * p.unit),
      (rise * 2.5).clamp(0, 1),
    );
    final left = _mix(
      from.origin.dx,
      (size.width - width) / 2,
      (rise * 2.5).clamp(0, 1),
    );
    final height = from.wordBottom - from.wordTop;
    final logo = SpotLayout.at(
      Offset(left, _mix(from.wordTop, -height * 1.05, rise)),
      width,
    );
    final text = _text(_title, 44 * p.unit, Colors.white);
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(0, logo.wordBottom, size.width, nameTop));
    text.paint(
      canvas,
      Offset((size.width - text.width) / 2, (size.height - text.height) / 2),
    );
    canvas.restore();
    paintSpotLogo(canvas, logo);
  }

  void _spotidien(Canvas canvas, Size size, _Places p, double nameTop) {
    const mode = SpotMode.simple;
    paintWordmark(
      canvas,
      mode,
      Offset(p.left, nameTop),
      p.name.width,
      Colors.white,
    );
    final suns = wordmarkSuns(mode, Offset(p.left, p.tops[0]), p.name.width);
    for (final (i, sun) in suns.indexed) {
      final start = 5.9 + i * 0.25;
      final fall = _at(start, start + 0.9, const _Drop());
      if (fall == 0) continue;
      paintSpotSun(canvas, sun.translate(0, -(1 - fall) * sun.bottom));
    }
    final slogan = _text(mode.slogan, p.sloganSize, Colors.white);
    slogan.paint(
      canvas,
      Offset(
        (size.width - slogan.width) / 2,
        _mix(size.height, p.slogan(0), _at(6.9, 7.9, Curves.easeOutCubic)),
      ),
    );
  }

  /// Une bande monte à partir de la seconde [start] : blanche pour la neige,
  /// noire pour le vent. Son bord haut découvre le slogan puis le nom, déjà en
  /// place ; son bord bas la suit et inverse les couleurs, jusqu'à mi-hauteur
  /// du nom. Le haut de la neige est une crête, le bas du vent un bord de mer.
  void _sweep(Canvas canvas, Size size, _Places p, int i, double start) {
    final snow = _order[i] == SpotMode.neige;
    final band = snow ? Colors.white : Colors.black;
    final ink = snow ? Colors.black : Colors.white;
    final name = Offset(p.left, p.tops[i]);
    final lead = _snap(
      _mix(
        size.height,
        name.dy - (1 - ridgeTop) * p.gap,
        _at(start, start + 1.7),
      ),
    );
    final trail = _snap(
      _mix(
        size.height,
        name.dy + p.name.height / 2,
        _at(start + 1, start + 2.5),
      ),
    );
    if (lead >= size.height) return;
    void part(
      double top,
      double bottom,
      Color paper,
      Color ink, {
      bool ridge = false,
      bool sea = false,
    }) {
      if (bottom <= top) return;
      final rect = Rect.fromLTRB(0, top, size.width, bottom);
      final slogan = _text(_order[i].slogan, p.sloganSize, ink);
      canvas
        ..save()
        ..clipRect(rect);
      if (ridge) canvas.clipPath(underRidge(size, p.unit, top, p.gap, bottom));
      canvas.drawRect(rect, Paint()..color = paper);
      paintWordmark(canvas, _order[i], name, p.name.width, ink);
      slogan.paint(
        canvas,
        Offset((size.width - slogan.width) / 2, p.slogan(i)),
      );
      if (sea) {
        paintSeaside(
          canvas,
          size,
          math.min(p.unit, p.below / (seasideHeight + 5)),
          clock.value * ModesIntro.duration.inSeconds,
        );
      }
      canvas.restore();
    }

    part(lead, trail, band, ink, ridge: snow);
    part(trail, size.height, ink, band, sea: !snow);
  }

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  /// Au pixel près, pour des bords de bande nets.
  double _snap(double y) => (y * pixelRatio).round() / pixelRatio;

  static final _texts = <(String, double, Color), TextPainter>{};

  /// Une ligne dans la police fine des tutos.
  static TextPainter _text(String text, double size, Color color) =>
      _texts.putIfAbsent(
        (text, size, color),
        () => TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontFamily: 'SpotFin',
              fontWeight: FontWeight.w200,
              fontSize: size,
              color: color,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      );

  @override
  bool shouldRepaint(ModesIntroPainter old) =>
      old.from != from || old.pixelRatio != pixelRatio || old.clock != clock;
}

/// Départ en douceur, puis vitesse constante jusqu'au bout.
class _SteadyRise extends Curve {
  const _SteadyRise();
  static const _soft = 0.15;

  @override
  double transformInternal(double t) =>
      (t < _soft ? t * t / (2 * _soft) : t - _soft / 2) / (1 - _soft / 2);
}

/// Chute qui accélère, puis un petit rebond.
class _Drop extends Curve {
  const _Drop();
  static const _land = 0.65;

  @override
  double transformInternal(double t) {
    if (t < _land) return t * t / (_land * _land);
    final u = (t - _land) / (1 - _land);
    return 1 - 0.05 * 4 * u * (1 - u);
  }
}

/// Le même tuto, revu depuis le Menu. Se ferme à la fin ou au toucher, et
/// rend alors vrai ; le bouton retour ne rend rien.
class ModesIntroPage extends StatelessWidget {
  const ModesIntroPage({super.key});

  @override
  Widget build(BuildContext context) {
    final layout = spotLayout(MediaQuery.sizeOf(context));
    void close() {
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.of(context).pop(true);
      }
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: close,
          child: ModesIntro(from: layout, onDone: close),
        ),
      ),
    );
  }
}
