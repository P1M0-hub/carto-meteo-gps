import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../hut_sheet.dart';
import '../huts.dart';
import '../trip/trip_prep.dart';
import 'layer_info.dart';
import 'map_layer.dart';

/// Refuges, cabanes, abris et bivouacs (refuges.info et Camptocamp).
class HutsLayer extends SwitchLayer {
  HutsLayer(super.host);

  @override
  String get id => 'huts';

  List<Hut> _list = const [];
  String? _msg;
  bool _loading = false;
  int _req = 0;

  /// Zone dont tous les refuges sont déjà chargés.
  LatLngBounds? _area;

  /// Cette zone a-t-elle été chargée avec ses points d'eau ?
  bool _water = false;

  /// Points d'eau : à partir de ce zoom, sinon la carte est illisible.
  static const _waterZoom = 11.0;

  @override
  void read(SharedPreferences p) =>
      on = inMenu && (p.getBool('huts_${mode.name}') ?? false);

  @override
  Future<void> write(SharedPreferences p) => p.setBool('huts_${mode.name}', on);

  @override
  void clear() {
    _msg = null;
    _area = null;
    _loading = false;
    _list = const [];
  }

  @override
  void onMoved() => load();

  @override
  Future<void> load() async {
    if (!on) return;
    final b = camera.visibleBounds;
    // Déjà chargée : rien à redemander (et la carte reste utilisable sans
    // réseau dans cette zone).
    final water = camera.zoom >= _waterZoom;
    if ((_area?.containsBounds(b) ?? false) && (_water || !water)) {
      return;
    }
    final req = ++_req;
    update(() => _loading = true);
    try {
      final r = await fetchHuts(
        southWest: b.southWest,
        northEast: b.northEast,
        water: water,
      );
      if (!mounted || !on || req != _req) return;
      update(() {
        _list = r.huts;
        _water = water;
        // Source en panne : on redemandera au prochain déplacement.
        _area = r.complete && r.missing == null ? b : null;
        final notes = [
          if (r.huts.isEmpty) 'Aucun refuge dans cette zone',
          if (!r.complete) 'zoomez pour les voir tous',
          if (r.missing != null) '${r.missing} ne répond pas',
        ];
        _msg = notes.isEmpty ? null : notes.join(' · ');
      });
    } catch (_) {
      // Sans réseau : ceux des sorties préparées.
      final kept = await keptHuts(b);
      if (mounted && on && req == _req) {
        update(() {
          if (kept.isNotEmpty) _list = kept;
          _msg = kept.isNotEmpty
              ? 'sans réseau, ceux de la sortie préparée'
              : 'Refuges indisponibles (réseau ?)';
        });
      }
    } finally {
      if (mounted && req == _req) update(() => _loading = false);
    }
  }

  void _open(Hut h) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => HutSheet(
        hut: h,
        onWeather: () {
          Navigator.of(ctx).pop();
          host.showWeather(h.position, title: h.name);
        },
      ),
    );
  }

  /// Refuges dans la partie affichée (la zone chargée peut être plus grande).
  int get _visible {
    final b = camera.visibleBounds;
    return _list
        .where((h) => h.kind != HutKind.water && b.contains(h.position))
        .length;
  }

  @override
  LayerInfo info() => LayerInfo(
    id: id,
    source: 'refuges.info, camptocamp.org',
    busy: _loading,
    onClose: () => show(false),
    legend: HutLegend(water: host.zoom >= _waterZoom),
    message: _list.isEmpty
        ? _msg ?? 'Chargement des refuges…'
        : '$_visible refuges · ${_msg ?? 'touchez-en un pour sa fiche'}',
  );

  @override
  List<Widget> points() => [_badges(host.zoom)];

  /// Pastilles réduites de loin, pour ne pas couvrir la carte.
  Widget _badges(double zoom) {
    final size = zoom >= 11.5 ? 28.0 : (zoom >= 10 ? 20.0 : 12.0);
    // Zone à toucher un peu plus grande que la petite pastille.
    final box = math.max(size, 22.0);
    return MarkerLayer(
      markers: [
        // Points d'eau dessous, et de près seulement.
        for (final h in [
          if (zoom >= _waterZoom)
            ..._list.where((h) => h.kind == HutKind.water),
          ..._list.where((h) => h.kind != HutKind.water),
        ])
          Marker(
            point: h.position,
            width: box,
            height: box,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _open(h),
              child: Center(
                child: HutBadge(
                  h.kind,
                  size: h.kind == HutKind.water ? size * 0.75 : size,
                  closed: h.closed != null,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  List<String> get credits => const [hutsAttribution];
}
