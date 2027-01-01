import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../radar.dart';
import '../weather.dart';
import 'daily_snow_maps.dart';
import 'fresh_snow_layer.dart';
import 'layer_info.dart';
import 'map_layer.dart';
import 'snow_depth_layer.dart';
import 'time_cursor.dart';
import 'weather_grid_layer.dart';

/// Les couches qui colorent toute la carte (météo, hauteur de neige, neige
/// fraîche) : une seule à la fois, avec le même curseur du temps.
class ColourLayers extends MapLayer {
  ColourLayers(super.host) {
    for (final l in [cursor, ..._all]) {
      l.addListener(notifyListeners);
    }
  }

  /// Couche affichée, ou null.
  WeatherField? field;
  bool get on => field != null;

  final cursor = TimeCursor();
  final _daily = DailySnowMaps();

  late final _weather = WeatherGridLayer(
    host,
    cursor: cursor,
    shownField: () => field,
    onIndex: setIndex,
    onClose: _close,
  );
  late final _depth = SnowDepthLayer(
    host,
    daily: _daily,
    isOn: () => field == WeatherField.snowDepth,
    onClose: _close,
  );
  late final _fresh = FreshSnowLayer(
    host,
    cursor: cursor,
    daily: _daily,
    isOn: () => field == WeatherField.freshSnow,
    onIndex: setIndex,
    onClose: _close,
  );
  late final _all = <MapLayer>[_weather, _depth, _fresh];

  MapLayer get _shown => switch (field) {
    WeatherField.snowDepth => _depth,
    WeatherField.freshSnow => _fresh,
    _ => _weather,
  };

  /// Affiche la couche [f], ou aucune.
  void show(WeatherField? f) {
    update(() {
      field = f;
      _weather.clear();
      cursor.index = _fresh.on ? _fresh.startIndex : 0;
    });
    host.save();
    if (f != null) load();
    if (_depth.on) _depth.loadStations();
    _weather.watchRadar();
  }

  void _close() => show(null);

  /// Recharge la couche affichée : autre modèle, autre zone…
  Future<void> load() async => switch (field) {
    null => null,
    WeatherField.snowDepth => _depth.load(),
    WeatherField.freshSnow => _fresh.load(),
    _ => _weather.load(),
  };

  // ---------------------------------------------------------------- Temps

  /// Crans du curseur du temps.
  List<DateTime> get times => _fresh.on ? _fresh.days : _weather.times;

  void setIndex(int i) {
    if (i == cursor.index) return;
    update(() => cursor.index = i);
    _weather.onIndexChosen();
  }

  /// Le défilement du temps ; null si la couche n'en a pas (neige au sol).
  TimeLine? get timeLine => !on || _depth.on
      ? null
      : TimeLine(
          cursor: cursor,
          times: times,
          daily: _fresh.on || field == WeatherField.sunshine,
          loading: _fresh.on ? _daily.maps.loading : _weather.loading,
          steps: _fresh.on ? const [] : _weather.steps,
          onIndex: setIndex,
        );

  // --------------------------------------------------------------- Couche

  @override
  void init() {
    for (final l in _all) {
      l.init();
    }
  }

  WeatherField? _saved;

  @override
  void read(SharedPreferences p) {
    final name = p.getString('field_${mode.name}') ?? '';
    _saved = WeatherField.values.where((f) => f.name == name).firstOrNull;
    for (final l in _all) {
      l.read(p);
    }
  }

  /// Affiche la couche gardée pour ce mode, si [menu] la propose encore.
  void showSaved(List<String> menu) {
    final f = _saved;
    if (f != null && menu.contains(f.name)) show(f);
  }

  @override
  Future<void> write(SharedPreferences p) async {
    await p.setString('field_${mode.name}', field?.name ?? '');
    for (final l in _all) {
      await l.write(p);
    }
  }

  @override
  void reset() {
    field = null;
    for (final l in _all) {
      l.reset();
    }
  }

  @override
  void onMoved() {
    for (final l in _all) {
      l.onMoved();
    }
  }

  @override
  void onResume() {
    for (final l in _all) {
      l.onResume();
    }
  }

  @override
  bool onTap(LatLng p) => on && _shown.onTap(p);

  @override
  List<Widget> surfaces() => on ? _shown.surfaces() : const [];

  @override
  List<Widget> points() => on ? _shown.points() : const [];

  @override
  LayerInfo info() => _shown.info();

  @override
  Listenable? get live => on ? _shown.live : null;

  @override
  List<String> get credits => on ? _shown.credits : const [];

  /// Crédit du radar, cité après celui des balises.
  List<String> get radarCredits => [
    if (_weather.steps.isNotEmpty) radarAttribution,
  ];

  @override
  void dispose() {
    for (final l in _all) {
      l.dispose();
    }
    cursor.dispose();
    _daily.dispose();
    super.dispose();
  }
}
