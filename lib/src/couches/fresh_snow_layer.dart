import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../snow_info.dart';
import '../snow_maps.dart';
import '../weather.dart';
import '../weather_layers.dart';
import 'layer_info.dart';
import 'daily_snow_maps.dart';
import 'map_layer.dart';
import 'time_cursor.dart';

/// Neige fraîche, jour par jour (MétéoSuisse).
class FreshSnowLayer extends MapLayer {
  FreshSnowLayer(
    super.host, {
    required this.cursor,
    required this.daily,
    required this.isOn,
    required this.onIndex,
    required this.onClose,
  });

  final TimeCursor cursor;
  final DailySnowMaps daily;
  final bool Function() isOn;
  final ValueChanged<int> onIndex;
  final VoidCallback onClose;
  SnowMaps get _maps => daily.maps;

  bool get on => isOn();

  // Gardé d'une construction à l'autre : sinon la couche repart de zéro et
  // oublie les tuiles à charger.
  late final _tiles = SnowMapTileProvider(
    _maps,
    SnowMapKind.fresh,
    day: () => cursor.index,
  );

  List<DateTime> get days => _maps.fresh?.days ?? const [];

  /// Carte déjà en mémoire : on part d'aujourd'hui.
  int get startIndex => _maps.fresh?.todayIndex() ?? 0;

  @override
  void onResume() {
    if (on) load();
  }

  Future<void> load({bool force = false}) async {
    final before = _maps.fresh;
    final checked = await _maps.load(SnowMapKind.fresh, force: force);
    // Les mentions de source dépendent de la carte lue.
    update(() {});
    _pickDay(before);
    if (checked == null || !mounted || !on) return;
    if (await daily.askRefresh(host, 'Neige fraîche', checked) && mounted) {
      final old = _maps.fresh;
      await _maps.load(SnowMapKind.fresh, force: true);
      _pickDay(old);
    }
  }

  /// Après la lecture d'une nouvelle carte de neige fraîche : garde le jour
  /// affiché s'il y est encore, sinon aujourd'hui.
  void _pickDay(FreshSnow? before) {
    final f = _maps.fresh;
    if (!mounted || f == null || identical(f, before) || !on) {
      return;
    }
    final day = before?.days.elementAtOrNull(cursor.index);
    final kept = day == null ? -1 : f.days.indexOf(day);
    update(() => cursor.index = kept < 0 ? f.todayIndex() : kept);
  }

  @override
  Listenable get live => _maps;

  @override
  LayerInfo info() {
    final f = _maps.fresh;
    final day = f?.days[cursor.index.clamp(0, f.days.length - 1)];
    final now = DateTime.now();
    final past =
        day != null && day.isBefore(DateTime(now.year, now.month, now.day));
    return LayerInfo(
      id: WeatherField.freshSnow.name,
      source: 'MétéoSuisse',
      busy: _maps.loading,
      onRefresh: () => load(force: true),
      opacity: true,
      info: freshSnowInfo,
      onClose: onClose,
      message: f == null
          ? (_maps.loading
                ? 'Lecture de la carte…'
                : 'Pas de carte pour l\'instant.')
          : past
          ? 'Alpes. Jour passé : prévision de ce jour-là, pas une mesure.'
          : 'Alpes, prévision du '
                '${DateFormat('EEE d à HH:mm', 'fr_FR').format(f.computedAt)}.',
      alert: _maps.failed
          ? 'Carte de neige injoignable, réessayez plus tard.'
          : null,
      legend: const WeatherLegend(field: WeatherField.freshSnow),
    );
  }

  @override
  List<Widget> surfaces() => [
    ListenableBuilder(
      listenable: _maps,
      builder: (_, _) => !_maps.ready(SnowMapKind.fresh)
          ? const SizedBox.shrink()
          : Opacity(
              opacity: host.opacity.of(WeatherField.freshSnow.name),
              child: TileLayer(
                key: ValueKey('fraiche_${_maps.generation}'),
                tileProvider: _tiles,
                // Le jour dans l'adresse : les tuiles se
                // redessinent sans disparaître entre deux.
                urlTemplate: 'fraiche://${cursor.index}/{z}/{x}/{y}',
                tileDisplay: const TileDisplay.fadeIn(reloadStartOpacity: 1),
                maxNativeZoom: 13,
                userAgentPackageName: appUserAgent,
              ),
            ),
    ),
  ];

  @override
  List<String> get credits => const ['Neige fraîche : MétéoSuisse'];
}
