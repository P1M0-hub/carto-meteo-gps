import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../avalanche_sheet.dart';
import '../settings.dart';
import '../snow.dart';
import 'layer_info.dart';
import 'map_layer.dart';

/// Couleurs officielles de l'échelle européenne du risque d'avalanche.
const avalancheColors = avalancheLevelColors;

/// Risque d'avalanche par massif (bulletins officiels, EAWS).
class AvalancheLayer extends SwitchLayer {
  AvalancheLayer(super.host);

  @override
  String get id => 'avalanche';

  /// Bulletins lus, gardés même quand la couche est masquée : la fiche météo
  /// d'un point s'en sert.
  AvalancheData? data;
  int _day = 0;
  bool _loading = false;
  String? _error;

  @override
  void read(SharedPreferences p) =>
      on = mode == SpotMode.neige && (p.getBool('avalanche') ?? false);

  @override
  Future<void> write(SharedPreferences p) async {
    if (mode == SpotMode.neige) await p.setBool('avalanche', on);
  }

  @override
  void clear() => _error = null;

  @override
  void show(bool v) {
    if (v && data != null) {
      // Déjà lus : rien à redemander.
      update(() {
        on = true;
        clear();
      });
      host.save();
    } else {
      super.show(v);
    }
  }

  @override
  Future<void> load() async {
    update(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await fetchAvalanche();
      if (!mounted) return;
      update(() {
        data = d;
        _day = _day.clamp(0, d.days.length - 1);
      });
    } catch (e) {
      if (mounted) update(() => _error = '$e');
    } finally {
      if (mounted) update(() => _loading = false);
    }
  }

  @override
  bool onTap(LatLng p) {
    final r = on ? data?.regionAt(p) : null;
    if (r == null) return false;
    showAvalancheSheet(
      context,
      data: data!,
      region: r,
      day: _day,
      onWeather: () => host.showWeather(p),
    );
    return true;
  }

  @override
  List<Widget> surfaces() {
    final a = data;
    if (a == null || a.days.isEmpty) return const [];
    final d = a.days[_day.clamp(0, a.days.length - 1)];
    return [
      PolygonLayer(
        polygons: [
          for (final r in a.regions)
            if (avalancheColors[d.level(r.id)] case final col?)
              for (final rings in r.polygons)
                if (rings.isNotEmpty)
                  Polygon(
                    points: rings.first,
                    holePointsList: rings.length > 1 ? rings.sublist(1) : null,
                    color: col.withValues(alpha: host.opacity.of('avalanche')),
                    borderColor: Colors.black38,
                    borderStrokeWidth: 0.8,
                  ),
        ],
      ),
    ];
  }

  @override
  LayerInfo info() {
    final days = data?.days ?? const [];
    final fmt = DateFormat('EEE d', 'fr_FR');
    return LayerInfo(
      id: id,
      source: 'Bulletins officiels',
      opacity: true,
      busy: _loading,
      onRefresh: load,
      onClose: () => show(false),
      alert: _error,
      // Un bulletin par jour : le choix reste visible menu fermé.
      controls: days.isEmpty
          ? null
          : Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              children: [
                for (final (i, d) in days.indexed)
                  ChoiceChip(
                    label: Text(fmt.format(d.date)),
                    selected: _day == i,
                    onSelected: (_) => update(() => _day = i),
                  ),
              ],
            ),
      legend: const _AvalancheLegend(),
    );
  }

  @override
  List<String> get credits => const ['Avalanches : EAWS'];
}

/// Échelle du risque, de 1 à 5.
class _AvalancheLegend extends StatelessWidget {
  const _AvalancheLegend();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final e in avalancheColors.entries)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          color: e.value,
          child: Text(
            '${e.key}',
            style: TextStyle(
              fontSize: 11,
              color: e.key >= 4 ? Colors.white : Colors.black,
            ),
          ),
        ),
    ],
  );
}
