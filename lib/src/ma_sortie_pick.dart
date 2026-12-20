import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'ma_sortie_ui.dart';

/// Centre de départ de la carte pour pointer un lieu : celui de la carte
/// principale au moment où le formulaire s'ouvre.
LatLng? pickPlaceCenter;

/// Carte plein écran : toucher le lieu de la sortie, puis « Valider ».
/// Renvoie le point choisi.
class PickPlaceScreen extends StatefulWidget {
  const PickPlaceScreen({super.key, this.initial});
  final LatLng? initial;

  @override
  State<PickPlaceScreen> createState() => _PickPlaceScreenState();
}

class _PickPlaceScreenState extends State<PickPlaceScreen> {
  late LatLng? _point = widget.initial;
  static final _layer = allBaseLayers.firstWhere((l) => l.id == 'opentopomap');

  @override
  Widget build(BuildContext context) => recThemed(
    Scaffold(
      appBar: AppBar(title: const RecTitle('Pointer le lieu')),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: widget.initial ?? const LatLng(45.9, 6.9),
              initialZoom: widget.initial == null ? 8 : 13,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: (_, p) => setState(() => _point = p),
            ),
            children: [
              TileLayer(
                urlTemplate: _layer.urlTemplate,
                maxNativeZoom: _layer.maxNativeZoom,
                userAgentPackageName: 'ch.francois.carto_meteo_gps',
              ),
              if (_point case final p?)
                MarkerLayer(
                  markers: [
                    Marker(
                      point: p,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: const Icon(
                        Icons.location_on,
                        color: recRed,
                        size: 44,
                      ),
                    ),
                  ],
                ),
            ],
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
                      Expanded(
                        child: Text(
                          _point == null
                              ? 'Touchez le sommet ou le lieu de la sortie.'
                              : 'Lieu choisi. Touchez ailleurs pour le '
                                    'déplacer.',
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _point == null
                            ? null
                            : () => Navigator.pop(context, _point),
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
