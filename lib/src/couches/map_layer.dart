import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../menu/flux.dart';
import '../settings.dart';
import 'layer_info.dart';

/// Nom de Spot auprès des serveurs de cartes.
const appUserAgent = 'ch.francois.carto_meteo_gps';

/// Ce qu'une couche peut demander à l'écran de la carte. Une couche ne connaît
/// ni l'écran, ni les autres couches.
class MapHost {
  MapHost({
    required this._context,
    required this._mounted,
    required this._mode,
    required this.map,
    required this.save,
    required this.showWeather,
    required this.showTrack,
  });

  final BuildContext Function() _context;
  final bool Function() _mounted;
  final SpotMode Function() _mode;
  final MapController map;

  /// Enregistre les réglages de toutes les couches.
  final Future<void> Function() save;

  /// Ouvre la météo d'un point.
  final void Function(LatLng point, {String? title}) showWeather;

  /// Cadre la carte sur une trace ; [draw] : la dessine aussi.
  final void Function(List<LatLng> points, {bool draw}) showTrack;

  /// Transparence de chaque couche, réglable dans le panneau du bas.
  final opacity = LayerOpacity();

  BuildContext get context => _context();
  bool get mounted => _mounted();
  SpotMode get mode => _mode();

  double get zoom {
    try {
      return map.camera.zoom;
    } catch (_) {
      return 8; // la carte n'a pas encore sa taille
    }
  }
}

/// Transparence des couches, commune aux trois modes.
class LayerOpacity extends ChangeNotifier {
  final _values = <String, double>{};

  double of(String id) => _values[id] ?? _default(id);

  void set(String id, double v) {
    _values[id] = v;
    notifyListeners();
  }

  static double _default(String id) => switch (id) {
    'slopes' => 0.5,
    'avalanche' => 0.45,
    'cloudCover' => 1.0,
    'snowDepth' || 'freshSnow' => 0.7,
    'wind' => 0.65,
    'pressure' => 0.35,
    'thunder' => 0.6,
    _ => 0.55,
  };

  void read(SharedPreferences p) {
    // Ancien réglage, d'avant ceux des autres couches.
    if (p.getDouble('slopeOpacity') case final v?) _values['slopes'] = v;
    for (final k in p.getKeys()) {
      if (k.startsWith('opacity_')) {
        _values[k.substring(8)] = p.getDouble(k) ?? 0.5;
      }
    }
  }

  Future<void> write(SharedPreferences p) async {
    for (final e in _values.entries) {
      await p.setDouble('opacity_${e.key}', e.value);
    }
  }
}

/// Une couche de la carte : ses données, son dessin, ce que le panneau
/// du bas en montre et ses crédits.
abstract class MapLayer extends ChangeNotifier {
  MapLayer(this.host);

  final MapHost host;
  bool _disposed = false;

  bool get mounted => !_disposed && host.mounted;
  BuildContext get context => host.context;
  MapCamera get camera => host.map.camera;
  SpotMode get mode => host.mode;

  /// Applique [change] et redessine la carte.
  void update(VoidCallback change) {
    if (!mounted) return;
    change();
    notifyListeners();
  }

  /// À l'ouverture de la carte.
  void init() {}

  /// Relit et enregistre les réglages de la couche, pour le mode en cours.
  void read(SharedPreferences p) {}
  Future<void> write(SharedPreferences p) async {}

  /// Avant de changer de mode : oublie ce qui est affiché.
  void reset() {}

  /// La carte a bougé ; Spot revient à l'écran.
  void onMoved() {}
  void onResume() {}

  /// Carte touchée en [p]. Vrai si la couche y répond.
  bool onTap(LatLng p) => false;

  /// Dessin sous les noms de la carte (couleurs).
  List<Widget> surfaces() => const [];

  /// Dessin au-dessus des noms de la carte (repères).
  List<Widget> points() => const [];

  /// Ce que le panneau du bas montre de la couche.
  LayerInfo info();

  /// Prévient quand [info] change sans que la carte soit à redessiner.
  Listenable? get live => null;

  /// Mentions de source.
  List<String> get credits;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Couche qu'on allume ou éteint seule dans le menu.
abstract class SwitchLayer extends MapLayer {
  SwitchLayer(super.host);

  /// Identifiant dans le menu et dans les réglages.
  String get id;

  bool on = false;

  /// Faux si la couche ne peut pas marcher ici (version web sans serveur…).
  bool get available => true;

  /// Le menu du mode en cours propose cette couche.
  bool get inMenu => fluxOf(mode).contains(id);

  /// Avant d'allumer la couche depuis le menu.
  Future<void> beforeOn(BuildContext ctx) async {}

  /// Charge les données de la zone affichée.
  Future<void> load() async {}

  /// La couche est allumée : premier chargement ; éteinte : plus rien.
  void start() => load();
  void stop() {}

  /// Oublie les données et les messages.
  void clear() {}

  void show(bool v) {
    update(() {
      on = v;
      clear();
    });
    host.save();
    v ? start() : stop();
  }

  @override
  void reset() {
    on = false;
    clear();
    stop();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
