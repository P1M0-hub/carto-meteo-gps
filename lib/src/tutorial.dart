import 'dart:math' as math;
import 'dart:ui' show FontVariation, PathMetric;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tuto animé de Spot : de vraies captures de l'app, annotées à la main
/// en rouge, avec des flèches et des appuis simulés. Toucher l'écran
/// l'arrête. Il se lance seul sur l'accueil pendant les
/// [tutorialMaxAutoPlays] premières utilisations, puis se désactive ; les
/// paramètres permettent de le revoir ou de le réactiver.

/// Tuto retiré le temps d'en créer un nouveau (demande de François, 22/12) :
/// ses captures ne sont plus à jour. Remettre à vrai avec le nouveau tuto.
final tutorialAvailable = false;

const tutorialMaxAutoPlays = 10;
const _kCount = 'tutorialAutoPlays';

/// Nombre de fois où le tuto s'est lancé seul.
final tutorialAutoPlays = ValueNotifier<int>(0);

Future<void> loadTutorialSettings() async {
  final p = await SharedPreferences.getInstance();
  tutorialAutoPlays.value = p.getInt(_kCount) ?? 0;
}

bool get tutorialAutoEnabled =>
    tutorialAvailable && tutorialAutoPlays.value < tutorialMaxAutoPlays;

Future<void> _saveCount(int n) async {
  tutorialAutoPlays.value = n;
  final p = await SharedPreferences.getInstance();
  await p.setInt(_kCount, n);
}

/// Compte une utilisation (lancement automatique).
Future<void> countTutorialAutoPlay() => _saveCount(tutorialAutoPlays.value + 1);

/// Réactive (vrai : 10 nouveaux lancements) ou désactive le tuto au démarrage.
Future<void> setTutorialAuto(bool on) =>
    _saveCount(on ? 0 : tutorialMaxAutoPlays);

/// Ouvre le tuto en plein écran. Se ferme au premier toucher ou à la fin.
Future<void> showTutorial(BuildContext context) => Navigator.of(context).push(
  PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 400),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (_, _, _) => const TutorialPage(),
    transitionsBuilder: (_, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
  ),
);

// ---------------------------------------------------------------------------
// Script : mêmes scènes que la maquette validée (apercus/tuto/index.html).
// Coordonnées dans un écran de 412 × 892, celui des captures.

const _w = 412.0, _h = 892.0;

sealed class _Op {
  const _Op();
}

class _Show extends _Op {
  const _Show(this.img);
  final String img;
}

class _Wait extends _Op {
  const _Wait(this.ms);
  final int ms;
}

class _Write extends _Op {
  const _Write(this.text, this.x, this.y, [this.size = 44, this.dark = false]);
  final String text;
  final double x, y, size;
  final bool dark;
}

class _Arrow extends _Op {
  const _Arrow(this.x1, this.y1, this.x2, this.y2, [this.bend = 40]);
  final double x1, y1, x2, y2, bend;
}

class _Tap extends _Op {
  const _Tap(this.x, this.y);
  final double x, y;
}

class _Clear extends _Op {
  const _Clear();
}

