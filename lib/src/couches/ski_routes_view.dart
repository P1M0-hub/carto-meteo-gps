import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../offline.dart';
import '../ski_routes.dart';
import 'map_layer.dart';

const _routeColor = Color(0xFFC800FF);
const _hardColor = Color(0xFFFF1744);

/// Vue « Traces » de la couche Sorties : de loin, les images de l'IGN ; de
/// près, les tracés eux-mêmes, chargés avec une marge autour de l'écran.
class SkiRoutesView {
  SkiRoutesView(this.host, this.update);
  final MapHost host;
  final void Function(VoidCallback change) update;

  List<SkiRoute> _routes = const [];
  LatLngBounds? _loaded;
  bool _failed = false;
  int _req = 0;
  bool loading = false;

  bool get _near => host.zoom >= skiRoutesMinZoom;

  /// Tout l'écran a ses tracés.
  bool get _ready =>
      _near &&
      (_loaded?.containsBounds(host.map.camera.visibleBounds) ?? false);

  void clear() {
    _req++;
    loading = _failed = false;
    _routes = const [];
    _loaded = null;
  }

  Future<void> load() async {
    if (!_near || _ready) return;
    final b = host.map.camera.visibleBounds;
    final dLat = (b.north - b.south) * .3, dLon = (b.east - b.west) * .3;
    final area = LatLngBounds(
      LatLng(b.south - dLat, b.west - dLon),
      LatLng(b.north + dLat, b.east + dLon),
    );
    final req = ++_req;
    update(() => loading = true);
    try {
      final list = await fetchSkiRoutes(area);
      if (req != _req) return;
      update(() {
        _routes = list;
        _loaded = area;
        _failed = false;
      });
    } catch (_) {
      if (req == _req) update(() => _failed = true);
    } finally {
      if (req == _req) update(() => loading = false);
    }
  }

  String get message => !_near
      ? 'Traces Fondation Petzl et Skitourenguru, France. Zoome pour voir les '
            'noms et les passages délicats.'
      : _failed && !_ready
      ? 'Détail des traces indisponible (réseau ?)'
      : _ready && _routes.isEmpty
      ? 'Aucune trace ici : elles couvrent les massifs français.'
      : 'Traces Fondation Petzl et Skitourenguru, France. Touche une trace '
            'pour son nom.';

  List<Widget> draw() => [
    if (!_ready)
      ColorFiltered(
        colorFilter: const ColorFilter.mode(_routeColor, BlendMode.srcIn),
        child: TileLayer(
          tileProvider: OfflineTileProvider('ski_routes'),
          urlTemplate: skiRouteTiles,
          minZoom: skiRouteTilesMinZoom.toDouble(),
          minNativeZoom: skiRouteTilesMinZoom,
          maxNativeZoom: skiRouteTilesMaxZoom,
          userAgentPackageName: appUserAgent,
        ),
      )
    else
      PolylineLayer(
        polylines: [
          for (final r in _routes)
            if (!r.hard)
              Polyline(points: r.points, color: _routeColor, strokeWidth: 3),
          for (final r in _routes)
            if (r.hard)
              Polyline(
                points: r.points,
                color: _hardColor,
                strokeWidth: 3,
                pattern: StrokePattern.dashed(segments: const [8, 6]),
              ),
        ],
      ),
  ];

  /// Trace touchée : son nom, ou ceux des itinéraires qui s'y rejoignent.
  bool onTap(LatLng p) {
    if (!_ready) return false;
    // 16 points d'écran autour du doigt.
    final c = host.map.camera;
    final edge = c.unprojectAtZoom(c.projectAtZoom(p) + const Offset(16, 0));
    final near = skiRoutesNear(_routes, p, const Distance()(p, edge));
    if (near.isEmpty) return false;
    final first = near.first;
    _show(p, first.names.toList()..sort(), first.hard);
    return true;
  }

  void _show(LatLng p, List<String> names, bool hard) {
    showModalBottomSheet<void>(
      context: host.context,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (names.isEmpty) const Text('Trace sans nom'),
              for (final n in names)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(n, style: Theme.of(ctx).textTheme.titleMedium),
                ),
              if (hard)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: _hardColor),
                      SizedBox(width: 8),
                      Text('Passage délicat'),
                    ],
                  ),
                ),
              const Text(
                'Itinéraire proposé par la Fondation Petzl et Skitourenguru, '
                'pas une trace récente. Il ne dit rien des conditions du jour.',
                style: TextStyle(fontSize: 12),
              ),
              TextButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  host.showWeather(p);
                },
                icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                label: const Text('Météo à cet endroit'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Trait plein : trace ; pointillé rouge : passage délicat.
class SkiRoutesLegend extends StatelessWidget {
  const SkiRoutesLegend({super.key});

  @override
  Widget build(BuildContext context) {
    Widget dash(Color c, double w) => Container(width: w, height: 4, color: c);
    Widget item(List<Widget> line, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...line,
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 13)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item([dash(_routeColor, 26)], 'Trace'),
          const SizedBox(width: 20),
          item([
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              dash(_hardColor, 7),
            ],
          ], 'Passage délicat'),
        ],
      ),
    );
  }
}
