import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../home_screen.dart' show showWindyKeyDialog;
import '../settings.dart';
import '../snow.dart';
import '../webcam_view.dart';
import 'band_row.dart';
import 'map_layer.dart';

/// Webcams de la zone affichée (Windy).
class WebcamsLayer extends SwitchLayer {
  WebcamsLayer(super.host);

  @override
  String get id => 'webcams';

  List<Webcam> _list = const [];
  String? _msg;
  bool _loading = false;

  /// La clé Windy manque : elle est demandée avant d'afficher la couche.
  bool get needsKey => on && windyKeyNeeded;

  @override
  Future<void> beforeOn(BuildContext ctx) async {
    if (windyKeyNeeded && ctx.mounted) await showWindyKeyDialog(ctx);
  }

  Future<void> askKey() async {
    await showWindyKeyDialog(context);
    load();
  }

  @override
  void read(SharedPreferences p) => on =
      p.getBool('webcams_${mode.name}') ??
      (mode == SpotMode.neige && (p.getBool('webcams') ?? false));

  @override
  Future<void> write(SharedPreferences p) =>
      p.setBool('webcams_${mode.name}', on);

  @override
  void clear() {
    _msg = null;
    _list = const [];
  }

  @override
  void onMoved() => load();

  @override
  Future<void> load() async {
    if (!on) return;
    final b = camera.visibleBounds;
    update(() => _loading = true);
    try {
      final list = await fetchWebcams(
        southWest: b.southWest,
        northEast: b.northEast,
        apiKey: windyKey.value,
      );
      if (!mounted || !on) return;
      update(() {
        _list = list;
        _msg = list.isEmpty
            ? 'Aucune webcam dans cette zone'
            : list.length >= 50
            ? '50 webcams affichées · zoomez pour en voir d\'autres'
            : null;
      });
    } on WindyKeyMissing {
      if (mounted) {
        update(() {
          _list = const [];
          _msg = 'Clé Windy à saisir (toucher ici)';
        });
      }
    } catch (e) {
      if (mounted) update(() => _msg = '$e');
    } finally {
      if (mounted) update(() => _loading = false);
    }
  }

  @override
  Widget band() => BandRow(
    host: host,
    title: 'Webcams',
    source: 'Windy.com',
    busy: _loading,
    onClose: () => show(false),
    child: Text(
      _msg ?? '${_list.length} webcams · touchez-en une pour l\'image',
      style: const TextStyle(fontSize: 12),
    ),
  );

  @override
  List<Widget> points() => [
    MarkerLayer(
      markers: [
        for (final w in _list)
          Marker(
            point: w.position,
            width: 34,
            height: 34,
            child: GestureDetector(
              onTap: () => showWebcamDialog(context, w),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.indigo, width: 2),
                  boxShadow: const [
                    BoxShadow(blurRadius: 3, color: Colors.black26),
                  ],
                ),
                child: const Icon(
                  Icons.videocam,
                  size: 18,
                  color: Colors.indigo,
                ),
              ),
            ),
          ),
      ],
    ),
  ];

  @override
  List<String> get credits => const ['Webcams : Windy.com'];
}
