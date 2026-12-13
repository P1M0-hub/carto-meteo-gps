import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'gpx.dart';
import 'home_screen.dart' show showWindyKeyDialog;
import 'layers.dart';
import 'offline.dart';
import 'settings.dart';
import 'snow.dart';
import 'spot_brand.dart';
import 'tracking.dart';
import 'tracks_screen.dart';
import 'weather.dart';
import 'weather_layers.dart';
import 'weather_sheet.dart';

const _ua = 'ch.francois.carto_meteo_gps';

/// Couleurs officielles de l'échelle européenne du risque d'avalanche.
const avalancheColors = {
  1: Color(0xFFCCFF66),
  2: Color(0xFFFFFF00),
  3: Color(0xFFFF9900),
  4: Color(0xFFFF0000),
  5: Color(0xFF8B0000),
};

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Nombre d'activations de chaque flux, pour classer le volet.
  Map<String, int> _usage = {};
  final _recorder = TrackRecorder();
  BaseLayer _layer = _defaultLayer;
  static final _defaultLayer = allBaseLayers.firstWhere(
    (l) => l.id == 'opentopomap',
  );
  bool _hiking = false;
  bool _slopes = false;

  /// Mode gris : le fond de carte passe en gris quand une couche est
  /// affichée, pour mieux lire les couleurs.
  bool _greyMode = true;

  /// Transparence de chaque couche, réglable dans le bandeau du bas.
  final Map<String, double> _opacity = {};
  double _op(String id) => _opacity[id] ?? _defaultOpacity(id);
  static double _defaultOpacity(String id) => switch (id) {
    'slopes' => 0.5,
    'avalanche' => 0.45,
    'cloudCover' => 1.0,
    'snowDepth' || 'freshSnow' => 0.7,
    'wind' => 0.65,
    _ => 0.55,
  };

  // Couche colorée (météo, neige fine, ensoleillement).
  WeatherField? _wField;
  WeatherGrid? _grid;
  ui.Image? _gridImg;
  int _gridHour = 0;

  /// Vrai pendant qu'on fait glisser le curseur du temps : la date des
  /// données s'affiche en haut de l'écran.
  bool _scrubbing = false;
  Timer? _scrubHide;
  bool _gridLoading = false;
  String? _gridError;
  String? _gridHint;

  // Mode Neige.
  bool _webcams = false;
  List<Webcam> _webcamList = const [];
  String? _webcamMsg;
  bool _webcamLoading = false;
  bool _avalanche = false;
  AvalancheData? _ava;
  int _avaDay = 0;
  bool _avaLoading = false;
  String? _avaError;

  LatLng? _weatherPoint;
  List<TrackPoint>? _shownTrack;
  bool _follow = false;
  Timer? _clock;
  Timer? _moveDebounce;

  SpotMode _mode = SpotMode.neige;
  bool get _neige => _mode == SpotMode.neige;
  String get _m => _mode.name;

  @override
  void initState() {
    super.initState();
    _recorder.addListener(_onRecorder);
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    // OpenTopoMap devient le fond par défaut (une fois, pour tout le monde).
    if (p.getBool('defaultOpenTopo') != true) {
      await p.setString('layer', _defaultLayer.id);
      await p.setBool('defaultOpenTopo', true);
    }
    final id = p.getString('layer');
    _mode = SpotMode.values.firstWhere(
      (m) => m.name == p.getString('mode'),
      orElse: () => SpotMode.neige,
    );
    final fieldName = p.getString('field_$_m') ?? (_neige ? '' : 'wind');
    setState(() {
      _layer = allBaseLayers.firstWhere(
        (l) => l.id == id,
        orElse: () => _defaultLayer,
      );
      _hiking = p.getBool('hiking') ?? false;
      _greyMode = p.getBool('greyMode') ?? true;
      _slopes = p.getBool('slopes_$_m') ?? _neige;
      if (p.getDouble('slopeOpacity') case final v?) _opacity['slopes'] = v;
      for (final k in p.getKeys()) {
        if (k.startsWith('opacity_')) {
          _opacity[k.substring(8)] = p.getDouble(k) ?? 0.5;
        }
      }
      _webcams =
          p.getBool('webcams_$_m') ??
          (_neige && (p.getBool('webcams') ?? false));
      _avalanche = _neige && (p.getBool('avalanche') ?? false);
      _usage = {
        for (final k in p.getKeys())
          if (k.startsWith('use_${_m}_'))
            k.substring('use_${_m}_'.length): p.getInt(k) ?? 0,
      };
    });
    final f = WeatherField.values.where((f) => f.name == fieldName);
    // Attend que la carte ait sa taille pour connaître la zone visible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (f.isNotEmpty && _fluxIds.contains(f.first.name)) _setField(f.first);
      if (_webcams) _loadWebcams();
      if (_avalanche) _loadAvalanche();
    });
  }

  /// Passe en mode Neige ou Vent : chaque mode garde ses propres couches.
  Future<void> _setMode(SpotMode m) async {
    if (m == _mode) return;
    await _savePrefs();
    final p = await SharedPreferences.getInstance();
    await p.setString('mode', m.name);
    setState(() {
      _wField = null;
      _grid = null;
      _gridError = null;
      _gridHint = null;
      _webcamList = const [];
      _webcamMsg = null;
    });
    await _loadPrefs();
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('layer', _layer.id);
    await p.setBool('hiking', _hiking);
    await p.setBool('greyMode', _greyMode);
    await p.setBool('slopes_$_m', _slopes);
    for (final e in _opacity.entries) {
      await p.setDouble('opacity_${e.key}', e.value);
    }
    await p.setString('field_$_m', _wField?.name ?? '');
    await p.setBool('webcams_$_m', _webcams);
    if (_neige) await p.setBool('avalanche', _avalanche);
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
    _moveDebounce?.cancel();
    _scrubHide?.cancel();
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

  /// Après un déplacement de la carte : recharge ce qui dépend de la zone.
  void _onMoved() {
    _moveDebounce?.cancel();
    _moveDebounce = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      setState(() {}); // libellés selon le zoom
      if (_wField == WeatherField.snowDepth ||
          _wField == WeatherField.relativeSnow) {
        _loadGrid();
      }
      if (_webcams) _loadWebcams();
    });
  }

  void _onTap(LatLng p) {
    final r = _avalanche ? _ava?.regionAt(p) : null;
    if (r != null) {
      _showAvalanche(r, p);
    } else {
      _showWeather(p);
    }
  }

  void _showWeather(LatLng point) {
    setState(() => _weatherPoint = point);
    Navigator.of(context)
        .push(
          PageRouteBuilder<void>(
            transitionDuration: const Duration(milliseconds: 250),
            reverseTransitionDuration: const Duration(milliseconds: 200),
            transitionsBuilder: (_, anim, _, child) =>
                FadeTransition(opacity: anim, child: child),
            pageBuilder: (_, _, _) => Theme(
              data: _darkTheme(),
              child: WeatherPage(point: point),
            ),
          ),
        )
        .whenComplete(() {
          if (mounted) setState(() => _weatherPoint = null);
        });
  }

  // ---------------------------------------------------------------- Grilles

  Future<void> _loadGrid() async {
    final f = _wField;
    if (f == null) return;
    final b = _map.camera.visibleBounds;
    final keepTime = _grid != null && _grid!.times.isNotEmpty
        ? _grid!.times[_gridHour.clamp(0, _grid!.times.length - 1)]
        : null;
    setState(() {
      _gridLoading = true;
      _gridError = null;
      _gridHint = null;
    });
    try {
      final g = switch (f) {
        WeatherField.snowDepth => await fetchFineSnowGrid(
          southWest: b.southWest,
          northEast: b.northEast,
        ),
        WeatherField.relativeSnow => await fetchRelativeSnowGrid(
          southWest: b.southWest,
          northEast: b.northEast,
        ),
        WeatherField.sunshine || WeatherField.freshSnow => await fetchDailyGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          field: f,
        ),
        _ => await fetchWeatherGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          field: f,
        ),
      };
      if (!mounted || _wField != f) return;
      var idx = keepTime == null ? -1 : g.times.indexOf(keepTime);
      if (idx < 0) {
        // Grille par jour : on part d'aujourd'hui.
        final now = DateTime.now();
        idx = g.times.indexWhere(
          (t) => t.year == now.year && t.month == now.month && t.day == now.day,
        );
      }
      if (idx < 0) idx = 0;
      _updateImage(g, idx);
      setState(() {
        _grid = g;
        _gridHour = idx;
        if (g.times.isEmpty) {
          _gridError =
              '${g.model.name} ne couvre pas cette zone '
              'ou ne fournit pas « ${f.label} ».';
        }
      });
    } on TooManyPoints catch (e) {
      if (mounted && _wField == f) {
        setState(() {
          _grid = null;
          _gridHint = '$e';
        });
      }
    } catch (e) {
      if (mounted && _wField == f) setState(() => _gridError = '$e');
    } finally {
      if (mounted) setState(() => _gridLoading = false);
    }
  }

  /// Image lissée de la grille pour l'heure choisie.
  Future<void> _updateImage(WeatherGrid g, int hour) async {
    final img = await gridImage(g, hour);
    // Ignore une image devenue obsolète (autre grille ou autre heure).
    if (!mounted || !identical(_grid, g) || _gridHour != hour) return;
    setState(() => _gridImg = img);
  }

  void _setHour(int h) {
    if (h == _gridHour) return;
    setState(() => _gridHour = h);
    if (_grid != null) _updateImage(_grid!, h);
  }

  void _setField(WeatherField? f) {
    setState(() {
      _wField = f;
      _grid = null;
      _gridImg = null;
      _gridError = null;
      _gridHint = null;
    });
    _savePrefs();
    if (f != null) _loadGrid();
  }

  // ---------------------------------------------------------------- Webcams

  Future<void> _loadWebcams() async {
    if (!_webcams) return;
    final b = _map.camera.visibleBounds;
    setState(() => _webcamLoading = true);
    try {
      final list = await fetchWebcams(
        southWest: b.southWest,
        northEast: b.northEast,
        apiKey: windyKey.value,
      );
      if (!mounted || !_webcams) return;
      setState(() {
        _webcamList = list;
        _webcamMsg = list.isEmpty
            ? 'Aucune webcam dans cette zone'
            : list.length >= 50
            ? '50 webcams affichées · zoomez pour en voir d\'autres'
            : null;
      });
    } on WindyKeyMissing {
      if (mounted) {
        setState(() {
          _webcamList = const [];
          _webcamMsg = 'Clé Windy à saisir (toucher ici)';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _webcamMsg = '$e');
    } finally {
      if (mounted) setState(() => _webcamLoading = false);
    }
  }

  void _setWebcams(bool v) {
    setState(() {
      _webcams = v;
      _webcamMsg = null;
      if (!v) _webcamList = const [];
    });
    _savePrefs();
    if (v) _loadWebcams();
  }

  void _showWebcam(Webcam w) {
    final fmt = DateFormat('EEE d MMM · HH:mm', 'fr_FR');
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (w.preview ?? w.thumbnail case final url?)
              InteractiveViewer(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, p) => p == null
                      ? child
                      : const SizedBox(
                          height: 200,
                          child: Center(child: CircularProgressIndicator()),
                        ),
                  errorBuilder: (_, _, _) => const SizedBox(
                    height: 120,
                    child: Center(child: Text('Image indisponible')),
                  ),
                ),
              )
            else
              const SizedBox(
                height: 120,
                child: Center(child: Text('Image indisponible')),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          w.title,
                          style: Theme.of(ctx).textTheme.titleMedium,
                        ),
                        Text(
                          [
                            if (w.updated != null)
                              'Mise à jour ${fmt.format(w.updated!)}',
                            'Webcams fournies par Windy.com',
                          ].join(' · '),
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- Avalanche

  Future<void> _loadAvalanche() async {
    setState(() {
      _avaLoading = true;
      _avaError = null;
    });
    try {
      final d = await fetchAvalanche();
      if (!mounted) return;
      setState(() {
        _ava = d;
        _avaDay = _avaDay.clamp(0, d.days.length - 1);
      });
    } catch (e) {
      if (mounted) setState(() => _avaError = '$e');
    } finally {
      if (mounted) setState(() => _avaLoading = false);
    }
  }

  void _setAvalanche(bool v) {
    setState(() {
      _avalanche = v;
      _avaError = null;
    });
    _savePrefs();
    if (v && _ava == null) _loadAvalanche();
  }

  void _showAvalanche(AvalancheRegion r, LatLng p) {
    final d = _ava!.days[_avaDay];
    final name = _ava!.names[r.id] ?? r.id;
    final lvl = d.level(r.id);
    final hi = d.level('${r.id}:high'), lo = d.level('${r.id}:low');
    final am = d.level('${r.id}:am'), pm = d.level('${r.id}:pm');
    String txt(int l) => l > 0 ? '$l – ${avalancheLevelNames[l]}' : '—';
    final fmt = DateFormat('EEEE d MMMM', 'fr_FR');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: avalancheColors[lvl] ?? Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      lvl > 0 ? '$lvl' : '?',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: lvl >= 4 ? Colors.white : Colors.black,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: Theme.of(ctx).textTheme.titleLarge),
                        Text(
                          'Risque ${lvl > 0 ? avalancheLevelNames[lvl] : 'non évalué'}'
                          ' · ${fmt.format(d.date)}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (hi > 0 && lo > 0 && hi != lo)
                Text('En altitude : ${txt(hi)}   ·   Plus bas : ${txt(lo)}'),
              if (am > 0 && pm > 0 && am != pm)
                Text('Matin : ${txt(am)}   ·   Après-midi : ${txt(pm)}'),
              const SizedBox(height: 8),
              Text(
                'Bulletin officiel : ${avalancheProvider(r.id)}, via EAWS. '
                'Lisez le bulletin complet avant toute sortie.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: spotYellow,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => _openBulletin(r.id),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Lire le bulletin'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _showWeather(p);
                    },
                    icon: const Icon(Icons.wb_sunny_outlined),
                    label: const Text('Météo à cet endroit'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Ouvre le bulletin complet du massif sur le site du service officiel.
  Future<void> _openBulletin(String regionId) async {
    final ok = await launchUrl(
      Uri.parse(avalancheBulletinUrl(regionId)),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible d\'ouvrir le bulletin.')),
      );
    }
  }

  List<Widget> _avalancheLayers() {
    final a = _ava;
    if (a == null || a.days.isEmpty) return const [];
    final d = a.days[_avaDay.clamp(0, a.days.length - 1)];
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
                    color: col.withValues(alpha: _op('avalanche')),
                    borderColor: Colors.black38,
                    borderStrokeWidth: 0.8,
                  ),
        ],
      ),
    ];
  }

  // ------------------------------------------------------------------ Flux

  /// Couches proposées dans le volet, dans un ordre fixe.
  List<String> get _fluxIds => _neige
      ? const [
          'slopes',
          'temperature',
          'cloudCover',
          'precipitation',
          'sunshine',
          'avalanche',
          'snowDepth',
          'relativeSnow',
          'freshSnow',
          'webcams',
        ]
      : const [
          'slopes',
          'temperature',
          'wind',
          'cloudCover',
          'precipitation',
          'sunshine',
          'webcams',
        ];

  /// Une couche est-elle affichée ? (le fond passe alors en gris)
  bool get _anyLayer => _wField != null || _avalanche || _slopes || _webcams;

  (String, IconData) _fluxInfo(String id) => switch (id) {
    'avalanche' => ('Risque d\'avalanche', Icons.warning_amber_rounded),
    'webcams' => ('Webcams', Icons.videocam_outlined),
    'slopes' => ('Pentes > 30°', Icons.terrain),
    'snowDepth' => ('Hauteur de neige', Icons.ac_unit),
    'freshSnow' => ('Neige fraîche', Icons.cloudy_snowing),
    'relativeSnow' => ('Neige relative', Icons.show_chart),
    'sunshine' => ('Ensoleillement', Icons.wb_sunny_outlined),
    'precipitation' => ('Précipitations', Icons.water_drop_outlined),
    'cloudCover' => ('Nébulosité', Icons.cloud_outlined),
    'temperature' => ('Température', Icons.thermostat),
    'wind' => ('Vent', Icons.air),
    _ => (id, Icons.layers),
  };

  bool _fluxOn(String id) => switch (id) {
    'avalanche' => _avalanche,
    'webcams' => _webcams,
    'slopes' => _slopes,
    _ => _wField?.name == id,
  };

  Future<void> _toggleFlux(String id, BuildContext ctx) async {
    final on = !_fluxOn(id);
    if (on) {
      _usage[id] = (_usage[id] ?? 0) + 1;
      final p = await SharedPreferences.getInstance();
      await p.setInt('use_${_m}_$id', _usage[id]!);
    }
    switch (id) {
      case 'avalanche':
        _setAvalanche(on);
      case 'webcams':
        if (on && windyKey.value.isEmpty && ctx.mounted) {
          await showWindyKeyDialog(ctx);
        }
        _setWebcams(on);
      case 'slopes':
        setState(() => _slopes = on);
        _savePrefs();
      default:
        // Une seule couche colorée à la fois.
        _setField(on ? WeatherField.values.byName(id) : null);
    }
  }

  /// Volet de droite : flux du mode, puis Paramètres, Position, Trace.
  Widget _drawer(BuildContext context) {
    return Drawer(
      backgroundColor: Colors.black,
      width: math.min(320, MediaQuery.sizeOf(context).width * 0.82),
      shape: const RoundedRectangleBorder(),
      child: Theme(
        data: _darkTheme(),
        child: StatefulBuilder(
          builder: (ctx, setDrawer) => SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      const SpotSmall(size: 28),
                      const Spacer(),
                      Text(
                        'Mode ${_mode.label}',
                        style: const TextStyle(color: spotYellow),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: DropdownButtonFormField<String>(
                          initialValue: _layer.id,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Fond de carte',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            for (final l in allBaseLayers)
                              DropdownMenuItem(
                                value: l.id,
                                child: Text(
                                  l.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (id) {
                            setState(
                              () => _layer = allBaseLayers.firstWhere(
                                (l) => l.id == id,
                              ),
                            );
                            setDrawer(() {});
                            _savePrefs();
                          },
                        ),
                      ),
                      CheckboxListTile(
                        title: const Text('Mode gris'),
                        subtitle: const Text(
                          'Fond en gris pour mieux lire les couches',
                        ),
                        value: _greyMode,
                        onChanged: (v) {
                          setState(() => _greyMode = v ?? true);
                          setDrawer(() {});
                          _savePrefs();
                        },
                      ),
                      const Divider(color: Colors.white24, height: 8),
                      for (final id in _fluxIds)
                        SwitchListTile(
                          secondary: Icon(_fluxInfo(id).$2),
                          title: Text(_fluxInfo(id).$1),
                          value: _fluxOn(id),
                          onChanged: (_) async {
                            await _toggleFlux(id, ctx);
                            setDrawer(() {});
                          },
                        ),
                    ],
                  ),
                ),
                const Divider(color: Colors.white24, height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _drawerButton(Icons.settings, 'Paramètres', () {
                        Navigator.pop(ctx);
                        _openSettings();
                      }),
                      _drawerButton(
                        _follow ? Icons.my_location : Icons.location_searching,
                        'Position',
                        () {
                          Navigator.pop(ctx);
                          _locate();
                        },
                      ),
                      _drawerButton(
                        _recorder.recording
                            ? Icons.stop
                            : Icons.fiber_manual_record,
                        _recorder.recording ? 'Arrêter' : 'Trace',
                        () async {
                          Navigator.pop(ctx);
                          await _toggleRecording();
                        },
                        color: _recorder.recording ? Colors.red : null,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _drawerButton(
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
  }) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color ?? spotYellow, size: 28),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: Colors.white),
          ),
        ],
      ),
    ),
  );

  ThemeData _darkTheme() => ThemeData(
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: spotYellow,
      brightness: Brightness.dark,
    ).copyWith(primary: spotYellow, onPrimary: Colors.black),
    scaffoldBackgroundColor: Colors.black,
  );

  // ------------------------------------------------------------ Paramètres

  /// Page noire des paramètres (appui long sur le point jaune). Le point
  /// reste à sa place et referme la page.
  void _openSettings() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
        pageBuilder: (ctx, _, _) => Theme(
          data: _darkTheme(),
          child: StatefulBuilder(builder: _settingsPage),
        ),
      ),
    );
  }

  Widget _settingsPage(BuildContext ctx, StateSetter setPage) {
    void upd(VoidCallback f) {
      setState(f);
      setPage(() {});
      _savePrefs();
    }

    final size = MediaQuery.sizeOf(ctx);
    final spot = spotLayout(size);
    final title = Theme.of(ctx).textTheme.titleSmall
        ?.copyWith(color: spotYellow, letterSpacing: 1.5);
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
      child: Text(t.toUpperCase(), style: title),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.only(bottom: size.height - spot.dot.top + 24),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: SpotSmall(),
                ),
                section('Mode'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<SpotMode>(
                    segments: const [
                      ButtonSegment(
                        value: SpotMode.neige,
                        icon: Icon(Icons.ac_unit),
                        label: Text('Neige'),
                      ),
                      ButtonSegment(
                        value: SpotMode.vent,
                        icon: Icon(Icons.air),
                        label: Text('Vent'),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (v) async {
                      await _setMode(v.first);
                      setPage(() {});
                    },
                  ),
                ),
                section('Carte'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<String>(
                    initialValue: _layer.id,
                    decoration: const InputDecoration(
                      labelText: 'Fond de carte',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final l in allBaseLayers)
                        DropdownMenuItem(value: l.id, child: Text(l.name)),
                    ],
                    onChanged: (id) => upd(
                      () =>
                          _layer = allBaseLayers.firstWhere((l) => l.id == id),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(Icons.download_for_offline_outlined),
                  title: const Text('Télécharger les cartes'),
                  subtitle: const Text(
                    'Pour la zone affichée, utilisables sans réseau',
                  ),
                  onTap: () {
                    final cam = _map.camera;
                    Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Theme(
                          data: _darkTheme(),
                          child: DownloadScreen(
                            bounds: cam.visibleBounds,
                            zoom: cam.zoom,
                            baseLayerId: _layer.id,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                SwitchListTile(
                  title: const Text('Chemins de randonnée (Suisse)'),
                  value: _hiking,
                  onChanged: (v) => upd(() => _hiking = v),
                ),
                section('Météo'),
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('Modèle météo'),
                  subtitle: Text(
                    '${selectedModel.value.name} · '
                    '${selectedModel.value.detail}',
                  ),
                  onTap: () async {
                    if (await showModelPicker(ctx)) _loadGrid();
                    setPage(() {});
                  },
                ),
                section('Traces GPS'),
                ListTile(
                  leading: const Icon(Icons.route),
                  title: const Text('Mes traces'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _openTracks();
                  },
                ),
                section('Comptes'),
                ListTile(
                  leading: const Icon(Icons.videocam_outlined),
                  title: const Text('Clé webcams (Windy)'),
                  subtitle: Text(
                    windyKey.value.isEmpty ? 'Non renseignée' : 'Renseignée',
                  ),
                  onTap: () async {
                    await showWindyKeyDialog(ctx);
                    setPage(() {});
                    if (_webcams) _loadWebcams();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.home_outlined),
                  title: const Text('Revenir à l\'accueil'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).maybePop();
                  },
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'Sources : ${_attribution()}',
                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                ),
              ],
            ),
          ),
          SpotDot(layout: spot, onTap: () => Navigator.pop(ctx)),
        ],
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

  // ---------------------------------------------------------------- Bandeau

  /// Bandeau du bas : une ligne par flux affiché, avec sa légende et la
  /// source ou le modèle utilisé.
  Widget _legendBand(BuildContext context, SpotLayout spot, Size size) {
    final rows = <Widget>[
      if (_wField != null) _gridRow(),
      if (_avalanche) _avalancheRow(),
      if (_slopes)
        _bandRow(
          title: 'Pentes > 30°',
          source: 'IGN · swisstopo',
          opacityId: 'slopes',
          onClose: () {
            setState(() => _slopes = false);
            _savePrefs();
          },
          child: const SlopeLegend(),
        ),
      if (_webcams)
        _bandRow(
          title: 'Webcams',
          source: 'Windy.com',
          busy: _webcamLoading,
          onClose: () => _setWebcams(false),
          child: Text(
            _webcamMsg ??
                '${_webcamList.length} webcams · touchez-en une pour l\'image',
            style: const TextStyle(fontSize: 12),
          ),
        ),
    ];
    // Le point jaune (logo) est intégré au bandeau, à droite : le bandeau
    // monte au moins jusqu'à lui et le contenu s'arrête avant.
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      elevation: 6,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: size.height - spot.dot.top + 12),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            10,
            4,
            size.width - spot.dot.left + 10,
            2 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const Divider(height: 6),
                rows[i],
              ],
              Text(
                _attribution(),
                style: const TextStyle(fontSize: 9, color: Colors.black54),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bandRow({
    required String title,
    required String source,
    required Widget child,
    VoidCallback? onClose,
    VoidCallback? onRefresh,
    bool busy = false,
    Widget? extra,
    String? opacityId,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: title,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(
                      text: '  ·  $source',
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 12.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (opacityId != null) _opacitySlider(opacityId),
            if (busy)
              const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else if (onRefresh != null)
              _bandIcon(Icons.refresh, 'Actualiser', onRefresh),
            if (onClose != null) _bandIcon(Icons.close, 'Masquer', onClose),
          ],
        ),
        ?extra,
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
      ],
    );
  }

  /// Curseur compact de transparence d'une couche.
  Widget _opacitySlider(String id) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.opacity, size: 15, color: Colors.black54),
      SizedBox(
        width: 74,
        height: 28,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: Colors.black87,
            inactiveTrackColor: Colors.black26,
            thumbColor: spotYellow,
          ),
          child: Slider(
            value: _op(id).clamp(0.1, 1.0),
            min: 0.1,
            max: 1,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onChanged: (v) => setState(() => _opacity[id] = v),
            onChangeEnd: (_) => _savePrefs(),
          ),
        ),
      ),
    ],
  );

  Widget _bandIcon(IconData i, String tip, VoidCallback onTap) => IconButton(
    tooltip: tip,
    visualDensity: VisualDensity.compact,
    iconSize: 18,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    icon: Icon(i),
    onPressed: onTap,
  );

  Widget _gridRow() {
    final g = _grid;
    final f = _wField!;
    final daily =
        f == WeatherField.sunshine ||
        f == WeatherField.freshSnow ||
        f == WeatherField.relativeSnow;
    final fmt = DateFormat(daily ? 'EEE d MMM' : 'EEE d · HH:mm', 'fr_FR');
    final model = switch (f) {
      WeatherField.snowDepth => g?.model.name ?? 'ICON-CH1 / ICON-D2',
      WeatherField.relativeSnow => 'ECMWF IFS / ERA5-Land (10 ans)',
      WeatherField.sunshine ||
      WeatherField.freshSnow => 'Open-Meteo (meilleur modèle)',
      _ => selectedModel.value.name,
    };
    final when = g != null && g.times.isNotEmpty
        ? ' · ${fmt.format(g.times[_gridHour])}'
        : '';
    return _bandRow(
      title: '${_fluxInfo(f.name).$1}$when',
      source: model,
      busy: _gridLoading,
      onRefresh: _loadGrid,
      opacityId: f.name,
      onClose: () => _setField(null),
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_gridHint != null)
            Row(
              children: [
                const Icon(Icons.zoom_in, size: 16),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(_gridHint!, style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          if (_gridError != null)
            Text(
              _gridError!,
              style: TextStyle(color: Colors.red.shade700, fontSize: 12),
            ),
          if (g != null && g.times.length > 1)
            SizedBox(
              height: 30,
              child: Slider(
                value: _gridHour.toDouble(),
                min: 0,
                max: (g.times.length - 1).toDouble(),
                divisions: g.times.length - 1,
                label: fmt.format(g.times[_gridHour]),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onChanged: (v) => _setHour(v.round()),
                onChangeStart: (_) {
                  _scrubHide?.cancel();
                  setState(() => _scrubbing = true);
                },
                onChangeEnd: (_) {
                  _scrubHide?.cancel();
                  _scrubHide = Timer(const Duration(milliseconds: 1500), () {
                    if (mounted) setState(() => _scrubbing = false);
                  });
                },
              ),
            ),
          if (g != null && g.times.length > 1)
            TimeTicks(times: g.times, daily: daily, current: _gridHour),
        ],
      ),
      child: WeatherLegend(field: f),
    );
  }

  Widget _avalancheRow() {
    final a = _ava;
    final fmt = DateFormat('EEE d', 'fr_FR');
    return _bandRow(
      title: 'Risque d\'avalanche',
      source: 'EAWS · services officiels',
      opacityId: 'avalanche',
      busy: _avaLoading,
      onRefresh: _loadAvalanche,
      onClose: () => _setAvalanche(false),
      extra: _avaError != null
          ? Text(
              _avaError!,
              style: TextStyle(color: Colors.red.shade700, fontSize: 12),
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
                  selected: _avaDay == i,
                  onSelected: (_) => setState(() => _avaDay = i),
                ),
              ),
        ],
      ),
    );
  }

  String _attribution() {
    final parts = <String>[_layer.attribution];
    if ((_hiking || _slopes) && !_layer.attribution.contains('swisstopo')) {
      parts.add('© swisstopo');
    }
    if (_slopes && !_layer.attribution.contains('IGN')) parts.add('© IGN');
    if (_wField != null) parts.add('Météo : Open-Meteo.com');
    if (_avalanche) parts.add('Avalanches : EAWS');
    if (_webcams) parts.add('Webcams : Windy.com');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final pos = _recorder.lastPosition;
    final stats = TrackStats(_recorder.points);
    final zoom = _safeZoom();
    final size = MediaQuery.sizeOf(context);
    final spot = spotLayout(size);
    return Scaffold(
      key: _scaffoldKey,
      endDrawer: _drawer(context),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: const LatLng(46.5, 7.0),
              initialZoom: 8,
              maxZoom: 19,
              onTap: (_, p) => _onTap(p),
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _follow) setState(() => _follow = false);
              },
              onMapEvent: (e) {
                if (e is MapEventMoveEnd ||
                    e is MapEventFlingAnimationEnd ||
                    e is MapEventDoubleTapZoomEnd ||
                    e is MapEventScrollWheelZoom ||
                    e is MapEventRotateEnd) {
                  _onMoved();
                }
              },
            ),
            children: [
              ColorFiltered(
                colorFilter: _greyMode && _anyLayer
                    ? _greyFilter
                    : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                child: TileLayer(
                  key: ValueKey(_layer.id),
                  tileProvider: OfflineTileProvider(_layer.id),
                  urlTemplate: _layer.urlTemplate,
                  maxNativeZoom: _layer.maxNativeZoom,
                  userAgentPackageName: _ua,
                ),
              ),
              if (_hiking)
                TileLayer(
                  urlTemplate: swissHikingOverlay,
                  maxNativeZoom: 18,
                  userAgentPackageName: _ua,
                ),
              if (_avalanche) ..._avalancheLayers(),
              // Nébulosité : la carte s'assombrit pour que les nuages
              // ressortent.
              if (_wField == WeatherField.cloudCover)
                const IgnorePointer(
                  child: SizedBox.expand(
                    child: ColoredBox(color: Color(0x80101820)),
                  ),
                ),
              if (_grid != null)
                ...weatherMapLayers(
                  _grid!,
                  _gridHour,
                  // En maille fine, les valeurs ne s'écrivent qu'en zoomant.
                  image: _gridImg,
                  // Couches lissées : valeurs écrites seulement pour la
                  // température, et la neige en zoomant beaucoup.
                  labels:
                      _grid!.field == WeatherField.temperature ||
                      (_grid!.field == WeatherField.snowDepth && zoom >= 14),
                  opacity: _op(_grid!.field.name),
                ),
              // Pentes au-dessus des couleurs, en transparence réglable.
              if (_slopes) ...[
                Opacity(
                  opacity: _op('slopes'),
                  child: TileLayer(
                    tileProvider: OfflineTileProvider('slopes_ign'),
                    urlTemplate: ignSlopesOverlay,
                    maxNativeZoom: 16,
                    userAgentPackageName: _ua,
                  ),
                ),
                Opacity(
                  opacity: _op('slopes'),
                  child: TileLayer(
                    tileProvider: OfflineTileProvider('slopes_ch'),
                    urlTemplate: swissSlopesOverlay,
                    maxNativeZoom: 17,
                    userAgentPackageName: _ua,
                  ),
                ),
              ],
              // Noms des villes et routes en noir par-dessus les couleurs.
              if (_greyMode && (_wField != null || _avalanche))
                IgnorePointer(
                  child: ColorFiltered(
                    colorFilter: _labelsFilter,
                    child: TileLayer(
                      key: ValueKey('labels_${_layer.id}'),
                      tileProvider: OfflineTileProvider(_layer.id),
                      urlTemplate: _layer.urlTemplate,
                      maxNativeZoom: _layer.maxNativeZoom,
                      userAgentPackageName: _ua,
                    ),
                  ),
                ),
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
              if (_webcams)
                MarkerLayer(
                  markers: [
                    for (final w in _webcamList)
                      Marker(
                        point: w.position,
                        width: 34,
                        height: 34,
                        child: GestureDetector(
                          onTap: () => _showWebcam(w),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.indigo,
                                width: 2,
                              ),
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
          // En haut : message des webcams, trace affichée.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (_shownTrack != null)
                    InputChip(
                      avatar: const Icon(Icons.route, size: 18),
                      label: const Text('Trace affichée'),
                      onDeleted: () => setState(() => _shownTrack = null),
                    ),
                  if (_webcams && windyKey.value.isEmpty)
                    ActionChip(
                      avatar: const Icon(Icons.videocam, size: 18),
                      label: const Text('Clé Windy à saisir'),
                      onPressed: () async {
                        await showWindyKeyDialog(context);
                        _loadWebcams();
                      },
                    ),
                ],
              ),
            ),
          ),
          // Date et heure des données pendant qu'on fait glisser le temps.
          if (_scrubbing && _grid != null && _grid!.times.isNotEmpty)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Center(child: _timeBanner(_grid!)),
                ),
              ),
            ),
          // Bandeau des légendes, à gauche du point jaune.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _legendBand(context, spot, size),
          ),
          SpotDot(
            layout: spot,
            outlined: true,
            pulses: 3,
            onTap: () => _scaffoldKey.currentState?.openEndDrawer(),
            onLongPress: _openSettings,
          ),
          if (_recorder.recording)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 52),
                  child: Center(
                    child: Card(
                      color: _recorder.paused
                          ? Colors.orange.shade100
                          : Colors.red.shade50,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 2,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${_recorder.paused ? '⏸' : '⏺'}  '
                              '${(stats.distanceMeters / 1000).toStringAsFixed(2)} km · '
                              '${_fmtDuration(DateTime.now().difference(_recorder.startedAt!))} · '
                              '+${stats.ascent.round()} m',
                            ),
                            _bandIcon(
                              _recorder.paused ? Icons.play_arrow : Icons.pause,
                              _recorder.paused ? 'Reprendre' : 'Pause',
                              _recorder.togglePause,
                            ),
                            _bandIcon(Icons.stop, 'Arrêter', _toggleRecording),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Rectangle noir avec la date et l'heure des données affichées.
  Widget _timeBanner(WeatherGrid g) {
    final f = g.field;
    final daily =
        f == WeatherField.sunshine ||
        f == WeatherField.freshSnow ||
        f == WeatherField.relativeSnow;
    final t = g.times[_gridHour.clamp(0, g.times.length - 1)];
    final text = DateFormat(
      daily ? 'EEEE d MMMM' : 'EEEE d MMMM · HH:mm',
      'fr_FR',
    ).format(t);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: spotYellow, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(
          text[0].toUpperCase() + text.substring(1),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  /// Gris clair, contraste adouci : le relief reste lisible sous les
  /// couleurs des couches.
  static const _greyFilter = ColorFilter.matrix(<double>[
    0.17, 0.33, 0.06, 0, 85, //
    0.17, 0.33, 0.06, 0, 85,
    0.17, 0.33, 0.06, 0, 85,
    0, 0, 0, 1, 0,
  ]);

  /// Ne garde du fond que ses traits sombres (noms, routes), en noir
  /// opaque ; le reste devient transparent. Posé au-dessus des couches pour
  /// que les noms restent lisibles. Le facteur sur l'alpha garde
  /// transparents les morceaux de carte pas encore chargés.
  static const _labelsFilter = ColorFilter.matrix(<double>[
    0, 0, 0, 0, 0, //
    0, 0, 0, 0, 0,
    0, 0, 0, 0, 0,
    -1.695, -3.327, -0.646, 2, 0,
  ]);

  double _safeZoom() {
    try {
      return _map.camera.zoom;
    } catch (_) {
      return 8;
    }
  }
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

String _fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Utilisé par l'écran des traces.
String formatDuration(Duration d) => _fmtDuration(d);
