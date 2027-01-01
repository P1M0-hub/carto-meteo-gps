import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../avalanche_sheet.dart';
import '../settings.dart';
import '../snow.dart';
import 'band_row.dart';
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
  Widget band() {
    final a = data;
    final fmt = DateFormat('EEE d', 'fr_FR');
    return BandRow(
      host: host,
      title: 'Risque d\'avalanche',
      source: 'EAWS · services officiels',
      opacityId: 'avalanche',
      busy: _loading,
      onRefresh: load,
      onClose: () => show(false),
      extra: _error != null
          ? Text(
              _error!,
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in avalancheColors.entries)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              color: e.value,
              child: Text(
                '${e.key}',
                style: TextStyle(
                  fontSize: 11,
                  color: e.key >= 4 ? Colors.white : Colors.black,
                ),
              ),
            ),
          const SizedBox(width: 8),
          if (a != null)
            for (var i = 0; i < a.days.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  labelStyle: const TextStyle(fontSize: 11),
                  label: Text(fmt.format(a.days[i].date)),
                  selected: _day == i,
                  onSelected: (_) => update(() => _day = i),
                ),
              ),
        ],
      ),
    );
  }

  @override
  List<String> get credits => const ['Avalanches : EAWS'];
}
