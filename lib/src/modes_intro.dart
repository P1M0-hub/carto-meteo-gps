import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_animations.dart';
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

/// Les textes s'écrivent à côté du mot « Spot » de l'accueil, puis
/// [onDone] est appelé.
class ModesIntro extends StatefulWidget {
  const ModesIntro({super.key, required this.layout, required this.onDone});
  final SpotLayout layout;
  final VoidCallback onDone;

  static const duration = Duration(seconds: 13);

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

  /// Avancement (0 à 1) d'un texte écrit de [from] à [to] secondes.
  double _at(double from, double to) =>
      ((_c.value * ModesIntro.duration.inSeconds - from) / (to - from)).clamp(
        0,
        1,
      );

  Widget _ink(
    String text,
    double size,
    double progress, {
    Color color = Colors.white,
  }) => ClipRect(
    child: Align(
      alignment: Alignment.centerLeft,
      widthFactor: progress,
      // Marge : les dernières lettres penchent hors de leur boîte.
      child: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Text(
          text,
          softWrap: false,
          // Place comptée au plus juste ; ces textes sont déjà grands.
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'SpotInk',
            fontSize: size,
            height: 1.2,
            fontVariations: const [FontVariation('wght', 600)],
            color: color,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Couché, le mot « Spot » est à droite : les textes passent à sa gauche.
    final wide = size.width > size.height;
    return Positioned(
      left: 0,
      right: wide ? size.width - widget.layout.origin.dx : 0,
      top: 0,
      bottom: wide ? 0 : size.height - widget.layout.wordTop,
      child: Semantics(
        label:
            '$modesIntroTitle. '
            '${[for (final m in SpotMode.values) '${m.title} : ${m.slogan}.'].join(' ')} '
            'Pour changer de mode : le soleil, puis Menu.',
        excludeSemantics: true,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.all(20),
            // Réduit en entier sur un petit écran ou couché.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 340,
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ink('Un Spot, trois modes', 38, _at(0.2, 1.2)),
                      const SizedBox(height: 26),
                      for (final (i, m) in SpotMode.values.indexed)
                        _mode(m, 1.6 + i * 2.4),
                      const SizedBox(height: 4),
                      _ink(
                        'Pour changer : le soleil, puis « Menu ».',
                        23,
                        _at(9, 10.4),
                        color: Colors.white70,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _mode(SpotMode m, double from) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Row(
      children: [
        Opacity(
          opacity: _at(from, from + 0.4),
          child: Icon(modeIcon(m), color: spotYellow, size: 40),
        ),
        const SizedBox(width: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ink(m.title, 34, _at(from + 0.1, from + 0.7), color: spotYellow),
            _ink(m.slogan, 23, _at(from + 0.8, from + 1.9)),
          ],
        ),
      ],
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
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpotWord(layout: layout),
              SpotDot(layout: layout, onTap: close),
              ModesIntro(layout: layout, onDone: close),
            ],
          ),
        ),
      ),
    );
  }
}
