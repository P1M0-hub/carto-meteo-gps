import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings.dart';
import '../weather.dart';
import '../weather_layers.dart';
import '../wind_stations.dart';
import '../wind_stations_ui.dart';
import 'band_row.dart';
import 'map_layer.dart';

/// Balises de vent en direct (Spot Vent).
class WindStationsMapLayer extends SwitchLayer {
  WindStationsMapLayer(super.host, {required this.windShown});

  /// La couche Vent est affichée : sa légende suffit pour les deux.
  final bool Function() windShown;

  @override
  String get id => 'balises';

  final _loader = WindStationsLoader();
  List<WindStation> _list = const [];
  String? _msg;
  bool _loading = false;
  int _req = 0;
  Timer? _timer;

  @override
  void read(SharedPreferences p) =>
      on = mode == SpotMode.vent && (p.getBool('windStations') ?? false);

  @override
  Future<void> write(SharedPreferences p) async {
    if (mode == SpotMode.vent) await p.setBool('windStations', on);
  }

  @override
  void clear() {
    _msg = null;
    _list = const [];
  }

  @override
  void onMoved() => load();

  @override
  /// Charge les balises, puis les actualise toutes les 5 minutes tant que
  /// Spot est à l'écran.
  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) load();
    });
    load();
  }

  @override
  void stop() => _timer?.cancel();

  @override
  Future<void> load({bool force = false}) async {
    if (!on) return;
    final req = ++_req;
    update(() => _loading = true);
    try {
      final l = await _loader.load(camera.visibleBounds, force: force);
      if (!mounted || !on || req != _req) return;
      update(() {
        _list = l;
        _msg = null;
      });
    } catch (_) {
      if (mounted && req == _req) {
        update(() => _msg = 'Balises injoignables pour le moment');
      }
    } finally {
      if (mounted && req == _req) {
        update(() => _loading = false);
      }
    }
  }

  @override
  Widget band() => BandRow(
    host: host,
    title: 'Balises de vent en direct',
    source: 'winds.mobi, OpenWindMap',
    busy: _loading,
    onRefresh: () => load(force: true),
    onClose: () => show(false),
    extra: Text(
      _msg ??
          (_list.isEmpty && _loading
              ? 'Chargement des balises…'
              : 'Moyenne | rafale en km/h · touchez une balise'),
      style: const TextStyle(fontSize: 12),
    ),
    // La légende du vent est déjà là si la couche Vent est affichée.
    child: windShown()
        ? const SizedBox.shrink()
        : const WeatherLegend(field: WeatherField.wind),
  );

  @override
  List<Widget> points() => [
    if (_list.isNotEmpty)
      WindStationsLayer(
        stations: _list,
        onTap: (s) => showWindStation(context, s),
      ),
  ];

  @override
  List<String> get credits => const [windStationsAttribution];
}
