import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_animations.dart';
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

/// Sur fond noir, le logo monte de sa place à l'accueil ([from]) jusqu'en
/// haut, puis les noms des modes apparaissent l'un après l'autre. À la fin,
/// [onDone] est appelé.
class ModesIntro extends StatefulWidget {
  const ModesIntro({super.key, required this.from, required this.onDone});
  final SpotLayout from;
  final VoidCallback onDone;

  static const duration = Duration(seconds: 13);

  /// Ordre des noms à l'écran.
  static const order = [SpotMode.simple, SpotMode.neige, SpotMode.vent];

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

  double get _seconds => _c.value * ModesIntro.duration.inSeconds;

  /// Avancement (0 à 1), adouci, entre [from] et [from] + [length] secondes.
  double _at(double from, [double length = 0.7]) =>
      Curves.easeOut.transform(((_seconds - from) / length).clamp(0, 1));

  // Maquette agrandie ou réduite en entier selon l'écran. Téléphone couché,
  // les modes passent à droite du logo.
  static const _w = 412.0, _logo = 250.0, _side = 18.0;
  static const _tall = Size(_w, 640), _wide = Size(2 * _w, 420);

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return Semantics(
      label:
          '3 modes au choix. '
          '${[for (final m in ModesIntro.order) '${m.title} : ${m.slogan}.'].join(' ')} '
          'Pour changer de mode : le soleil, puis Menu.',
      excludeSemantics: true,
      child: ColoredBox(
        color: Colors.black,
        child: LayoutBuilder(
          builder: (context, box) {
            final room = Size(
              box.maxWidth - pad.horizontal,
              box.maxHeight - pad.vertical - 24,
            );
            final wide = room.width > room.height;
            final page = wide ? _wide : _tall;
            final k = math.min(
              1.6,
              math.min(room.width / page.width, room.height / page.height),
            );
            final at = Offset(
              pad.left + (room.width - page.width * k) / 2,
              pad.top + 12 + (room.height - page.height * k) * 0.4,
            );
            final to = SpotLayout.at(
              at + Offset((_w - _logo) / 2, wide ? 100 : 0) * k,
              _logo * k,
            );
            return AnimatedBuilder(
              animation: _c,
              builder: (_, _) {
                final logo = SpotLayout.lerp(
                  widget.from,
                  to,
                  Curves.easeInOutCubic.transform((_seconds / 1).clamp(0, 1)),
                );
                return ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      SpotWord(layout: logo),
                      Positioned.fromRect(
                        rect: logo.dot,
                        child: SpotLogo(size: logo.dot.width),
                      ),
                      Positioned(
                        left: at.dx,
                        top: at.dy,
                        child: Transform.scale(
                          scale: k,
                          alignment: Alignment.topLeft,
                          child: SizedBox.fromSize(
                            size: page,
                            child: _texts(wide),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _texts(bool wide) => Stack(
    clipBehavior: Clip.none,
    children: [
      _line('3 modes au choix', wide ? 222 : 116, 27, _at(1.1)),
      for (final (i, m) in ModesIntro.order.indexed)
        ..._mode(
          m,
          Offset(wide ? _w : 0, (wide ? 8 : 186) + i * 142),
          2 + i * 2.3,
        ),
      _line(
        'Pour changer : le soleil, puis « Menu ».',
        wide ? 290 : 612,
        15,
        _at(9),
        color: Colors.white70,
      ),
    ],
  );

  List<Widget> _mode(SpotMode m, Offset at, double from) {
    const width = _w - 2 * _side;
    final p = _at(from);
    return [
      Positioned(
        left: at.dx + _side,
        top: at.dy + 14 * (1 - p),
        child: Opacity(
          opacity: p,
          child: CustomPaint(
            size: const Size(width, width * wordmarkAspect),
            painter: WordmarkPainter(m, fullWidth: at.dx == 0),
          ),
        ),
      ),
      _line(m.slogan, at.dy + 87, 24, _at(from + 0.6), left: at.dx),
    ];
  }

  /// Une ligne centrée, dans la police fine des tutos.
  Widget _line(
    String text,
    double top,
    double size,
    double opacity, {
    Color color = Colors.white,
    double left = 0,
  }) => Positioned(
    left: left,
    width: _w,
    top: top,
    child: Opacity(
      opacity: opacity,
      child: Text(
        text,
        textAlign: TextAlign.center,
        softWrap: false,
        // La maquette est déjà mise à l'échelle de l'écran.
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontFamily: 'SpotFin',
          fontWeight: FontWeight.w200,
          fontSize: size,
          color: color,
        ),
      ),
    ),
  );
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
