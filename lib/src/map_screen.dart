import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'layers.dart';
import 'tracking.dart';
import 'tracks_screen.dart';
import 'weather_sheet.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();
  final _recorder = TrackRecorder();
  BaseLayer _layer = allBaseLayers.first;
  bool _hiking = false;
  LatLng? _weatherPoint;
  List<TrackPoint>? _shownTrack;
  bool _follow = false;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _recorder.addListener(_onRecorder);
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    final id = p.getString('layer');
    setState(() {
      _layer = allBaseLayers.firstWhere((l) => l.id == id,
          orElse: () => allBaseLayers.first);
      _hiking = p.getBool('hiking') ?? false;
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('layer', _layer.id);
    await p.setBool('hiking', _hiking);
  }

  void _onRecorder() {
    final pos = _recorder.lastPosition;
    if (_follow && pos != null) {
      _map.move(LatLng(pos.latitude, pos.longitude), _map.camera.zoom);
    }
    if (_recorder.error != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(_recorder.error!)));
      _recorder.error = null;
    }
    // Rafraîchit le chrono chaque seconde pendant l'enregistrement.
    if (_recorder.recording && _clock == null) {
      _clock = Timer.periodic(
          const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
    } else if (!_recorder.recording) {
      _clock?.cancel();
      _clock = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _clock?.cancel();
    _recorder.removeListener(_onRecorder);
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    final p = await _recorder.locateOnce();
    if (p != null) {
      _map.move(LatLng(p.latitude, p.longitude), 15);
      setState(() => _follow = true);
    }
  }

  void _showWeather(LatLng point) {
    setState(() => _weatherPoint = point);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => WeatherSheet(point: point),
    ).whenComplete(() {
      if (mounted) setState(() => _weatherPoint = null);
    });
  }

  void _chooseLayer() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ListView(
          shrinkWrap: true,
          children: [
            RadioGroup<String>(
              groupValue: _layer.id,
              onChanged: (id) {
                setState(() =>
                    _layer = allBaseLayers.firstWhere((l) => l.id == id));
                _savePrefs();
                Navigator.pop(ctx);
              },
              child: Column(children: [
                for (final l in allBaseLayers)
                  RadioListTile<String>(value: l.id, title: Text(l.name)),
              ]),
            ),
            const Divider(),
            SwitchListTile(
              title: const Text('Chemins de randonnée (Suisse)'),
              value: _hiking,
              onChanged: (v) {
                setState(() => _hiking = v);
                setSheet(() {});
                _savePrefs();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleRecording() async {
    if (_recorder.recording) {
      final f = await _recorder.stop();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(f == null
            ? 'Aucun point enregistré.'
            : 'Trace enregistrée : ${f.uri.pathSegments.last}'),
      ));
    } else {
      await _recorder.start();
      if (_recorder.recording) setState(() => _follow = true);
    }
  }

  Future<void> _openTracks() async {
    final pts = await Navigator.push<List<TrackPoint>>(
        context, MaterialPageRoute(builder: (_) => const TracksScreen()));
    if (pts == null || pts.isEmpty) return;
    setState(() {
      _shownTrack = pts;
      _follow = false;
    });
    _map.fitCamera(CameraFit.coordinates(
      coordinates: pts.map((p) => p.position).toList(),
      padding: const EdgeInsets.all(40),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pos = _recorder.lastPosition;
    final stats = TrackStats(_recorder.points);
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: const LatLng(46.5, 7.0),
              initialZoom: 8,
              maxZoom: 19,
              onTap: (_, p) => _showWeather(p),
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _follow) setState(() => _follow = false);
              },
            ),
            children: [
              TileLayer(
                key: ValueKey(_layer.id),
                urlTemplate: _layer.urlTemplate,
                maxNativeZoom: _layer.maxNativeZoom,
                userAgentPackageName: 'ch.francois.carto_meteo_gps',
              ),
              if (_hiking)
                TileLayer(
                  urlTemplate: swissHikingOverlay,
                  maxNativeZoom: 18,
                  userAgentPackageName: 'ch.francois.carto_meteo_gps',
                ),
              if (_shownTrack != null)
                PolylineLayer(polylines: [
                  Polyline(
                    points: _shownTrack!.map((p) => p.position).toList(),
                    color: Colors.blue,
                    strokeWidth: 4,
                  ),
                ]),
              if (_recorder.points.length > 1)
                PolylineLayer(polylines: [
                  Polyline(
                    points: _recorder.points.map((p) => p.position).toList(),
                    color: Colors.red,
                    strokeWidth: 4,
                  ),
                ]),
              MarkerLayer(markers: [
                if (pos != null)
                  Marker(
                    point: LatLng(pos.latitude, pos.longitude),
                    width: 22,
                    height: 22,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(blurRadius: 4, color: Colors.black26)
                        ],
                      ),
                    ),
                  ),
                if (_weatherPoint != null)
                  Marker(
                    point: _weatherPoint!,
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: const Icon(Icons.location_on,
                        color: Colors.deepOrange, size: 40),
                  ),
              ]),
            ],
          ),
          // Attribution obligatoire des fournisseurs de cartes.
          Positioned(
            left: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              color: Colors.white70,
              child: Text(
                _layer.attribution +
                    (_hiking && !_layer.attribution.contains('swisstopo')
                        ? ' · © swisstopo'
                        : ''),
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          // Barre du haut : couche + traces.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: Material(
                      elevation: 3,
                      borderRadius: BorderRadius.circular(24),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: _chooseLayer,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          child: Row(children: [
                            const Icon(Icons.layers),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(_layer.name,
                                    overflow: TextOverflow.ellipsis)),
                            const Icon(Icons.arrow_drop_down),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FloatingActionButton.small(
                    heroTag: 'tracks',
                    tooltip: 'Mes traces',
                    onPressed: _openTracks,
                    child: const Icon(Icons.route),
                  ),
                  if (_shownTrack != null)
                    FloatingActionButton.small(
                      heroTag: 'hide',
                      tooltip: 'Masquer la trace',
                      onPressed: () => setState(() => _shownTrack = null),
                      child: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
          ),
          if (_recorder.recording)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 64),
                  child: Center(
                    child: Card(
                      color: _recorder.paused
                          ? Colors.orange.shade100
                          : Colors.red.shade50,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: Text(
                          '${_recorder.paused ? '⏸' : '⏺'}  '
                          '${(stats.distanceMeters / 1000).toStringAsFixed(2)} km · '
                          '${_fmtDuration(DateTime.now().difference(_recorder.startedAt!))} · '
                          '+${stats.ascent.round()} m',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.small(
            heroTag: 'locate',
            tooltip: 'Ma position',
            onPressed: _locate,
            child: Icon(_follow ? Icons.my_location : Icons.location_searching),
          ),
          const SizedBox(height: 12),
          if (_recorder.recording) ...[
            FloatingActionButton.small(
              heroTag: 'pause',
              tooltip: _recorder.paused ? 'Reprendre' : 'Pause',
              onPressed: _recorder.togglePause,
              child: Icon(_recorder.paused ? Icons.play_arrow : Icons.pause),
            ),
            const SizedBox(height: 12),
          ],
          FloatingActionButton.extended(
            heroTag: 'rec',
            backgroundColor: _recorder.recording ? Colors.red : null,
            foregroundColor: _recorder.recording ? Colors.white : null,
            onPressed: _toggleRecording,
            icon: Icon(_recorder.recording
                ? Icons.stop
                : Icons.fiber_manual_record),
            label: Text(_recorder.recording ? 'Arrêter' : 'Enregistrer'),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

String _fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Utilisé par l'écran des traces.
String formatDuration(Duration d) => _fmtDuration(d);
