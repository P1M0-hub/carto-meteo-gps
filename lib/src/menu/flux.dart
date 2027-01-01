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

/// Noms et icône d'une couche. [short] : sous l'icône, sur un téléphone.
typedef FluxInfo = ({String name, String short, IconData icon});

FluxInfo fluxInfo(String id) {
  final (name, short, icon) = switch (id) {
    'avalanche' => ('Avalanche', 'Avalan.', Icons.warning_amber_rounded),
    'webcams' => ('Webcams', 'Webcam', Icons.videocam_outlined),
    'huts' => ('Refuges', 'Refuges', Icons.cabin),
    'outings' => ('Sorties ski', 'Sorties', Icons.downhill_skiing),
    'slopes' => ('Pentes > 30°', 'Pentes', Icons.terrain),
    'snowDepth' => ('Neige au sol', 'Neige', Icons.ac_unit),
    'freshSnow' => ('Neige fraîche', 'Fraîche', Icons.cloudy_snowing),
    'sunshine' => ('Ensoleillement', 'Soleil', Icons.wb_sunny_outlined),
    'precipitation' => ('Pluie et neige', 'Pluie', Icons.water_drop_outlined),
    'cloudCover' => ('Nuages', 'Nuages', Icons.cloud_outlined),
    'temperature' => ('Température', 'Temp.', Icons.thermostat),
    'wind' => ('Vent', 'Vent', Icons.air),
    'balises' => ('Balises de vent', 'Balises', Icons.sensors),
    'pressure' => ('Isobares', 'Isobares', Icons.speed),
    'thunder' => ('Orages', 'Orages', Icons.thunderstorm_outlined),
    _ => (id, id, Icons.layers),
  };
  return (name: name, short: short, icon: icon);
}
