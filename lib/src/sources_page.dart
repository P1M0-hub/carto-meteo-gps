import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'spot_brand.dart';
import 'v3.dart';
import 'weather.dart';

/// Page « Sources des données » : d'où vient chaque flux, avec quel pas de
/// temps et sur quelle période.
class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});

  static const _flux = <List<String>>[
    ['Flux', 'Modèle ou source', 'Organisme', 'Maille'],
    [
      'Température, nébulosité, précipitations, vent',
      'Modèle ou pays choisi sur la carte ; en mode Pimotatique, le '
          'modèle le plus précis du pays, puis le suivant',
      'voir « Modèles météo »',
      '1 à 9 km',
    ],
    [
      'Précipitations des 3 dernières heures',
      'Radar : composite européen OPERA, intensité au sol (CC BY 4.0) ; '
          'pluie ou neige d\'après la prévision ; l\'Italie ne le partage pas',
      'EUMETNET (Météo-France, MétéoSuisse, GeoSphere, DWD…)',
      '2 km',
    ],
    [
      'Précipitations de l\'heure qui vient',
      'Radar prolongé : le mouvement des 3 dernières images OPERA est '
          'poursuivi pendant 1 h 30. C\'est une estimation, qui ne voit pas '
          'les averses qui naissent ou s\'éteignent',
      'calcul de Spot',
      '2 km',
    ],
    [
      'Nuages de la vue 3D',
      'Heure actuelle, de jour : position d\'après l\'image « type de nuage » '
          'du satellite Meteosat (contains modified EUMETSAT Meteosat data '
          '2026, CC BY 4.0). La nuit et les autres heures : grille de la '
          'prévision. Hauteur : toujours la prévision',
      'EUMETSAT, modèles météo',
      '1 à 2 km (satellite)',
    ],
    [
      'Météogramme',
      'Pimotatique (par défaut) : pour chaque heure et chaque variable, le '
          'modèle le plus précis du pays qui la donne ; ou le modèle choisi',
      'voir « Modèles météo »',
      '1 à 9 km',
    ],
    [
      'Eau dans la neige (fiche d\'un point)',
      'Hauteur de neige de la fiche × densité de la neige du modèle ECMWF IFS',
      'Open-Meteo, ECMWF',
      '25 km (densité)',
    ],
    [
      'Type de neige (fiche d\'un point)',
      'Estimation d\'après 7 jours de météo : dégel et regel de la surface, '
          'neige, pluie et rafales. Sans l\'orientation des pentes ni les '
          'passages (damé, trafolée). Sans rapport avec le danger d\'avalanche',
      'Open-Meteo, ECMWF IFS',
      '9 km',
    ],
    [
      'Ensoleillement',
      'Modèle choisi sur la carte (Automatique par défaut)',
      'voir « Modèles météo »',
      'variable',
    ],
    [
      'Neige fraîche',
      'Modèles ICON-CH1 (aujourd\'hui) et ICON-CH2 (4 jours suivants), Alpes '
          'seulement. 1 cm de neige par mm d\'eau : la neige froide et légère '
          'peut donner davantage. Jours passés : prévision gardée, pas une '
          'mesure',
      'MétéoSuisse',
      '1 à 2 km',
    ],
    [
      'Hauteur de neige',
      'Modèle ICON-CH1 : estimation, souvent trop haute sous 2000 m, '
          'affinée avec le relief pour la lisibilité. En France, recalée sur '
          'les épaisseurs des bulletins d\'avalanche. En Suisse, cartes du '
          'SLF (hauteur, et hauteur relative à la moyenne 1991-2020) quand elles sont disponibles',
      'MétéoSuisse ; Météo-France (via Camptocamp) ; SLF',
      '1 km ; cartes du SLF : 250 m et 1 km',
    ],
    [
      'Skiabilité',
      'Note de 0 à 5 par zone de bulletin d\'avalanche, selon la hauteur '
          'moyenne de neige d\'ICON-CH1, corrigée près des stations et des '
          'relevés du SLF, et d\'après les bulletins en France. Ailleurs, sans '
          'mesure',
      'MétéoSuisse ; SLF ; Météo-France ; contours EAWS',
      'par zone',
    ],
    [
      'Relief sous la hauteur de neige',
      'Modèle numérique de terrain Copernicus GLO-90',
      '© DLR e.V. 2010-2014, © Airbus Defence and Space GmbH 2014-2018, '
          'fourni par l\'UE et l\'ESA (Copernicus) ; tous droits réservés',
      '250 m',
    ],
    [
      'Vue satellite Copernicus',
      'Images des satellites Sentinel-2 : neige ou sol nu, d\'après le '
          'classement officiel des images et, à l\'ombre, l\'indice de neige '
          'NDSI ; sous les nuages, l\'image précédente. Carte dézoomée : '
          'version simplifiée, ombres estimées. Pas de hauteur de '
          'neige ; la neige cachée sous les arbres peut manquer',
      'Copernicus (UE, ESA), images hébergées par Element 84 et AWS',
      '20 m (160 à 320 m carte dézoomée)',
    ],
    [
      'Risque d\'avalanche',
      'Bulletins officiels réunis par l\'EAWS (avalanche.report) ; '
          'texte complet et PDF du BRA via l\'API de Camptocamp, '
          'bulletin suisse via le SLF',
      'Météo-France, SLF, services italiens, autrichiens, bavarois, slovènes',
      'par massif',
    ],
    [
      'Pentes > 30°',
      'Cartes des pentes',
      'IGN (France), swisstopo (Suisse)',
      '—',
    ],
    [
      'Isobares',
      'Pression au niveau de la mer (modèle choisi, sinon Automatique), '
          'zone d\'au moins 8° x 5° autour de la carte',
      'voir « Modèles météo »',
      'grille 12 x 10',
    ],
    [
      'Orages',
      'Énergie convective CAPE et code météo « orage » '
          '(modèle choisi, sinon Automatique)',
      'voir « Modèles météo »',
      '1 à 9 km',
    ],
    [
      'Carte d\'ensemble des Alpes (Spot Neige, vue de loin)',
      'Routes, lacs, frontières et noms : © OpenStreetMap contributors (ODbL), '
          'obtenus par Overture Maps (16 décembre 2026). Relief : Terrain '
          'Tiles de Mapzen (AWS Open Data) ; Europe terrain data produced '
          'using Copernicus data and information funded by the European Union '
          '- EU-DEM layers ; Austria terrain data © offene Daten Österreichs – '
          'Digitales Geländemodell (DGM) Österreich ; SRTM terrain data '
          'courtesy of the U.S. Geological Survey',
      'OpenStreetMap, Mapzen',
      '—',
    ],
    [
      'Sorties ski de rando',
      'Sorties publiées sur camptocamp.org et ses sites partenaires '
          '(skitour.fr, gipfelbuch.ch, bivouak.net, gulliver.it, '
          'skitourenportal.eu, on-ice.it), via l\'API de Camptocamp ; '
          'traces GPS et détails des sorties Skitour via l\'API skitour.fr '
          '(CC BY-NC-ND 4.0, auteur cité, lien vers la sortie)',
      'Camptocamp, Skitour',
      '—',
    ],
    if (isV3)
      [
        'Itinéraires à ski (Sorties, Face en 3D)',
        'Traces de randonnée hivernale de la Fondation Petzl et de '
            'Skitourenguru.ch, diffusées par l\'IGN (Licence Ouverte)',
        'Fondation Petzl, Skitourenguru, IGN',
        '—',
      ],
    [
      'Balises de vent en direct',
      'Mesures réunies par winds.mobi (usage non commercial) et l\'API '
          'OpenWindMap ; API du SLF en secours',
      'SLF, OpenWindMap (Pioupiou), FFVL, Holfuy, MétéoSuisse, Windspots, '
          'aéroports (METAR)…',
      'par balise',
    ],
    [
      'Refuges et cabanes',
      'Refuges, cabanes, gîtes et points d\'eau de refuges.info '
          '(CC BY-SA 2.0) et de camptocamp.org (CC BY-SA 3.0)',
      'refuges.info, Camptocamp',
      '—',
    ],
    ['Webcams', 'Windy Webcams', 'Windy', '—'],
  ];

  static const _pas = <List<String>>[
    ['Flux', 'Pas entre deux données', 'Période couverte'],
    ['Pentes', 'fixe', '—'],
    ['Température, nébulosité, précipitations, vent', '1 h', '3 jours'],
    ['Radar de précipitations', '15 min', '3 dernières heures'],
    ['Radar prolongé', '15 min', '1 h 30 après la dernière image'],
    ['Isobares, orages', '1 h', '3 jours'],
    ['Nuages de la vue 3D (satellite)', '10 min', 'dernière image'],
    ['Ensoleillement', '24 h (% de la journée)', '7 jours'],
    [
      'Risque d\'avalanche',
      '24 h (un bulletin par jour)',
      'hier, aujourd\'hui, demain',
    ],
    ['Hauteur de neige', '24 h (carte du matin)', 'le jour même'],
    [
      'Enneigement Copernicus',
      'un passage tous les 2 à 5 jours',
      '30 derniers jours',
    ],
    [
      'Neige fraîche',
      '24 h (cumul du jour)',
      '2 jours passés, aujourd\'hui, 4 jours à venir',
    ],
    ['Stations SLF', '24 h (mesure du jour)', '7 derniers jours'],
    [
      'Sorties ski de rando',
      'à chaque déplacement de la carte',
      '7 derniers jours',
    ],
    [
      'Balises de vent',
      '2 à 60 min selon le réseau (actualisées toutes les 5 min)',
      'dernière mesure, 3 h au plus',
    ],
    ['Webcams', 'image du moment', '—'],
    ['Météogramme', '1 h', '5 jours'],
  ];

  @override
  Widget build(BuildContext context) {
    final title = Theme.of(context).textTheme.titleSmall
        ?.copyWith(color: spotYellow, letterSpacing: 1.5);
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
      child: Text(t.toUpperCase(), style: title),
    );
    Widget note(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Text(
        t,
        style: const TextStyle(fontSize: 12.5, color: Colors.white60),
      ),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text('Sources des données'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          section('Modèles et sources par flux'),
          _table(_flux, const [1.3, 1.6, 1.3, 0.8]),
          note(
            'Toutes les prévisions météo passent par Open-Meteo.com '
            '(CC BY 4.0).',
          ),
          section('Pas de temps et périodes'),
          _table(_pas, const [1.6, 1.2, 1.2]),
          note(
            'Les modèles sont recalculés plusieurs fois par jour par leurs '
            'organismes (toutes les 1 à 12 h selon le modèle), le bulletin '
            'd\'avalanche une fois par jour. Spot garde sur le téléphone '
            'toutes les données météo déjà chargées et ne les redemande qu\'à '
            'la sortie d\'un nouveau calcul du modèle (1 h pour Open-Meteo '
            'auto). La grille des couches est fixe : déplacer la carte ne '
            'recharge que les nouveaux points.',
          ),
          section('Modèles météo'),
          _table(
            [
              const ['Modèle', 'Organisme, maille, échéance'],
              for (final m in weatherModels) [m.name, m.detail],
            ],
            const [0.8, 2.2],
          ),
          section('Mode Pimotatique : modèles par pays'),
          _table(
            [
              const ['Pays', 'Du plus précis au moins précis'],
              for (final c in modelCountries) [c.name, c.model.detail],
            ],
            const [0.8, 2.2],
          ),
          section('Recherche des lieux'),
          _table(
            const [
              ['Zone', 'Lieux embarqués (sans réseau)'],
              [
                'France',
                'Communes, hameaux et quartiers : IGN, ADMIN EXPRESS et '
                    'BD TOPO (licence ouverte Etalab 2.0)',
              ],
              [
                'Suisse, Italie',
                'Tous les lieux habités : GeoNames (CC BY 4.0)',
              ],
              [
                'Reste de l\'Europe',
                'Localités de 500 habitants ou plus : GeoNames (CC BY 4.0)',
              ],
              [
                'Sommets',
                'Environ 21 000 sommets, surtout dans les Alpes et les '
                    'Pyrénées : contributeurs de camptocamp.org (CC BY-SA 3.0)',
              ],
            ],
            const [0.8, 2.2],
          ),
          note(
            'Avec du réseau, la recherche est complétée par celle '
            'd\'Open-Meteo (GeoNames, monde entier).',
          ),
          section('Fonds de carte'),
          _table(
            [
              const ['Fond', 'Source'],
              for (final l in allBaseLayers) [l.name, l.attribution],
            ],
            const [1.3, 1.7],
          ),
        ],
      ),
    );
  }

  Widget _table(List<List<String>> rows, List<double> flex) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Table(
      columnWidths: {
        for (var i = 0; i < flex.length; i++) i: FlexColumnWidth(flex[i]),
      },
      border: const TableBorder(
        horizontalInside: BorderSide(color: Colors.white24, width: 0.5),
      ),
      children: [
        for (var r = 0; r < rows.length; r++)
          TableRow(
            children: [
              for (final c in rows[r])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Text(
                    c,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: r == 0 ? spotYellow : Colors.white,
                      fontWeight: r == 0 ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}
