import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'spot_brand.dart';

/// Lien de téléchargement de la dernière version de Spot.
const spotDownloadUrl =
    'https://github.com/P1M0-hub/spot-versions/releases/latest/download/spot.apk';

/// Site de Spot (serveur maxofficine).
const spotSiteUrl = 'https://spot.maxofficine.fr';

/// Version web (iPhone, Windows, Mac…), publiée sur GitHub Pages.
const spotWebUrl = 'https://p1m0-hub.github.io/spot-versions/';

/// Ouvre le partage Android (mail, copie, WhatsApp…) avec le lien de Spot.
Future<void> shareSpot(BuildContext context) async {
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      subject: 'Spot',
      text:
          'Spot : cartes, météo, neige et vent en montagne.\n'
          'Site : $spotSiteUrl\n'
          'Télécharger l\'appli Android : $spotDownloadUrl\n'
          'Ou l\'ouvrir dans le navigateur (iPhone, ordinateur) : $spotWebUrl',
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

/// Bouton « Partager Spot » avec un éclat : un reflet lumineux traverse le
/// bouton et un halo jaune s'allume, comme le point jaune de l'accueil.
class ShareSpotButton extends StatefulWidget {
  const ShareSpotButton({super.key});

  @override
  State<ShareSpotButton> createState() => _ShareSpotButtonState();
}

class _ShareSpotButtonState extends State<ShareSpotButton>
    with SingleTickerProviderStateMixin {
  // Un éclat de 1,4 s puis une pause : 3,2 s par cycle, sans fin.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        // Phase active : les 44 premiers % du cycle.
        final p = (_c.value / 0.44).clamp(0.0, 1.0);
        final active = _c.value < 0.44;
        final glow = active ? math.sin(math.pi * p) : 0.0;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              if (glow > 0)
                BoxShadow(
                  color: spotYellow.withValues(alpha: 0.55 * glow),
                  blurRadius: 6 + 14 * glow,
                  spreadRadius: 1.5 * glow,
                ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              children: [
                child!,
                if (active)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: FractionalTranslation(
                        // Le reflet glisse de gauche à droite.
                        translation: Offset(-1 + 2 * p, 0),
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.skewX(-0.35),
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(0x00FFFFFF),
                                  Color(0xAAFFFFFF),
                                  Color(0x00FFFFFF),
                                ],
                                stops: [0.35, 0.5, 0.65],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
      child: Material(
        color: spotYellow,
        child: InkWell(
          onTap: () => shareSpot(context),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.share, color: Colors.black),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Partager Spot',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: Colors.black54),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
