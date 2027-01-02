import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ma_sortie_ui.dart';
import '../outings.dart';
import '../settings.dart';
import '../ski_routes.dart';
import '../spot_brand.dart';
import '../spot_cloud.dart';
import '../spot_server.dart';
import 'layer_info.dart';
import 'map_layer.dart';
import 'outing_sheet.dart';
import 'ski_routes_view.dart';

/// Sorties de ski de rando des derniers jours : Camptocamp et sites
/// partenaires, et celles publiées par les utilisateurs de Spot. Deuxième vue :
/// les itinéraires de la Fondation Petzl ([SkiRoutesView]).
class OutingsLayer extends SwitchLayer {
  OutingsLayer(super.host);

  late final _routes = SkiRoutesView(host, update);
  bool _wantRoutes = false;

  /// Sorties récentes : toujours dans l'appli ; dans la version web seulement
  /// avec le serveur Spot (Camptocamp et Skitour refusent les appels depuis un
  /// site).
  static bool get _hasRecent => !kIsWeb || serverHas('outings');
  bool get _routesView => _wantRoutes || !_hasRecent;

  @override
  String get id => 'outings';

  List<Outing> _list = const [];
  String? _msg;
  bool _loading = false;
  int _req = 0;

  // Sorties publiées par les utilisateurs de Spot (7 jours).
  List<PublishedSortie> _spotList = const [];
  String? _spotMsg;
  bool _spotLoading = false;

  @override
  void read(SharedPreferences p) {
    on = mode == SpotMode.neige && (p.getBool('outings') ?? false);
    _wantRoutes = p.getString('outingsView') == 'traces';
  }

  @override
  Future<void> write(SharedPreferences p) async {
    if (mode != SpotMode.neige) return;
    await p.setBool('outings', on);
    await p.setString('outingsView', _wantRoutes ? 'traces' : 'recent');
  }

  void _setView(String id) {
    final routes = id == 'traces';
    if (routes == _wantRoutes) return;
    update(() => _wantRoutes = routes);
    host.save();
    start();
  }

  @override
  void clear() {
    _routes.clear();
    _msg = null;
    _list = const [];
    _spotMsg = null;
    _spotList = const [];
  }

  @override
  void start() {
    load();
    if (!_routesView) _loadSpot();
  }

  /// Les sorties Spot sont toutes chargées une fois : elles ne dépendent pas
  /// de la zone affichée.
  @override
  void onMoved() => load();

  @override
  Future<void> load() async {
    if (!on) return;
    if (_routesView) return _routes.load();
    final b = camera.visibleBounds;
    final req = ++_req;
    update(() => _loading = true);
    try {
      final r = await fetchOutings(
        southWest: b.southWest,
        northEast: b.northEast,
        skitour: skitourApi,
      );
      if (!mounted || !on || req != _req) return;
      update(() {
        _list = r.outings;
        _msg = r.outings.isEmpty
            ? 'Aucune sortie ces $outingsDays derniers jours dans cette zone'
            : [
                r.total > r.outings.length
                    ? '${r.outings.length} sorties sur ${r.total} · '
                          'zoomez pour voir les autres'
                    : '${r.outings.length} sorties en $outingsDays jours · '
                          'touchez-en une',
                if (_list.any((o) => o.skitour?.hasTrack ?? false))
                  'traces Skitour',
                if (!r.partners) 'Camptocamp seul (partenaires injoignables)',
                if (r.skitourError != null) 'traces Skitour indisponibles',
              ].join(' · ');
      });
    } catch (e) {
      if (mounted && req == _req) {
        update(() => _msg = 'Sorties indisponibles : $e');
      }
    } finally {
      if (mounted && req == _req) {
        update(() => _loading = false);
      }
    }
  }

