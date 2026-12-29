import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'install_env.dart';
import 'share_spot.dart';
import 'spot_brand.dart';

/// Proposition d'installer Spot, dans la version web seulement : sur la page
/// d'ouverture et en haut du Menu.
///  - iPhone et iPad : « Installer Spot » explique l'ajout du site à l'écran
///    d'accueil (Apple ne laisse pas un site le faire lui-même) ;
///  - ailleurs : « Installer l'application » mène à l'appli Android.
enum InstallTarget {
  ios('Installer Spot', 'Comme une appli, en plein écran.'),
  android(
    'Installer l\'application',
    'En plus du site : la trace GPS et les cartes sans réseau.',
  ),
  computer(
    'Installer l\'application',
    'Pour les téléphones et tablettes Android.',
  );

  const InstallTarget(this.label, this.detail);
  final String label, detail;
}

/// L'appareil, d'après son navigateur. Un iPad se présente comme un Mac : seul
/// son écran tactile le distingue.
InstallTarget installTargetFor(String userAgent, int touchPoints) {
  if (RegExp('iPhone|iPad|iPod').hasMatch(userAgent) ||
      (userAgent.contains('Macintosh') && touchPoints > 1)) {
    return InstallTarget.ios;
  }
  return userAgent.contains('Android')
      ? InstallTarget.android
      : InstallTarget.computer;
}

/// Ce qu'on propose ici. Null : appli Android, ou Spot déjà sur l'écran
/// d'accueil d'un iPhone. [installed] : ouvert depuis l'écran d'accueil ; sur
/// Android, l'appli reste alors proposée, dans le Menu seulement.
({InstallTarget target, bool installed})? installOffer = _readOffer();

({InstallTarget target, bool installed})? _readOffer() {
  final b = browserInfo();
  if (b == null) return null;
  final target = installTargetFor(b.userAgent, b.touchPoints);
  if (target == InstallTarget.ios && b.installed) return null;
  return (target: target, installed: b.installed);
}

/// À montrer sur la page d'ouverture. Null : rien.
InstallTarget? get openingInstallTarget => switch (installOffer) {
  (:final target, installed: false) => target,
  _ => null,
};

const _kSeen = 'installInviteSeen';

/// À la première visite, la page d'ouverture attend une réponse.
Future<bool> installInviteDue() async {
  if (openingInstallTarget == null) return false;
  final p = await SharedPreferences.getInstance();
  return !(p.getBool(_kSeen) ?? false);
}

Future<void> markInstallInviteSeen() async {
  final p = await SharedPreferences.getInstance();
  await p.setBool(_kSeen, true);
}

final _yellowButton = FilledButton.styleFrom(
  backgroundColor: spotYellow,
  foregroundColor: Colors.black,
);

/// Première visite : la proposition en grand, au-dessus du logo.
class InstallInvite extends StatelessWidget {
  const InstallInvite({
    super.key,
    required this.target,
    required this.onContinue,
  });
  final InstallTarget target;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 300,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          target.detail,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: _yellowButton.copyWith(
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(vertical: 16),
              ),
            ),
            onPressed: () => showInstallHelp(context, target),
            child: Text(
              target.label,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: onContinue,
          child: const Text(
            'Continuer sur le site',
            style: TextStyle(color: Colors.white70, fontSize: 15),
          ),
        ),
      ],
    ),
  );
}

/// Visites suivantes : un bandeau en haut de la page d'ouverture.
class InstallBand extends StatelessWidget {
  const InstallBand({super.key, required this.target});
  final InstallTarget target;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: SafeArea(
      bottom: false,
      child: Center(
        heightFactor: 1,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: spotYellow,
              side: const BorderSide(color: spotYellow),
            ),
            onPressed: () => showInstallHelp(context, target),
            icon: const Icon(Icons.install_mobile, size: 20),
            label: Text(target.label),
          ),
        ),
      ),
    ),
  );
}

/// Explique l'installation, étape par étape.
Future<void> showInstallHelp(
  BuildContext context,
  InstallTarget target,
) => showDialog<void>(
  context: context,
  builder: (ctx) => Theme(
    data: ThemeData.dark(),
    child: AlertDialog(
      backgroundColor: const Color(0xFF141414),
      title: Text(target.label),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: switch (target) {
            InstallTarget.ios => const [
              _Step(
                1,
                'Toucher Partager dans le navigateur. S\'il n\'est pas '
                'visible, toucher d\'abord les trois points « ··· ».',
                icon: Icons.ios_share,
              ),
              _Step(
                2,
                'Choisir « Sur l\'écran d\'accueil », en faisant défiler '
                'la liste si besoin.',
                icon: Icons.add_box_outlined,
              ),
              _Step(3, 'Toucher « Ajouter ».'),
              _Note(
                'Choix absent ? Ouvrir spot.maxofficine.fr dans Safari et '
                'recommencer.',
              ),
            ],
            InstallTarget.android => const [
              _Step(1, 'Toucher « Télécharger », puis ouvrir le fichier.'),
              _Step(
                2,
                'Si Android le demande, autoriser l\'installation depuis '
                'ce navigateur.',
              ),
              _Step(3, 'Toucher « Installer ».'),
              _Note(
                'Spot n\'est pas sur le Play Store : si Play Protect prévient '
                'que l\'appli est inconnue, toucher « Plus de détails », puis '
                '« Installer quand même ».',
              ),
            ],
            InstallTarget.computer => const [
              _Step(1, 'Ouvrir spot.maxofficine.fr sur le téléphone.'),
              _Step(
                2,
                'Android : toucher « Installer l\'application ».\n'
                'iPhone : toucher « Installer Spot ».',
              ),
              _Note('Sur ordinateur, Spot s\'utilise ici, sur le site.'),
            ],
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Fermer', style: TextStyle(color: Colors.white70)),
        ),
        if (target == InstallTarget.android)
          FilledButton(
            style: _yellowButton,
            onPressed: () => launchUrl(
              Uri.parse(spotDownloadUrl),
              mode: LaunchMode.externalApplication,
            ),
            child: const Text('Télécharger'),
          ),
      ],
    ),
  ),
);

class _Step extends StatelessWidget {
  const _Step(this.n, this.text, {this.icon});
  final int n;
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          child: Text(
            '$n',
            style: const TextStyle(
              color: spotYellow,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(child: Text(text, style: const TextStyle(height: 1.35))),
        if (icon case final i?)
          Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Icon(i, color: spotYellow),
          ),
      ],
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(color: Colors.white60, fontSize: 13, height: 1.35),
  );
}
