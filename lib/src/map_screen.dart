import 'dart:math' as math;
import 'dart:async';

import 'package:intl/intl.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'layers.dart';
import 'tracking.dart';
import 'tracks_screen.dart';
import 'weather.dart';
import 'weather_layers.dart';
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
  bool _slopes = false;
  WeatherField? _wField;
  WeatherGrid? _grid;
  int _gridHour = 0;
  bool _gridLoading = false;
  String? _gridError;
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
      _layer = allBaseLayers.firstWhere(
        (l) => l.id == id,
        orElse: () => allBaseLayers.first,
      );
      _hiking = p.getBool('hiking') ?? false;
      _slopes = p.getBool('slopes') ?? false;
    });
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('layer', _layer.id);
    await p.setBool('hiking', _hiking);
    await p.setBool('slopes', _slopes);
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
        const Duration(seconds: 1),
        (_) => mounted ? setState(() {}) : null,
      );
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

  Future<void> _loadGrid() async {
    final f = _wField;
    if (f == null) return;
    final b = _map.camera.visibleBounds;
    final keepTime = _grid != null && _grid!.times.isNotEmpty
        ? _grid!.times[_gridHour]
        : null;
    setState(() {
      _gridLoading = true;
      _gridError = null;
    });
    try {
      final g = await fetchWeatherGrid(
        southWest: b.southWest,
        northEast: b.northEast,
        field: f,
      );
      if (!mounted || _wField != f) return;
      var idx = keepTime == null ? 0 : g.times.indexOf(keepTime);
      if (idx < 0) idx = 0;
      setState(() {
        _grid = g;
        _gridHour = idx;
        if (g.times.isEmpty) {
          _gridError =
              '${g.model.name} ne couvre pas cette zone '
              'ou ne fournit pas « ${f.label} ».';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _gridError = '$e');
    } finally {
      if (mounted) setState(() => _gridLoading = false);
    }
  }

  void _setWeatherField(WeatherField? f) {
    setState(() {
      _wField = f;
      _grid = null;
      _gridError = null;
    });
    if (f != null) _loadGrid();
  }

  void _chooseLayer() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
          maxWidth: 640, maxHeight: MediaQuery.sizeOf(context).height * 0.85),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ListView(
          shrinkWrap: true,
          children: [
            RadioGroup<String>(
              groupValue: _layer.id,
              onChanged: (id) {
                setState(
                  () => _layer = allBaseLayers.firstWhere((l) => l.id == id),
                );
                _savePrefs();
                Navigator.pop(ctx);
              },
              child: Column(
                children: [
                  for (final l in allBaseLayers)
                    RadioListTile<String>(value: l.id, title: Text(l.name)),
                ],
              ),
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
            SwitchListTile(
              title: const Text('Pentes > 30°'),
              subtitle: const Text('IGN (montagnes françaises) et swisstopo'),
              value: _slopes,
              onChanged: (v) {
                setState(() => _slopes = v);
                setSheet(() {});
                _savePrefs();
              },
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Couche météo',
                      style: Theme.of(ctx).textTheme.titleSmall,
                    ),
                  ),
                  ModelChip(
                    onChanged: () {
                      setSheet(() {});
                      _loadGrid();
                    },
                  ),
                ],
              ),
            ),
            RadioGroup<String>(
              groupValue: _wField?.name ?? 'none',
              onChanged: (v) {
                _setWeatherField(
                  v == 'none' ? null : WeatherField.values.byName(v!),
                );
                Navigator.pop(ctx);
              },
              child: Column(
                children: [
                  const RadioListTile<String>(
                    value: 'none',
                    title: Text('Aucune'),
                  ),
                  for (final f in WeatherField.values)
                    RadioListTile<String>(value: f.name, title: Text(f.label)),
                ],
              ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            f == null
                ? 'Aucun point enregistré.'
                : 'Trace enregistrée : ${f.uri.pathSegments.last}',
          ),
        ),
      );
    } else {
      await _recorder.start();
      if (_recorder.recording) setState(() => _follow = true);
    }
  }

  Future<void> _openTracks() async {
    final pts = await Navigator.push<List<TrackPoint>>(
      context,
      MaterialPageRoute(builder: (_) => const TracksScreen()),
    );
    if (pts == null || pts.isEmpty) return;
    setState(() {
      _shownTrack = pts;
      _follow = false;
    });
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: pts.map((p) => p.position).toList(),
        padding: const EdgeInsets.all(40),
      ),
    );
  }

  Widget _weatherPanel(BuildContext context) {
    final g = _grid;
    final f = _wField!;
    final fmt = DateFormat('EEE d · HH:mm', 'fr_FR');
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.min(460, MediaQuery.sizeOf(context).width - 90),
      ),
      child: Card(
        elevation: 4,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${f.label} · ${selectedModel.value.name}'
                      '${g != null && g.times.isNotEmpty ? ' · ${fmt.format(g.times[_gridHour])}' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_gridLoading)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: 'Actualiser sur la zone visible',
                      icon: const Icon(Icons.refresh),
                      onPressed: _loadGrid,
                    ),
                  IconButton(
                    tooltip: 'Masquer la couche météo',
                    icon: const Icon(Icons.close),
                    onPressed: () => _setWeatherField(null),
                  ),
                ],
              ),
              if (_gridError != null)
                Text(
                  _gridError!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              if (g != null && g.times.length > 1)
                Slider(
                  value: _gridHour.toDouble(),
                  min: 0,
                  max: (g.times.length - 1).toDouble(),
                  divisions: g.times.length - 1,
                  label: fmt.format(g.times[_gridHour]),
                  onChanged: (v) => setState(() => _gridHour = v.round()),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4, right: 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: WeatherLegend(field: f),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
              if (_slopes) ...[
                TileLayer(
                  urlTemplate: ignSlopesOverlay,
                  maxNativeZoom: 16,
                  userAgentPackageName: 'ch.francois.carto_meteo_gps',
                ),
                TileLayer(
                  urlTemplate: swissSlopesOverlay,
                  maxNativeZoom: 17,
                  userAgentPackageName: 'ch.francois.carto_meteo_gps',
                ),
              ],
              if (_grid != null) ...weatherMapLayers(_grid!, _gridHour),
              if (_shownTrack != null)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _shownTrack!.map((p) => p.position).toList(),
                      color: Colors.blue,
                      strokeWidth: 4,
                    ),
                  ],
                ),
              if (_recorder.points.length > 1)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: _recorder.points.map((p) => p.position).toList(),
                      color: Colors.red,
                      strokeWidth: 4,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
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
                            BoxShadow(blurRadius: 4, color: Colors.black26),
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
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.deepOrange,
                        size: 40,
                      ),
                    ),
                ],
              ),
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
                    ((_hiking || _slopes) &&
                            !_layer.attribution.contains('swisstopo')
                        ? ' · © swisstopo'
                        : '') +
                    (_slopes && !_layer.attribution.contains('IGN')
                        ? ' · © IGN'
                        : '') +
                    (_wField != null ? ' · Météo : Open-Meteo.com' : ''),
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
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.layers),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _layer.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down),
                            ],
                          ),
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
          if (_wField != null)
            Positioned(left: 8, bottom: 28, child: _weatherPanel(context)),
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
                          horizontal: 16,
                          vertical: 8,
                        ),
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
            icon: Icon(
              _recorder.recording ? Icons.stop : Icons.fiber_manual_record,
            ),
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