  Future<void> _loadSpot() async {
    if (!on) return;
    update(() => _spotLoading = true);
    try {
      final list = await fetchPublishedSorties();
      if (!mounted || !on) return;
      update(() {
        _spotList = list;
        _spotMsg = list.isEmpty
            ? 'Aucune sortie publiée ces 7 derniers jours'
            : '${list.length} sorties publiées en 7 jours · touchez-en une';
      });
    } catch (e) {
      if (mounted) update(() => _spotMsg = 'Sorties Spot indisponibles : $e');
    } finally {
      if (mounted) update(() => _spotLoading = false);
    }
  }

  void _openSpot(PublishedSortie o) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141414),
      builder: (ctx) => recThemed(
        PublishedSortieSheet(
          sortie: o,
          onShowTrack: (pts) {
            Navigator.of(ctx).pop();
            host.showTrack(pts, draw: true);
          },
        ),
      ),
    );
  }

  /// Couleur d'une sortie selon son ancienneté.
  static Color _color(Outing o) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(o.date.year, o.date.month, o.date.day);
    final age = today.difference(d).inDays;
    if (age <= 1) return const Color(0xFF1B7F3B); // aujourd'hui, hier
    if (age <= 3) return const Color(0xFFE07B00);
    return const Color(0xFF7A7A7A);
  }

  void _open(Outing o) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => OutingSheet(
        outing: o,
        onShowTrack: (pts) {
          Navigator.of(ctx).pop();
          host.showTrack(pts);
        },
      ),
    );
  }

  @override
  bool onTap(LatLng p) => on && _routesView && _routes.onTap(p);

  @override
  LayerInfo info() => LayerInfo(
    id: id,
    source: _routesView ? 'Fondation Petzl' : 'camptocamp, Skitour…',
    views: [if (_hasRecent) ('recent', '7 jours'), ('traces', 'Traces')],
    choice: _routesView ? 'traces' : 'recent',
    onChoice: _setView,
    busy: _routesView ? _routes.loading : _loading || _spotLoading,
    onClose: () => show(false),
    legend: _routesView ? const SkiRoutesLegend() : null,
    message: _routesView
        ? _routes.message
        : [
            _msg ?? 'Chargement des sorties…',
            // Sorties publiées par les utilisateurs de Spot (pastille noire).
            if (_spotList.isNotEmpty)
              '${_spotList.length} sorties Spot (pastille noire)'
            else if (_spotMsg != null && _spotMsg!.contains('indisponibles'))
              'sorties Spot indisponibles',
          ].join(' · '),
  );

  @override
  List<Widget> points() => _routesView
      ? _routes.draw()
      : [
          // Traces GPS Skitour, sous les pastilles.
          PolylineLayer(
            polylines: [
              for (final o in _list.reversed)
                if (o.skitour case final s? when s.hasTrack)
                  Polyline(
                    points: s.track,
                    color: _color(o).withValues(alpha: 0.9),
                    strokeWidth: 3,
                    borderColor: Colors.white,
                    borderStrokeWidth: 1.5,
                  ),
            ],
          ),
          MarkerLayer(
            markers: [
              // Les plus anciennes d'abord : les récentes sont dessinées dessus.
              for (final o in _list.reversed)
                Marker(
                  point: o.position,
                  width: 30,
                  height: 30,
                  child: GestureDetector(
                    onTap: () => _open(o),
                    child: Opacity(
                      opacity: o.approximate ? 0.55 : 1,
                      child: Container(
                        decoration: BoxDecoration(
                          color: _color(o),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(blurRadius: 3, color: Colors.black38),
                          ],
                        ),
                        child: const Icon(
                          Icons.downhill_skiing,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          MarkerLayer(
            markers: [
              for (final o in _spotList.reversed)
                Marker(
                  point: o.position,
                  width: 30,
                  height: 30,
                  child: GestureDetector(
                    onTap: () => _openSpot(o),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black,
                        shape: BoxShape.circle,
                        border: Border.all(color: spotYellow, width: 2),
                        boxShadow: const [
                          BoxShadow(blurRadius: 3, color: Colors.black38),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: const RecIcon(size: 18),
                    ),
                  ),
                ),
            ],
          ),
        ];

  @override
  List<String> get credits => [
    _routesView ? skiRoutesCredit : outingsAttribution,
  ];
}
