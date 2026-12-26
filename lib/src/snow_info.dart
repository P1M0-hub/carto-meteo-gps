import 'snow.dart';

/// Textes du bouton « i » des vues de neige : fonctionnement, limites, sources.
typedef InfoSections = List<(String, String)>;

const freshSnowInfo = <(String, String)>[
  (
    'Ce que montre la carte',
    'Neige prévue sur la journée affichée, en cm. Faites glisser la barre pour '
        'changer de jour. Touchez la carte pour lire la valeur.',
  ),
  (
    'Calcul',
    'Le modèle météo prévoit une quantité d\'eau tombée en neige. L\'appli '
        'compte 1 cm de neige pour 1 mm d\'eau.',
  ),
  (
    'Limites',
    'C\'est une prévision, pas une mesure, même pour les jours passés. Une '
        'neige froide et légère peut être plus épaisse. Le vent et le tassement '
        'ne sont pas comptés. Alpes seulement.',
  ),
  (
    'Sources',
    'MétéoSuisse, modèles ICON-CH1 (aujourd\'hui) et ICON-CH2 (jours '
        'suivants), préparés une fois par jour.',
  ),
];

InfoSections snowInfo(SnowView view) => switch (view) {
  SnowView.depth => const [
    (
      'Ce que montre la carte',
      'Épaisseur de neige au sol aujourd\'hui, en cm. Touchez la carte pour '
          'lire la valeur.',
    ),
    (
      'Calcul',
      'Le modèle suisse calcule la neige au sol tous les kilomètres environ. En '
          'France, la carte est recalée sur les hauteurs de neige des '
          'bulletins d\'avalanche. Le relief est ajouté pour la lecture.',
    ),
    (
      'Limites',
      'Estimation à l\'échelle d\'un versant : ni les accumulations dues au vent, '
          'ni les couloirs, ni les crêtes dégarnies n\'apparaissent. Près de '
          'la France, le côté italien peut être trop bas, car il n\'est presque '
          'pas corrigé.',
    ),
    (
      'Sources',
      'MétéoSuisse, modèle ICON-CH1, une fois par jour. Bulletins de '
          'Météo-France, lus chez Camptocamp.',
    ),
  ],
  SnowView.zones => const [
    (
      'Ce que montre la carte',
      'Le chiffre est la hauteur moyenne de neige, en cm, de chaque zone de '
          'bulletin d\'avalanche, dans la tranche d\'altitude choisie. Touchez '
          'une zone pour lire toutes ses valeurs.',
    ),
    (
      'Calcul',
      'Chaque palier de 250 m compte autant dans la moyenne, pour comparer '
          'des zones au relief différent. La France est recalée sur les '
          'bulletins d\'avalanche, la Suisse sur les stations de mesure.',
    ),
    (
      'Skiabilité',
      'Indice de 0 (rouge) à 5 (bleu foncé), selon l\'épaisseur totale de neige. '
          'Il monte d\'un point à chaque palier atteint :\n'
          '• de 500 à 1000 m : 5, 10, 20, 30 et 40 cm ;\n'
          '• de 1000 à 2000 m : 10, 20, 40, 60 et 80 cm ;\n'
          '• de 2000 à 3000 m : 15, 30, 60, 90 et 120 cm.\n'
          'La couleur de la zone est la moyenne de ces tranches. Sans neige '
          'nulle part : pas de couleur. Cet indice ne dit rien de la qualité '
          'de la neige ni du danger d\'avalanche.',
    ),
    (
      'Limites',
      'Une moyenne cache de forts écarts selon le versant et le vent. '
          'L\'Italie, l\'Autriche, l\'Allemagne et la Slovénie ne sont presque '
          'pas corrigées : la fiche de la zone indique « sans mesure ». Zone '
          'vide : pas assez de terrain à cette altitude.',
    ),
    (
      'Sources',
      'MétéoSuisse, modèle ICON-CH1, une fois par jour. Stations du SLF. '
          'Bulletins de Météo-France, lus chez Camptocamp. Contours des '
          'zones : EAWS.',
    ),
  ],
  SnowView.satellite => const [
    (
      'Ce que montre la carte',
      'Montre où le sol est enneigé ou nu, pas l\'épaisseur. Zoomez pour '
          'afficher la vue, puis encore pour le détail.',
    ),
    (
      'Calcul',
      'L\'appli prend l\'image sans nuage la plus récente des 30 derniers jours. À '
          'l\'ombre, elle déduit la neige de la lumière renvoyée par le sol.',
    ),
    (
      'Données mobiles',
      'Le détail se charge seulement quand vous zoomez. Les images déjà vues '
          'restent en mémoire dans l\'appli.',
    ),
    (
      'Limites',
      'L\'image peut dater de plusieurs jours : regardez la date affichée. La '
          'neige cachée sous les arbres peut manquer.',
    ),
    ('Sources', 'Images Sentinel-2 du programme européen Copernicus.'),
  ],
  SnowView.relative => const [
    (
      'Ce que montre la carte',
      'Neige au sol comparée à la moyenne 1991-2020 du même jour. '
          '100 % = dans la moyenne.',
    ),
    ('Limites', 'Suisse seulement.'),
    ('Sources', 'SLF, institut suisse pour l\'étude de la neige.'),
  ],
};