const _scenes = <List<_Op>>[
  [
    _Show('home'),
    _Wait(1500),
    _Write('Démarrer', 150, 560, 58, true),
    _Arrow(250, 640, 368, 780, -40),
    _Wait(2000),
    _Tap(386, 803),
  ],
  [
    _Show('map'),
    _Wait(600),
    _Write('Touchez un point', 40, 410),
    _Arrow(200, 470, 248, 538, -30),
    _Wait(1200),
    _Tap(253, 547),
  ],
  [
    _Show('meteo'),
    _Wait(700),
    _Write('Le météogramme', 90, 610),
    _Arrow(200, 600, 190, 470, 30),
    _Wait(2800),
    _Clear(),
    _Write('Choisir son modèle', 70, 668),
    _Arrow(330, 665, 300, 56, 60),
    _Wait(1500),
    _Tap(300, 29),
  ],
  [_Show('model'), _Wait(1500), _Tap(72, 220), _Wait(1500)],
  [
    _Show('map'),
    _Wait(600),
    _Write('Afficher des flux', 60, 500, 42),
    _Write("d'informations météo", 30, 548, 42),
    _Arrow(290, 630, 368, 776, -30),
    _Wait(2000),
    _Tap(386, 803),
  ],
  [
    _Show('drawer'),
    _Wait(500),
    _Write('Voir le danger', 120, 640, 42, true),
    _Write("d'avalanches", 150, 688, 42, true),
    _Arrow(200, 632, 215, 404, 30),
    _Wait(1500),
    _Tap(358, 382),
  ],
  [
    _Show('avalanche'),
    _Wait(700),
    _Write('Danger par massif', 150, 90),
    _Arrow(300, 150, 300, 330, 30),
    _Wait(2800),
  ],
  [
    _Show('drawer_av'),
    _Wait(500),
    _Write('Voir la hauteur', 115, 640, 42, true),
    _Write('de neige', 170, 688, 42, true),
    _Arrow(205, 632, 215, 452, 30),
    _Wait(1500),
    _Tap(358, 430),
  ],
  [
    _Show('snow'),
    _Wait(700),
    _Write('Mesures des stations', 60, 90),
    _Arrow(250, 150, 252, 392, -30),
    _Wait(2800),
    _Tap(386, 803),
  ],
  [
    _Show('drawer_snow'),
    _Wait(500),
    _Write('Prévoir la météo', 110, 640, 42, true),
    _Write('heure par heure', 125, 688, 42, true),
    _Arrow(170, 632, 190, 212, 40),
    _Wait(1500),
    _Tap(358, 190),
  ],
  [
    _Show('temp'),
    _Wait(700),
    _Write('Faites défiler', 40, 640),
    _Write('le temps', 70, 688),
    _Arrow(60, 735, 32, 782, 30),
    _Wait(800),
    _Tap(32, 796),
    _Show('temp_scrub'),
    _Arrow(150, 190, 190, 62, -30),
    _Write('Date et heure', 110, 200),
    _Wait(2800),
    _Tap(386, 803),
  ],
  [
    _Show('drawer_temp'),
    _Wait(500),
    _Write('Régler Spot', 150, 690, 46, true),
    _Arrow(250, 745, 338, 815, -30),
    _Wait(1500),
    _Tap(340, 835),
  ],
  [
    _Show('settings'),
    _Wait(700),
    _Write('Choisir ses modèles', 150, 330, 40),
    _Arrow(260, 360, 190, 300, 30),
    _Wait(3000),
  ],
];

const _fadeMs = 450, _arrowMs = 600, _headMs = 150, _tapMs = 650;

int _writeMs(String t) => math.max(500, t.length * 55);

/// Un élément placé sur la ligne du temps.
class _Item {
  _Item(this.op, this.t0, this.dur, this.gen);
  final _Op op;
  final int t0, dur, gen;
}

class _Timeline {
  _Timeline() {
    var t = 0, gen = 0;
    for (final scene in _scenes) {
      gen++;
      clears.add(t);
      for (final op in scene) {
        switch (op) {
          case _Show():
            shows.add(_Item(op, t, _fadeMs, gen));
            t += _fadeMs;
          case _Wait(:final ms):
            t += ms;
          case _Write(:final text):
            final d = _writeMs(text);
            items.add(_Item(op, t, d, gen));
            t += d;
          case _Arrow():
            items.add(_Item(op, t, _arrowMs + _headMs, gen));
            t += _arrowMs + _headMs;
          case _Tap():
            items.add(_Item(op, t, _tapMs, gen));
            t += _tapMs;
          case _Clear():
            gen++;
            clears.add(t);
        }
      }
    }
    end = t + 1000;
  }

  final shows = <_Item>[];
  final items = <_Item>[];
  final clears = <int>[];
  late final int end;

  int genAt(int t) => clears.where((c) => c <= t).length;
}

final _timeline = _Timeline();

// ---------------------------------------------------------------------------

class TutorialPage extends StatefulWidget {
  const TutorialPage({super.key});

  @override
  State<TutorialPage> createState() => _TutorialPageState();
}

