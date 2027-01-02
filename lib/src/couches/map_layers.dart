import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../menu/flux.dart';
import '../weather.dart';
import 'avalanche_layer.dart';
import 'colour_layers.dart';
import 'huts_layer.dart';
import 'layer_info.dart';
import 'map_layer.dart';
import 'outings_layer.dart';
import 'slopes_layer.dart';
import 'webcams_layer.dart';
import 'wind_stations_layer.dart';

/// Toutes les couches de la carte : lesquelles sont allumées, dans quel ordre
/// elles se dessinent, et leurs réglages gardés pour chaque mode.
///
/// Ajouter une couche : son fichier dans ce dossier, sa place ici, et son nom
/// dans menu/flux.dart.
class MapLayers extends ChangeNotifier {
  MapLayers(this.host) {
    for (final l in [host.opacity, ..._all]) {
      l.addListener(notifyListeners);
    }
    for (final l in _all) {
      l.init();
    }
  }

  final MapHost host;
  late final colours = ColourLayers(host);
  late final balises = WindStationsMapLayer(
    host,
    windShown: () => colours.field == WeatherField.wind,
  );
  late final avalanche = AvalancheLayer(host);
  late final slopes = SlopesLayer(host);
  late final outings = OutingsLayer(host);
  late final webcams = WebcamsLayer(host);
  late final huts = HutsLayer(host);

  /// Toutes les couches : sans choix récent, le panneau du bas montre la
  /// première affichée.
  late final _all = <MapLayer>[
    colours,
    balises,
    avalanche,
    slopes,
    outings,
    webcams,
    huts,
  ];
  late final _switches = {
    for (final l in _all.whereType<SwitchLayer>()) l.id: l,
  };

  bool _isOn(MapLayer l) => l is SwitchLayer ? l.on : colours.on;
  Iterable<MapLayer> get _on => _all.where(_isOn);

  /// Dernière couche allumée.
  String? _last;

  /// Couches proposées dans le menu, dans un ordre fixe.
  List<String> get menu => [
    for (final id in fluxOf(host.mode))
      if (_switches[id]?.available ?? true) id,
  ];

  /// Une couche météo, neige ou avalanche est-elle affichée ? (le fond peut
  /// alors changer ou passer en gris). Sorties, pentes, webcams et refuges gardent le fond choisi.
  bool get coversMap => colours.on || avalanche.on;

  bool isOn(String id) => _switches[id]?.on ?? colours.field?.name == id;

  /// Allume ou éteint une couche depuis le menu. Les flux (météo, neige,
  /// avalanche) couvrent la carte : en choisir un éteint l'autre. Les repères
  /// (pentes, refuges, webcams…) s'ajoutent.
  Future<void> toggle(String id, BuildContext ctx) async {
    final v = !isOn(id);
    if (v) await _countUse(id);
    if (v) _last = id;
    final l = _switches[id];
    if (l == null) {
      // Un seul flux à la fois.
      if (v && avalanche.on) avalanche.show(false);
      colours.show(v ? WeatherField.values.byName(id) : null);
      return;
    }
    if (v && ctx.mounted) await l.beforeOn(ctx);
    if (v && l == avalanche) colours.show(null);
    l.show(v);
  }

  /// Nombre d'activations de chaque couche, par mode.
  Future<void> _countUse(String id) async {
    final p = await SharedPreferences.getInstance();
    final key = 'use_${host.mode.name}_$id';
    await p.setInt(key, (p.getInt(key) ?? 0) + 1);
  }

  // -------------------------------------------------------------- Réglages

  void read(SharedPreferences p) {
    host.opacity.read(p);
    for (final l in _all) {
      l.read(p);
    }
    notifyListeners();
  }

  /// Charge les couches gardées allumées, une fois la carte à sa taille.
  void start() {
    colours.showSaved(menu);
    // Réglages d'avant : deux flux allumés ensemble.
    if (colours.on && avalanche.on) avalanche.show(false);
    for (final l in _switches.values) {
      if (l.on) l.start();
    }
  }

  Future<void> write(SharedPreferences p) async {
    await host.opacity.write(p);
    for (final l in _all) {
      await l.write(p);
    }
  }

  void reset() {
    for (final l in _all) {
      l.reset();
    }
    notifyListeners();
  }

  // ----------------------------------------------------------------- Carte

  void onMoved() {
    for (final l in _on.toList()) {
      l.onMoved();
    }
  }

  void onResume() {
    for (final l in _on.toList()) {
      l.onResume();
    }
  }

  /// Les traces d'abord : des traits fins, qu'on ne touche pas par hasard.
  bool onTap(LatLng p) =>
      outings.onTap(p) || avalanche.onTap(p) || colours.onTap(p);

  /// Couleurs, sous les noms de la carte : les pentes au-dessus.
  List<Widget> surfaces() => _draw([avalanche, colours, slopes], surface: true);

  /// Mesures, sous les traces.
  List<Widget> measures() => _draw([colours, balises]);

  /// Lieux, au-dessus des traces.
  List<Widget> places() => _draw([huts, outings, webcams]);

  List<Widget> _draw(List<MapLayer> order, {bool surface = false}) => [
    for (final l in order)
      if (_isOn(l)) ...surface ? l.surfaces() : l.points(),
  ];

  /// Couches affichées, la dernière allumée d'abord : c'est elle que montre
  /// le panneau du bas.
  List<LayerInfo> infos() {
    final all = [for (final l in _on) l.info()];
    final last = all.where((i) => i.id == _last).firstOrNull;
    return last == null ? all : [last, ...all.where((i) => i != last)];
  }

  /// Montre la couche [id] dans le panneau du bas.
  void focus(String id) {
    _last = id;
    notifyListeners();
  }

  /// Prévient quand [infos] change sans que la carte soit à redessiner.
  Listenable get live => Listenable.merge([for (final l in _on) l.live]);

  /// Mentions de source, à la suite de celles du fond [base].
  List<String> credits(List<String> base) {
    final out = [...base];
    for (final c in [
      if (slopes.on) ...slopes.credits,
      ...colours.credits,
      if (balises.on) ...balises.credits,
      ...colours.radarCredits,
      for (final l in [avalanche, webcams, huts, outings])
        if (l.on) ...l.credits,
    ]) {
      // « © IGN » : déjà cité avec le fond.
      if (!out.contains(c) && !base.first.contains(c.replaceFirst('© ', ''))) {
        out.add(c);
      }
    }
    return out;
  }

  @override
  void dispose() {
    for (final l in _all) {
      l.dispose();
    }
    host.opacity.dispose();
    super.dispose();
  }
}
