import 'package:material_ui/material_ui.dart';

/// Mention de droit d'auteur affichée dans l'appli (Paramètres, version web).
const spotCopyright = '© 2026 Jérôme PETER. Tous droits réservés.';

/// Page « Droits d'auteur et conditions d'utilisation » : même texte que le
/// fichier LICENSE à la racine du dépôt.
class LegalPage extends StatelessWidget {
  const LegalPage({super.key});

  static const _sections = <(String, String)>[
    (
      'Droits d\'auteur',
      'Spot (code, application Android, version web, applications de '
          'bureau), ainsi que son nom, son logo, ses icônes, ses écrans et sa '
          'documentation, sont la propriété exclusive de Jérôme PETER et sont '
          'protégés par le droit d\'auteur (Code de la propriété '
          'intellectuelle, articles L.111-1 et suivants et L.112-2).',
    ),
    (
      'Usage autorisé',
      'Les personnes à qui Jérôme PETER a remis l\'application peuvent '
          'l\'installer et l\'utiliser gratuitement, pour leur usage personnel '
          'et non commercial.',
    ),
    (
      'Interdictions',
      'Sauf accord écrit préalable de Jérôme PETER, il est interdit de '
          'copier, reproduire ou rediffuser tout ou partie de l\'application '
          'ou de son code ; de la modifier ou d\'en créer des œuvres '
          'dérivées ; de la décompiler ou d\'en faire de l\'ingénierie '
          'inverse, hors des cas permis par l\'article L.122-6-1 ; de la '
          'vendre, la louer ou l\'exploiter commercialement ; de supprimer '
          'cette mention de droit d\'auteur.',
    ),
    (
      'Données de tiers',
      'Les cartes, prévisions, bulletins d\'avalanche, sorties et webcams '
          'affichés appartiennent à leurs producteurs (swisstopo, IGN, '
          'OpenTopoMap, Open-Meteo, MétéoSuisse, Météo-France, SLF, EAWS, '
          'Camptocamp, Skitour, Windy…) et restent soumis à leurs propres '
          'licences, citées dans « Sources des données ».',
    ),
    (
      'Code source consultable',
      'Le code source de Spot est public pour que chacun puisse le lire. '
          'Cette publication ne vaut pas licence : lire le code n\'autorise '
          'ni à le copier, ni à le modifier, ni à le réutiliser.',
    ),
    (
      'Absence de garantie',
      'Spot est fourni « tel quel », sans garantie. Les informations '
          'affichées (météo, neige, risque d\'avalanche, pentes) sont '
          'indicatives et ne remplacent ni les bulletins officiels ni votre '
          'jugement en montagne. Jérôme PETER ne peut être tenu responsable '
          'des dommages liés à leur utilisation.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('Conditions d\'utilisation'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Text(
            spotCopyright,
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          for (final (title, body) in _sections) ...[
            const SizedBox(height: 20),
            Text(
              title,
              style: const TextStyle(
                color: Color(0xFFFFD400),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: const TextStyle(color: Colors.white70, height: 1.4),
            ),
          ],
        ],
      ),
    );
  }
}
