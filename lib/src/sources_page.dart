import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'spot_brand.dart';
import 'weather.dart';

/// Page « Sources des données » : d'où vient chaque flux, avec quel pas de
/// temps et sur quelle période.
class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});

  static const _flux = <List<String>>[
    ['Flux', 'Modèle ou source', 'Organisme', 'Maille'],
    [
      'Température, nébulosité, précipitations, vent',
      'Modèle choisi dans le bandeau',
      'voir « Modèles météo »',
      '1 à 9 km',
    ],
    [
      'Météogramme',
      'Modèle choisi dans le météogramme',
      'voir « Modèles météo »',
      '1 à 9 km',
    ],
    [
      'Ensoleillement, neige fraîche',
      'Modèle choisi dans le bandeau (Automatique par défaut)',
      'voir « Modèles météo »',
      'variable',
    ],
    [
      'Hauteur de neige',
      'Auto : ICON-CH1, sinon ICON-D2, sinon le meilleur modèle ; '
          'ou la source choisie dans le bandeau',
      'MétéoSuisse, DWD…',
      'grille de 1,1 km',
    ],
    [
      'Neige relative (Suisse)',
      'Carte officielle du SLF : modèle de neige recalé sur ~440 stations, '
          'comparé à la moyenne 1991–2020 du même jour',
      'SLF (CC BY 4.0)',
      'grille de 1 km',
    ],
    [
      'Neige relative (ailleurs)',
      'Aujourd\'hui : ICON-CH2 ou ICON-D2 ; normale : ERA5-Land, '
          '10 hivers de 1991 à 2020 ; rien sous 10 cm de normale',
      'MétéoSuisse, DWD / Copernicus',
      'un point tous les ~5 km',
    ],
    [
      'Risque d\'avalanche',
      'Bulletins officiels réunis par l\'EAWS (avalanche.report)',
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
      'Sorties ski de rando',
      'Sorties publiées sur camptocamp.org et ses sites partenaires '
          '(skitour.fr, gipfelbuch.ch, bivouak.net, gulliver.it, '
          'skitourenportal.eu, on-ice.it), via l\'API de Camptocamp ; '
          'traces GPS et détails des sorties Skitour via l\'API skitour.fr '
          '(CC BY-NC-ND 4.0, auteur cité, lien vers la sortie)',
      'Camptocamp, Skitour',
      '—',
    ],
    ['Webcams', 'Windy Webcams', 'Windy', '—'],
  ];

  static const _pas = <List<String>>[
    ['Flux', 'Pas entre deux données', 'Période couverte'],
    ['Pentes', 'fixe', '—'],
    ['Température, nébulosité, précipitations, vent', '1 h', '3 jours'],
    ['Isobares, orages', '1 h', '3 jours'],
    ['Ensoleillement', '24 h (% de la journée)', '7 jours'],
    [
      'Risque d\'avalanche',
      '24 h (un bulletin par jour)',
      'hier, aujourd\'hui, demain',
    ],
    ['Hauteur de neige', '1 h', 'environ 2 jours'],
    ['Neige relative', '1 h (SLF : 1 fois par jour)', 'aujourd\'hui'],
    [
      'Neige fraîche',
      '24 h (cumul du jour)',
      '2 jours passés, 5 jours à venir',
    ],
    ['Stations SLF', '24 h (mesure du jour)', '7 derniers jours'],
    [
      'Sorties ski de rando',
      'à chaque déplacement de la carte',
      '7 derniers jours',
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
            'Toutes les données météo passent par Open-Meteo.com (CC BY 4.0).',
          ),
          section('Pas de temps et périodes'),
          _table(_pas, const [1.6, 1.2, 1.2]),
          note(
            'Les couches se rechargent quand on déplace ou ouvre la carte. '
            'La hauteur de neige est gardée 1 h, la neige relative 1 h (ses normales restent sur le téléphone). '
            'Les modèles sont recalculés plusieurs fois par jour par leurs '
            'organismes, le bulletin d\'avalanche une fois par jour.',
          ),
          section('Modèles météo'),
          _table(
            [
              const ['Modèle', 'Organisme, maille, échéance'],
              for (final m in weatherModels) [m.name, m.detail],
            ],
            const [0.8, 2.2],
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
