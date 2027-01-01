import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'ma_sortie_ui.dart';
import 'tile_tints.dart';

/// Centre de départ de la carte pour pointer un lieu : celui de la carte
/// principale au moment où le formulaire s'ouvre.
LatLng? pickPlaceCenter;

/// Lieux pointés : le sommet, et le départ quand il est demandé.
typedef PickedPlaces = ({LatLng? start, LatLng summit});

/// Carte plein écran : toucher le sommet (et le départ avec
/// [withStart]), puis « Valider ».
class PickPlaceScreen extends StatefulWidget {
  const PickPlaceScreen({
    super.key,
    this.initial,
    this.initialStart,
    this.withStart = false,
  });
  final LatLng? initial;
  final LatLng? initialStart;

  /// Sortie sans trace : pointer aussi le départ.
  final bool withStart;

  @override
  State<PickPlaceScreen> createState() => _PickPlaceScreenState();
}

class _PickPlaceScreenState extends State<PickPlaceScreen> {
  late LatLng? _summit = widget.initial;
  late LatLng? _start = widget.initialStart;

  /// Point que le prochain toucher place : départ d'abord, puis sommet.
  late bool _placingStart = widget.withStart && _start == null;
  static final _layer = allBaseLayers.firstWhere((l) => l.id == 'opentopomap');
  static const _green = Color(0xFF43A047);

  void _tap(LatLng p) => setState(() {
    if (_placingStart) {
      _start = p;
      // Le départ posé, on passe au sommet s'il manque.
      if (_summit == null) _placingStart = false;
    } else {
      _summit = p;
    }
  });

  String get _hint {
    if (!widget.withStart) {
      return _summit == null
          ? 'Touchez le sommet ou le lieu de la sortie.'
          : 'Lieu choisi. Touchez ailleurs pour le déplacer.';
    }
    if (_placingStart) {
      return _start == null
          ? 'Touchez le point de départ.'
          : 'Départ placé. Touchez ailleurs pour le déplacer.';
    }
    return _summit == null
        ? 'Touchez le sommet.'
        : 'Sommet placé. Touchez ailleurs pour le déplacer.';
  }

  Marker _pin(LatLng p, Color c, IconData icon) => Marker(
    point: p,
    width: 44,
    height: 44,
    alignment: Alignment.topCenter,
    child: Icon(icon, color: c, size: 44),
  );

  @override
  Widget build(BuildContext context) {
    final center = widget.initial ?? widget.initialStart;
    return recThemed(
      Scaffold(
        appBar: AppBar(
          title: RecTitle(
            widget.withStart ? 'Départ et sommet' : 'Pointer le lieu',
          ),
        ),
        body: Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter:
                    center ?? pickPlaceCenter ?? const LatLng(45.9, 6.9),
                initialZoom: center != null
                    ? 13
                    : pickPlaceCenter != null
                    ? 11
                    : 8,
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onTap: (_, p) => _tap(p),
              ),
              children: [
                // « Ma sortie » est en Spot Neige : même fond que sa carte.
                TileLayer(
                  tileProvider: TintedTileProvider(_layer.id, TileTint.winter),
                  urlTemplate: _layer.urlTemplate,
                  maxNativeZoom: _layer.maxNativeZoom,
                  userAgentPackageName: 'ch.francois.carto_meteo_gps',
                ),
                if (_start != null && _summit != null)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: [_start!, _summit!],
                        color: Colors.white70,
                        strokeWidth: 2,
                        pattern: StrokePattern.dashed(segments: const [8, 6]),
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (_start case final p?) _pin(p, _green, Icons.flag),
                    if (_summit case final p?)
                      _pin(p, recRed, Icons.location_on),
                  ],
                ),
              ],
            ),
            if (widget.withStart)
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Center(
                  child: SegmentedButton<bool>(
                    style: SegmentedButton.styleFrom(
                      backgroundColor: const Color(0xE6141414),
                    ),
                    segments: const [
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.flag, color: _green),
                        label: Text('Départ'),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.location_on, color: recRed),
                        label: Text('Sommet'),
                      ),
                    ],
                    selected: {_placingStart},
                    onSelectionChanged: (v) =>
                        setState(() => _placingStart = v.first),
                  ),
                ),
              ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: SafeArea(
                child: Material(
                  color: const Color(0xE6141414),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(child: Text(_hint)),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _summit == null
                              ? null
                              : () => Navigator.pop<PickedPlaces>(context, (
                                  start: _start,
                                  summit: _summit!,
                                )),
                          child: const Text('Valider'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
