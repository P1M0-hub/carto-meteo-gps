import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../menu/flux.dart';
import '../radar.dart';
import '../radar_motion.dart';
import '../snow.dart';
import '../weather.dart';
import '../weather_layers.dart';
import 'band_row.dart';
import 'map_layer.dart';
import 'time_cursor.dart';

/// Couches météo calculées sur une grille (Open-Meteo), avec le radar devant
/// la prévision des précipitations.
class WeatherGridLayer extends MapLayer {
  WeatherGridLayer(
    super.host, {
    required this.cursor,
    required this.shownField,
    required this.onIndex,
    required this.onClose,
  });

  final TimeCursor cursor;

  /// Couche colorée choisie, météo ou neige.
  final WeatherField? Function() shownField;
  final ValueChanged<int> onIndex;
  final VoidCallback onClose;
  WeatherField? get _field => shownField();

  /// Modèle de l'ensoleillement et de la neige fraîche.
  WeatherModel _dailyModel = weatherModels.first;

  WeatherGrid? _grid;
  ui.Image? _image;
  bool _loading = false;
  String? _error;

  /// Précipitations : images radar, radar prolongé, puis prévision (vide si le
  /// radar n'est pas affiché).
  List<PrecipStep> steps = const [];
  Timer? _radarTimer;

  /// Vrai tant que l'utilisateur n'a pas choisi d'heure : la carte suit la
  /// dernière image radar.
  bool _radarLive = true;

  /// Crans du curseur du temps.
  List<DateTime> get times => steps.isEmpty
      ? _grid?.times ?? const []
      : [for (final s in steps) s.time];

  /// Grille et heure affichées sur la carte.
  (WeatherGrid, int)? get _shown {
    final g = _grid;
    if (g == null) return null;
    if (steps.isEmpty) return (g, cursor.index);
    final s = steps[cursor.index.clamp(0, steps.length - 1)];
    return (s.grid, s.hour);
  }

  PrecipStep? get shownStep =>
      steps.isEmpty ? null : steps[cursor.index.clamp(0, steps.length - 1)];

  /// Image radar affichée, mesurée ou prolongée.
  bool get _radarShown => shownStep != null && !shownStep!.forecast;

  @override
  void read(SharedPreferences p) =>
      _dailyModel = modelById(p.getString('dailyModel') ?? 'best_match');

  @override
  Future<void> write(SharedPreferences p) =>
      p.setString('dailyModel', _dailyModel.id);

  /// Efface la grille affichée, avant une autre couche.
  void clear() {
    _grid = null;
    steps = const [];
    _radarLive = true;
    _image = null;
    _error = null;
  }

  @override
  void reset() {
    clear();
    _radarTimer?.cancel();
  }

