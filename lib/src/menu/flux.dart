import 'package:material_ui/material_ui.dart';

import '../settings.dart';

/// Couches proposées dans le menu de chaque mode, dans l'ordre d'affichage.
List<String> fluxOf(SpotMode mode) => mode == SpotMode.neige
    // Mode neige : pentes, sorties, webcams, avalanches d'abord ;
    // pas de température (demande de François).
    ? const [
        'slopes',
        'outings',
        'webcams',
        'huts',
        'avalanche',
        'wind',
        'cloudCover',
        'precipitation',
        'sunshine',
        'snowDepth',
        'freshSnow',
      ]
    : [
        'temperature',
        'wind',
        // Spotidien : comme le mode Vent, sans les balises.
        if (mode == SpotMode.vent) 'balises',
        'pressure',
        'thunder',
        'cloudCover',
        'precipitation',
        'sunshine',
        'webcams',
      ];

/// Nom et icône d'une couche.
(String, IconData) fluxInfo(String id) => switch (id) {
  'avalanche' => ('Risque d\'avalanche', Icons.warning_amber_rounded),
  'webcams' => ('Webcams', Icons.videocam_outlined),
  'huts' => ('Refuges et cabanes', Icons.cabin),
  'outings' => ('Sorties ski de rando', Icons.downhill_skiing),
  'slopes' => ('Pentes > 30°', Icons.terrain),
  'snowDepth' => ('Hauteur de neige', Icons.ac_unit),
  'freshSnow' => ('Neige fraîche', Icons.cloudy_snowing),
  'sunshine' => ('Ensoleillement', Icons.wb_sunny_outlined),
  'precipitation' => ('Précipitations', Icons.water_drop_outlined),
  'cloudCover' => ('Nébulosité', Icons.cloud_outlined),
  'temperature' => ('Température', Icons.thermostat),
  'wind' => ('Vent', Icons.air),
  'balises' => ('Balises de vent en direct', Icons.sensors),
  'pressure' => ('Isobares', Icons.speed),
  'thunder' => ('Orages', Icons.thunderstorm_outlined),
  _ => (id, Icons.layers),
};
