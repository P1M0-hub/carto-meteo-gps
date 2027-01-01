import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../layers.dart';
import '../settings.dart';

/// Mode, fond de carte et réglages des cartes, gardés sur l'appareil.
///
/// Partagés par la carte et le menu : le menu les change avec [update], la
/// carte les écoute. Aucun des deux n'a besoin de connaître l'autre.
class MapSettings extends ChangeNotifier {
  /// Fond de départ de chaque mode, choisi par François.
  static BaseLayer defaultLayer(SpotMode mode) =>
      baseLayer(mode == SpotMode.simple ? 'ign_plan' : 'opentopomap');

  SpotMode mode = SpotMode.neige;

  /// Fond choisi dans le menu. Chaque mode garde le sien, avec les deux
  /// réglages qui suivent.
  BaseLayer layer = defaultLayer(SpotMode.neige);

  /// Surcouches activées (chemins, remontées, ski de rando…), affichées
  /// sur le fond auquel elles appartiennent.
  Set<String> overlayIds = {};

  /// Mode gris : le fond de carte passe en gris quand une couche est
  /// affichée, pour mieux lire les couleurs.
  bool greyMode = false;

  /// Fond utilisé quand une couche est affichée ('same' = le fond choisi).
  String layerBaseId = 'same';

  /// Fonds proposés dans le menu (réglages des cartes).
  Set<String> shownLayerIds = {for (final l in allBaseLayers) l.id};

  /// Parties des paramètres ouvertes (les autres ne montrent que leur titre).
  /// Oubliées à la fermeture de Spot.
  final Set<String> openParts = {};

  List<BaseLayer> get shownLayers => [
    for (final l in allBaseLayers)
      if (shownLayerIds.contains(l.id) || l.id == layer.id) l,
  ];

  /// Fond réellement affiché. [data] : une couche de données est affichée.
  BaseLayer viewLayer({required bool data}) {
    if (!data || layerBaseId == 'same') return layer;
    return allBaseLayers.firstWhere(
      (l) => l.id == layerBaseId,
      orElse: () => layer,
    );
  }

  /// Applique [change], prévient la carte et enregistre.
  void update(VoidCallback change) {
    change();
    notifyListeners();
    save();
  }

  /// Relit les réglages. Ne prévient pas : la carte attend la fin pour relire
  /// aussi ses couches.
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    // Avant le reste : reconnaît une première ouverture.
    final m = await loadSpotMode();
    mode = m;
    // Fond choisi avant la V3, commun aux trois modes : repris, sauf si c'est
    // celui que Spot proposait d'office.
    final old = p.getBool('defaultOpenTopo') == true
        ? p.getString('layer')
        : null;
    final id =
        p.getString('layer_${m.name}') ?? (old == 'opentopomap' ? null : old);
    layer = allBaseLayers.firstWhere(
      (l) => l.id == id,
      orElse: () => defaultLayer(m),
    );
    overlayIds =
        (p.getStringList('overlays') ??
                [if (p.getBool('hiking') ?? false) 'ch_chemins'])
            .toSet();
    greyMode = p.getBool('greyMode_${m.name}') ?? false;
    layerBaseId = p.getString('layerBase_${m.name}') ?? 'same';
    if (p.getStringList('shownLayers') case final l?) {
      shownLayerIds = l.toSet();
    }
  }

  /// Le mode n'est pas écrit ici : il l'est au moment où on le change.
  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('layer_${mode.name}', layer.id);
    await p.setStringList('overlays', overlayIds.toList());
    await p.setBool('greyMode_${mode.name}', greyMode);
    await p.setString('layerBase_${mode.name}', layerBaseId);
    await p.setStringList('shownLayers', shownLayerIds.toList());
  }
}
