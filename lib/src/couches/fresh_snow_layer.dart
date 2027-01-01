import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../snow_info.dart';
import '../snow_maps.dart';
import '../weather.dart';
import '../weather_layers.dart';
import 'band_row.dart';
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
    // Les mentions de source, hors du bandeau, dépendent de la carte lue.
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
  Widget band() =>
      ListenableBuilder(listenable: _maps, builder: (_, _) => _row());

  /// Le jour, puis la légende.
  Widget _row() {
    final f = _maps.fresh;
    final fmt = DateFormat('EEE d MMM', 'fr_FR');
    final day = f?.days[cursor.index.clamp(0, f.days.length - 1)];
    final now = DateTime.now();
    final past =
        day != null && day.isBefore(DateTime(now.year, now.month, now.day));
    final String text;
    if (f == null) {
      text = _maps.loading
          ? 'Lecture de la carte…'
          : 'Pas de carte pour l\'instant.';
    } else if (past) {
      text = 'Alpes. Jour passé : prévision de ce jour-là, pas une mesure.';
    } else {
      final at = DateFormat('EEE d à HH:mm', 'fr_FR').format(f.computedAt);
      text = 'Alpes, prévision du $at.';
    }
    return BandRow(
      host: host,
      title: 'Neige fraîche${day == null ? '' : ' · ${fmt.format(day)}'}',
      source: 'MétéoSuisse',
      busy: _maps.loading,
      onRefresh: () => load(force: true),
      opacityId: WeatherField.freshSnow.name,
      info: ('Neige fraîche', freshSnowInfo),
      onClose: onClose,
      extra: Column(
        children: [
          if (f != null && f.days.length > 1)
            TimeBar(
              cursor: cursor,
              times: f.days,
              daily: true,
              format: fmt,
              onIndex: onIndex,
            ),
          Text(text, style: const TextStyle(fontSize: 12)),
          if (_maps.failed)
            Text(
              'Carte de neige injoignable, réessayez plus tard.',
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
            ),
        ],
      ),
      child: const WeatherLegend(field: WeatherField.freshSnow),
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