class _TutorialPageState extends State<TutorialPage>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  int _t = 0;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) {
      setState(() => _t = d.inMilliseconds);
      if (_t >= _timeline.end) _close();
    })..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final s in _timeline.shows) {
      precacheImage(AssetImage(_asset((s.op as _Show).img)), context);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _ticker.stop();
    Navigator.of(context).maybePop();
  }

  static String _asset(String n) => 'assets/tuto/$n.jpg';

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final gen = _timeline.genAt(t);
    // Les deux dernières captures affichées : fondu de l'une à l'autre.
    final shown = _timeline.shows.where((s) => s.t0 <= t).toList();
    final layers = <Widget>[
      for (final s in shown.skip(math.max(0, shown.length - 2)))
        Positioned.fill(
          child: Opacity(
            opacity: ((t - s.t0) / s.dur).clamp(0.0, 1.0),
            child: Image.asset(
              _asset((s.op as _Show).img),
              fit: BoxFit.fill,
              gaplessPlayback: true,
            ),
          ),
        ),
    ];
    final visible = _timeline.items
        .where((i) => i.gen == gen && i.t0 <= t)
        .toList();
    for (final i in visible) {
      final p = ((t - i.t0) / i.dur).clamp(0.0, 1.0);
      switch (i.op) {
        case final _Write w:
          layers.add(Positioned(left: w.x, top: w.y, child: _Ink(w, p)));
        case _Tap(:final x, :final y):
          if (p < 1) {
            final r = 10 * (0.6 + 2.0 * Curves.easeOut.transform(p));
            layers.add(
              Positioned(
                left: x - r,
                top: y - r,
                child: Opacity(
                  opacity: 1 - p,
                  child: Container(
                    width: 2 * r,
                    height: 2 * r,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0x40E3262B),
                      border: Border.all(color: _red, width: 3),
                    ),
                  ),
                ),
              ),
            );
          }
        default:
      }
    }
    final arrows = [
      for (final i in visible)
        if (i.op case final _Arrow a) (a, ((t - i.t0) / i.dur).clamp(0.0, 1.0)),
    ];
    layers.add(
      Positioned.fill(
        child: IgnorePointer(child: CustomPaint(painter: _Arrows(arrows))),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _close(),
        onPanDown: (_) => _close(),
        child: Semantics(
          label: 'Tuto de Spot. Touchez l\'écran pour le fermer.',
          child: SafeArea(
            child: Center(
              child: FittedBox(
                child: SizedBox(
                  width: _w,
                  height: _h,
                  child: ClipRect(child: Stack(children: layers)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _red = Color(0xFFE3262B);

/// Texte manuscrit qui se dévoile de gauche à droite.
class _Ink extends StatelessWidget {
  const _Ink(this.w, this.progress);
  final _Write w;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: progress,
        child: Text(
          w.text,
          softWrap: false,
          style: TextStyle(
            fontFamily: 'SpotInk',
            fontSize: w.size,
            height: 1,
            fontWeight: FontWeight.w700,
            fontVariations: const [FontVariation('wght', 700)],
            color: _red,
            shadows: w.dark
                ? null
                : const [
                    Shadow(color: Colors.white, blurRadius: 3),
                    Shadow(color: Colors.white, blurRadius: 6),
                    Shadow(color: Color(0xB3FFFFFF), blurRadius: 10),
                  ],
          ),
        ),
      ),
    );
  }
}

/// Flèches tracées à la main, puis leur pointe.
class _Arrows extends CustomPainter {
  _Arrows(this.arrows);
  final List<(_Arrow, double)> arrows;

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
    final pen = Paint()
      ..color = _red
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const total = _arrowMs + _headMs;
    for (final (a, p) in arrows) {
      final mx = (a.x1 + a.x2) / 2, my = (a.y1 + a.y2) / 2;
      final dx = a.x2 - a.x1, dy = a.y2 - a.y1;
      final len = math.max(1.0, math.sqrt(dx * dx + dy * dy));
      final cx = mx - dy / len * a.bend, cy = my + dx / len * a.bend;
      final path = Path()
        ..moveTo(a.x1, a.y1)
        ..quadraticBezierTo(cx, cy, a.x2, a.y2);
      final draw = Curves.easeOut.transform(
        (p * total / _arrowMs).clamp(0.0, 1.0),
      );
      final PathMetric m = path.computeMetrics().first;
      final part = m.extractPath(0, m.length * draw);
      canvas.drawPath(part, glow);
      canvas.drawPath(part, pen);
      if (p * total >= _arrowMs) {
        final ang = math.atan2(a.y2 - cy, a.x2 - cx);
        const h = 18.0, s = 0.5;
        final head = Path()
          ..moveTo(a.x2 - h * math.cos(ang - s), a.y2 - h * math.sin(ang - s))
          ..lineTo(a.x2, a.y2)
          ..lineTo(a.x2 - h * math.cos(ang + s), a.y2 - h * math.sin(ang + s));
        canvas.drawPath(head, glow);
        canvas.drawPath(head, pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Arrows old) => true;
}
