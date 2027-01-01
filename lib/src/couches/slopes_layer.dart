import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../italy_slopes.dart';
import '../layers.dart';
import '../offline.dart';
import 'layer_info.dart';
import 'map_layer.dart';

/// Pentes de plus de 30° (IGN, swisstopo et TINITALY).
class SlopesLayer extends SwitchLayer {
  SlopesLayer(super.host);

  @override
  String get id => 'slopes';

  final _italy = ItalySlopeTileProvider();

  @override
  void read(SharedPreferences p) =>
      on = inMenu && (p.getBool('slopes_${mode.name}') ?? false);

  @override
  Future<void> write(SharedPreferences p) =>
      p.setBool('slopes_${mode.name}', on);

  @override
  LayerInfo info() => LayerInfo(
    id: id,
    source: 'IGN, swisstopo, TINITALY',
    opacity: true,
    onClose: () => show(false),
    legend: const SlopeLegend(),
    message: 'Italie : zoomez pour voir les pentes.',
  );

  @override
  List<Widget> surfaces() => [
    Opacity(
      opacity: host.opacity.of(id),
      child: TileLayer(
        tileProvider: OfflineTileProvider('slopes_ign'),
        urlTemplate: ignSlopesOverlay,
        maxNativeZoom: 16,
        userAgentPackageName: appUserAgent,
      ),
    ),
    // Italie : pente TINITALY (INGV), visible à partir du zoom 10.
    Opacity(
      opacity: host.opacity.of(id),
      child: TileLayer(
        tileProvider: _italy,
        urlTemplate: 'tinitaly://{z}/{x}/{y}',
        minZoom: 10,
        minNativeZoom: 10,
        maxNativeZoom: 14,
        userAgentPackageName: appUserAgent,
      ),
    ),
    Opacity(
      opacity: host.opacity.of(id),
      child: TileLayer(
        tileProvider: OfflineTileProvider('slopes_ch'),
        urlTemplate: swissSlopesOverlay,
        maxNativeZoom: 17,
        userAgentPackageName: appUserAgent,
      ),
    ),
  ];

  @override
  List<String> get credits => const [
    '© swisstopo',
    '© IGN',
    tinitalyAttribution,
  ];
}

/// Légende des pentes (mêmes couleurs chez IGN et swisstopo).
class SlopeLegend extends StatelessWidget {
  const SlopeLegend({super.key});

  @override
  Widget build(BuildContext context) {
    const items = [
      ('30–35°', Color(0xFFF2E50A)),
      ('35–40°', Color(0xFFF39419)),
      ('40–45°', Color(0xFFE4003A)),
      ('> 45°', Color(0xFFC889BB)),
    ];
    return Wrap(
      spacing: 4,
      children: [
        for (final (t, c) in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            color: c,
            child: Text(
              t,
              style: const TextStyle(fontSize: 11, color: Colors.black),
            ),
          ),
      ],
    );
  }
}