  Future<void> load() async {
    final f = _field;
    if (f == null) return;
    final b = camera.visibleBounds;
    final old = times;
    final keepTime = old.isNotEmpty
        ? old[cursor.index.clamp(0, old.length - 1)]
        : null;
    update(() {
      _loading = true;
      _error = null;
    });
    try {
      final g = switch (f) {
        WeatherField.sunshine => await fetchSunshineGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          model: _dailyModel,
        ),
        WeatherField.pressure ||
        WeatherField.thunder => await _loadSynoptic(b, f),
        _ => await fetchWeatherGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          field: f,
        ),
      };
      if (!mounted || _field != f) return;
      var idx = keepTime == null ? -1 : g.times.indexOf(keepTime);
      if (idx < 0) {
        // Grille par jour : on part d'aujourd'hui.
        final now = DateTime.now();
        idx = g.times.indexWhere(
          (t) => t.year == now.year && t.month == now.month && t.day == now.day,
        );
      }
      if (idx < 0) idx = 0;
      update(() {
        _grid = g;
        steps = const [];
        cursor.index = idx;
        if (g.times.isEmpty) {
          _error =
              '${g.model.name} ne couvre pas cette zone '
              'ou ne fournit pas « ${f.label} ».';
        }
      });
      updateImage();
      if (f == WeatherField.precipitation) _loadRadar(g, keepTime);
    } catch (e) {
      if (mounted && _field == f) {
        update(() => _error = '$e');
        // Prévision injoignable : le radar reste utile, seul.
        if (f == WeatherField.precipitation && times.isEmpty) {
          final g = _emptyGrid(b, f);
          update(() => _grid = g);
          _loadRadar(g, null);
        }
      }
    } finally {
      if (mounted) update(() => _loading = false);
    }
  }

  /// Isobares et orages. Les isobares couvrent au moins 8° x 5° autour de
  /// la vue pour montrer les dépressions et anticyclones. Si le modèle
  /// choisi ne fournit pas la variable (AROME HD…), on prend le modèle
  /// automatique.
  Future<WeatherGrid> _loadSynoptic(LatLngBounds b, WeatherField f) async {
    var sw = b.southWest, ne = b.northEast;
    var cols = 10, rows = 8;
    if (f == WeatherField.pressure) {
      final c = b.center;
      final dLon = math.max(8.0, ne.longitude - sw.longitude) / 2;
      final dLat = math.max(5.0, ne.latitude - sw.latitude) / 2;
      sw = LatLng(c.latitude - dLat, c.longitude - dLon);
      ne = LatLng(c.latitude + dLat, c.longitude + dLon);
      cols = 12;
      rows = 10;
    }
    Future<WeatherGrid> get(WeatherModel? m) => fetchWeatherGrid(
      southWest: sw,
      northEast: ne,
      field: f,
      model: m,
      cols: cols,
      rows: rows,
    );
    final g = await get(null);
    if (g.times.isNotEmpty || g.model.id == weatherModels.first.id) return g;
    return get(weatherModels.first);
  }

  /// Grille sans aucune heure, qui ne porte que la zone affichée.
  WeatherGrid _emptyGrid(LatLngBounds b, WeatherField f) => WeatherGrid(
    field: f,
    model: selectedModel.value,
    times: const [],
    cells: [GridCell(b.center, const [], const [])],
    dLat: b.north - b.south,
    dLon: b.east - b.west,
  );

  /// Radar des trois dernières heures devant la prévision [g]. Sans radar
  /// (réseau, zone non couverte), la prévision reste seule.
  Future<void> _loadRadar(WeatherGrid g, DateTime? keepTime) async {
    if (g.cells.isEmpty) return;
    final b = gridBounds(g);
    WeatherGrid? temp;
    if (g.times.isNotEmpty) {
      try {
        temp = await fetchWeatherGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          field: WeatherField.temperature,
        );
      } catch (_) {
        // Facultative : sert à distinguer la pluie de la neige.
      }
    }
    final radar = await fetchRadar(
      b,
      snowShare: snowShareFrom(g, temp, DateTime.now()),
    );
    // Puis son mouvement, prolongé d'1 h 30.
    final estimate = await fetchRadarEstimate(b, radar);
    if (!mounted || !identical(_grid, g) || radar.isEmpty) return;
    final all = precipSteps(g, radar, estimate);
    final want = _radarLive
        ? radar.last.times[0]
        : times.isEmpty || keepTime == null
        ? times.elementAtOrNull(cursor.index)
        : keepTime;
    var idx = all.indexWhere((s) => want != null && !s.time.isBefore(want));
    if (idx < 0) idx = radar.length - 1;
    update(() {
      steps = all;
      cursor.index = idx;
    });
    updateImage();
  }

  /// Image lissée de la grille pour l'heure choisie.
  Future<void> updateImage() async {
    final shown = _shown;
    if (shown == null) return;
    final img = await gridImage(
      shown.$1,
      shown.$2,
      missing: _radarShown ? radarMissingColor : null,
    );
    // Ignore une image devenue obsolète (autre grille ou autre heure).
    if (!mounted || _shown != shown) return;
    update(() => _image = img);
  }

  /// Une heure a été choisie : la carte ne suit plus la dernière image radar.
  void onIndexChosen() {
    _radarLive = false;
    updateImage();
  }

  /// Précipitations : une nouvelle image radar tous les quarts d'heure.
  void watchRadar() {
    _radarTimer?.cancel();
    if (_field != WeatherField.precipitation) return;
    _radarTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      final s = WidgetsBinding.instance.lifecycleState;
      final front = s == null || s == AppLifecycleState.resumed;
      final g = _grid;
      if (front && !_loading && !cursor.scrubbing && g != null) {
        _loadRadar(g, times.elementAtOrNull(cursor.index));
      }
    });
  }

  @override
  Widget band() {
    final f = _field!;
    final g = _grid;
    final daily = f == WeatherField.sunshine;
    final fmt = DateFormat(daily ? 'EEE d MMM' : 'EEE d · HH:mm', 'fr_FR');
    final model = switch (f) {
      WeatherField.sunshine => _dailyModel.name,
      // Isobares et orages : le modèle automatique a pu prendre le relais.
      _ when _radarShown => shownStep!.grid.model.name,
      _ => g?.model.name ?? selectedModel.value.name,
    };
    final modelChoices = [for (final m in enabledModels) (m.id, m.name)];
    final (
      List<(String, String)> sources,
      String sourceValue,
      ValueChanged<String> onSource,
    ) = switch (f) {
      WeatherField.sunshine => (
        modelChoices,
        _dailyModel.id,
        (String id) {
          update(() => _dailyModel = modelById(id));
          host.save();
          load();
        },
      ),
      _ => (
        modelChoices,
        selectedModel.value.id,
        (String id) async {
          await setSelectedModel(modelById(id));
          if (mounted) update(() {});
          load();
        },
      ),
    };
    final times = this.times;
    final when = times.isNotEmpty
        ? ' · ${fmt.format(times[cursor.index])}'
        : '';
    return BandRow(
      host: host,
      title: '${fluxInfo(f.name).$1}$when',
      source: model,
      sources: sources,
      sourceValue: sourceValue,
      onSource: onSource,
      busy: _loading,
      onRefresh: load,
      opacityId: f.name,
      onClose: onClose,
      extra: Column(
        children: [
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
            ),
          if (times.length > 1)
            TimeBar(
              cursor: cursor,
              times: times,
              daily: daily,
              format: fmt,
              steps: steps,
              onIndex: onIndex,
            ),
          if (_radarShown && _grid!.times.isEmpty)
            const Text(
              'Radar seul : sans prévision, pluie et neige ne sont pas '
              'distinguées.',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          if (_radarShown && radarPartial(_shown!.$1))
            const Text(
              'Zone grise : hors de portée du radar (l\'Italie ne le partage '
              'pas). La prévision, elle, couvre toute la carte.',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
        ],
      ),
      child: WeatherLegend(field: f),
    );
  }

  @override
  List<Widget> surfaces() => [
    // Nébulosité : la carte s'assombrit pour que les nuages
    // ressortent.
    if (_field == WeatherField.cloudCover)
      const IgnorePointer(
        child: SizedBox.expand(child: ColoredBox(color: Color(0x80101820))),
      ),
    if (_shown case final shown?)
      ...weatherMapLayers(
        shown.$1,
        shown.$2,
        image: _image,
        // Couches lissées : valeurs écrites seulement pour la température.
        labels: _grid!.field == WeatherField.temperature,
        opacity: host.opacity.of(_grid!.field.name),
      ),
  ];

  @override
  List<String> get credits => const ['Météo : Open-Meteo.com'];

  @override
  void dispose() {
    _radarTimer?.cancel();
    super.dispose();
  }
}
