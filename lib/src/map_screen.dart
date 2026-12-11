import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'home_screen.dart' show showWindyKeyDialog;
import 'layers.dart';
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
  final _recorder = TrackRecorder();
  BaseLayer _layer = allBaseLayers.first;
  bool _hiking = false;
  bool _slopes = false;
  double _slopeOpacity = 0.5;

  // Couche colorée (météo, neige fine, ensoleillement).
  WeatherField? _wField;
  WeatherGrid? _grid;
  int _gridHour = 0;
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

  /// Couches colorées proposées dans chaque mode.
  List<WeatherField> get _fields => _neige
      ? const [
          WeatherField.snowDepth,
          WeatherField.sunshine,
          WeatherField.temperature,
          WeatherField.precipitation,
          WeatherField.cloudCover,
        ]
      : const [
          WeatherField.wind,
          WeatherField.temperature,
          WeatherField.precipitation,
          WeatherField.cloudCover,
          WeatherField.sunshine,
        ];

  String _fieldLabel(WeatherField f) => switch (f) {
    WeatherField.snowDepth => 'Hauteur de neige (maille ~1 km)',
    WeatherField.sunshine => 'Ensoleillement journalier (%)',
    _ => f.label,
  };

  @override
  void initState() {
    super.initState();
    _recorder.addListener(_onRecorder);
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    final id = p.getString('layer');
    _mode = SpotMode.values.firstWhere(
      (m) => m.name == p.getString('mode'),
      orElse: () => SpotMode.neige,
    );
    final fieldName = p.getString('field_$_m') ?? (_neige ? '' : 'wind');
    setState(() {
      _layer = allBaseLayers.firstWhere(
        (l) => l.id == id,
        orElse: () => allBaseLayers.first,
      );
      _hiking = p.getBool('hiking') ?? false;
      _slopes = p.getBool('slopes_$_m') ?? _neige;
      _slopeOpacity = p.getDouble('slopeOpacity') ?? 0.5;
      _webcams = _neige && (p.getBool('webcams') ?? false);
      _avalanche = _neige && (p.getBool('avalanche') ?? false);
    });
    final f = WeatherField.values.where((f) => f.name == fieldName);
    // Attend que la carte ait sa taille pour connaître la zone visible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (f.isNotEmpty && _fields.contains(f.first)) _setField(f.first);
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
    await p.setBool('slopes_$_m', _slopes);
    await p.setDouble('slopeOpacity', _slopeOpacity);
    await p.setString('field_$_m', _wField?.name ?? '');
    if (_neige) {
      await p.setBool('webcams', _webcams);
      await p.setBool('avalanche', _avalanche);
    }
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
      if (_wField == WeatherField.snowDepth) _loadGrid();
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => WeatherSheet(point: point),
    ).whenComplete(() {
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
        WeatherField.sunshine => await fetchSunshineGrid(
          southWest: b.southWest,
          northEast: b.northEast,
        ),
        _ => await fetchWeatherGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          field: f,
        ),
      };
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

  void _setField(WeatherField? f) {
    setState(() {
      _wField = f;
      _grid = null;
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
                'Bulletins officiels de Météo-France (BRA) et du SLF, via '
                'EAWS. Lisez le bulletin complet avant toute sortie.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showWeather(p);
                  },
                  icon: const Icon(Icons.wb_sunny_outlined),
                  label: const Text('Météo à cet endroit'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
                    holePointsList: rings.length > 1
                        ? rings.sublist(1)
                        : null,
                    color: col.withValues(alpha: 0.4),
                    borderColor: Colors.black38,
                    borderStrokeWidth: 0.8,
                  ),
        ],
      ),
    ];
  }

  // ----------------------------------------------------------- Choix couches

  /// Page noire des options : mode, fonds de carte, flux, réglages, traces.
  /// Le point jaune reste à sa place et referme la page.
  void _openOptions() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 250),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
        pageBuilder: (ctx, _, _) => Theme(
          data: ThemeData(
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
              seedColor: spotYellow,
              brightness: Brightness.dark,
            ).copyWith(primary: spotYellow, onPrimary: Colors.black),
            scaffoldBackgroundColor: Colors.black,
          ),
          child: StatefulBuilder(builder: _optionsPage),
        ),
      ),
    );
  }

  Widget _optionsPage(BuildContext ctx, StateSetter setPage) {
    void upd(VoidCallback f) {
      setState(f);
      setPage(() {});
      _savePrefs();
    }

    final size = MediaQuery.sizeOf(ctx);
    final spot = spotLayout(size);
    final title = Theme.of(ctx).textTheme.titleSmall?.copyWith(
      color: spotYellow,
      letterSpacing: 1.5,
    );
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(t.toUpperCase(), style: title),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.only(
                bottom: size.height - spot.dot.top + 24,
              ),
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
                section('Fond de carte'),
                RadioGroup<String>(
                  groupValue: _layer.id,
                  onChanged: (id) => upd(
                    () => _layer = allBaseLayers.firstWhere((l) => l.id == id),
                  ),
                  child: Column(
                    children: [
                      for (final l in allBaseLayers)
                        RadioListTile<String>(
                          dense: true,
                          value: l.id,
                          title: Text(l.name),
                        ),
                    ],
                  ),
                ),
                section('Surcouches'),
                SwitchListTile(
                  title: const Text('Chemins de randonnée (Suisse)'),
                  value: _hiking,
                  onChanged: (v) => upd(() => _hiking = v),
                ),
                SwitchListTile(
                  title: const Text('Pentes > 30°'),
                  subtitle: const Text('IGN (montagnes françaises) et swisstopo'),
                  value: _slopes,
                  onChanged: (v) => upd(() => _slopes = v),
                ),
                if (_slopes)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text('Opacité des pentes'),
                            Expanded(
                              child: Slider(
                                value: _slopeOpacity,
                                min: 0.15,
                                max: 1,
                                divisions: 17,
                                label: '${(_slopeOpacity * 100).round()} %',
                                onChanged: (v) {
                                  setState(() => _slopeOpacity = v);
                                  setPage(() {});
                                },
                                onChangeEnd: (_) => _savePrefs(),
                              ),
                            ),
                          ],
                        ),
                        const SlopeLegend(),
                      ],
                    ),
                  ),
                if (_neige) ...[
                  SwitchListTile(
                    title: const Text('Risque d\'avalanche'),
                    subtitle: const Text(
                      'Bulletins Météo-France et SLF · touchez un massif',
                    ),
                    value: _avalanche,
                    onChanged: (v) {
                      _setAvalanche(v);
                      setPage(() {});
                    },
                  ),
                  SwitchListTile(
                    title: const Text('Webcams (France, Suisse)'),
                    subtitle: Text(
                      windyKey.value.isEmpty
                          ? 'Nécessite une clé Windy gratuite'
                          : 'Touchez une webcam pour voir l\'image',
                    ),
                    value: _webcams,
                    onChanged: (v) async {
                      if (v && windyKey.value.isEmpty) {
                        await showWindyKeyDialog(ctx);
                      }
                      _setWebcams(v);
                      setPage(() {});
                    },
                  ),
                ],
                section('Couche colorée'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ModelChip(
                      onChanged: () {
                        setPage(() {});
                        _loadGrid();
                      },
                    ),
                  ),
                ),
                RadioGroup<String>(
                  groupValue: _wField?.name ?? 'none',
                  onChanged: (v) {
                    _setField(
                      v == 'none' ? null : WeatherField.values.byName(v!),
                    );
                    setPage(() {});
                  },
                  child: Column(
                    children: [
                      const RadioListTile<String>(
                        dense: true,
                        value: 'none',
                        title: Text('Aucune'),
                      ),
                      for (final f in _fields)
                        RadioListTile<String>(
                          dense: true,
                          value: f.name,
                          title: Text(_fieldLabel(f)),
                        ),
                    ],
                  ),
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
                if (_shownTrack != null)
                  ListTile(
                    leading: const Icon(Icons.visibility_off),
                    title: const Text('Masquer la trace affichée'),
                    onTap: () => upd(() => _shownTrack = null),
                  ),
                section('Réglages'),
                ListTile(
                  leading: const Icon(Icons.videocam),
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
          SpotDot(
            layout: spot,
            tooltip: 'Revenir à la carte',
            onTap: () => Navigator.pop(ctx),
          ),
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

  // ----------------------------------------------------------------- Panneaux

  double _panelWidth(BuildContext context) =>
      math.min(460, MediaQuery.sizeOf(context).width - 90);

  Widget _weatherPanel(BuildContext context) {
    final g = _grid;
    final f = _wField!;
    final daily = f == WeatherField.sunshine;
    final fmt = DateFormat(daily ? 'EEE d MMM' : 'EEE d · HH:mm', 'fr_FR');
    final modelName = switch (f) {
      WeatherField.snowDepth => fineSnowModel.name,
      WeatherField.sunshine => sunshineModel.name,
      _ => selectedModel.value.name,
    };
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _panelWidth(context)),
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
                      '${f.label} · $modelName'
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
                    tooltip: 'Masquer la couche',
                    icon: const Icon(Icons.close),
                    onPressed: () => _setField(null),
                  ),
                ],
              ),
              if (_gridHint != null)
                Row(
                  children: [
                    const Icon(Icons.zoom_in, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text(_gridHint!)),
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

  Widget _avalanchePanel(BuildContext context) {
    final a = _ava;
    final fmt = DateFormat('EEE d', 'fr_FR');
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _panelWidth(context)),
      child: Card(
        elevation: 4,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Risque d\'avalanche',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  if (_avaLoading)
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
                      tooltip: 'Actualiser',
                      icon: const Icon(Icons.refresh),
                      onPressed: _loadAvalanche,
                    ),
                  IconButton(
                    tooltip: 'Masquer',
                    icon: const Icon(Icons.close),
                    onPressed: () => _setAvalanche(false),
                  ),
                ],
              ),
              if (_avaError != null)
                Text(
                  _avaError!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              if (a != null && a.days.length > 1)
                Wrap(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < a.days.length; i++)
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(fmt.format(a.days[i].date)),
                        selected: _avaDay == i,
                        onSelected: (_) => setState(() => _avaDay = i),
                      ),
                  ],
                )
              else if (a != null)
                Text(
                  'Bulletin du ${fmt.format(a.days.first.date)}',
                  style: const TextStyle(fontSize: 12),
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final e in avalancheColors.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      color: e.value,
                      child: Text(
                        '${e.key}',
                        style: TextStyle(
                          fontSize: 11,
                          color: e.key >= 4 ? Colors.white : Colors.black,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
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
              TileLayer(
                key: ValueKey(_layer.id),
                urlTemplate: _layer.urlTemplate,
                maxNativeZoom: _layer.maxNativeZoom,
                userAgentPackageName: _ua,
              ),
              if (_hiking)
                TileLayer(
                  urlTemplate: swissHikingOverlay,
                  maxNativeZoom: 18,
                  userAgentPackageName: _ua,
                ),
              if (_avalanche) ..._avalancheLayers(),
              if (_grid != null)
                ...weatherMapLayers(
                  _grid!,
                  _gridHour,
                  // En maille fine, les valeurs ne s'écrivent qu'en zoomant.
                  labels: _grid!.field != WeatherField.snowDepth || zoom >= 14,
                  alpha: _grid!.field == WeatherField.snowDepth ? 0.55 : 0.45,
                ),
              // Pentes au-dessus des couleurs, en transparence réglable.
              if (_slopes) ...[
                Opacity(
                  opacity: _slopeOpacity,
                  child: TileLayer(
                    urlTemplate: ignSlopesOverlay,
                    maxNativeZoom: 16,
                    userAgentPackageName: _ua,
                  ),
                ),
                Opacity(
                  opacity: _slopeOpacity,
                  child: TileLayer(
                    urlTemplate: swissSlopesOverlay,
                    maxNativeZoom: 17,
                    userAgentPackageName: _ua,
                  ),
                ),
              ],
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
          // Attribution obligatoire des fournisseurs de données.
          Positioned(
            left: 4,
            right: size.width - spot.dot.left + 8,
            bottom: 4,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                color: Colors.white70,
                child: Text(
                  _attribution(),
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
          ),
          // En haut : messages des webcams, trace affichée.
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
                  if (_webcams && (_webcamMsg != null || _webcamLoading))
                    ActionChip(
                      avatar: _webcamLoading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.videocam, size: 18),
                      label: Text(_webcamMsg ?? 'Webcams…'),
                      onPressed: () async {
                        if (windyKey.value.isEmpty) {
                          await showWindyKeyDialog(context);
                        }
                        _loadWebcams();
                      },
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 8,
            bottom: 36,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_avalanche) _avalanchePanel(context),
                if (_wField != null) _weatherPanel(context),
              ],
            ),
          ),
          // Boutons GPS, au-dessus du point jaune.
          Positioned(
            right: math.max(8, size.width - spot.dot.right),
            bottom: size.height - spot.dot.top + 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'locate',
                  tooltip: 'Ma position',
                  onPressed: _locate,
                  child: Icon(
                    _follow ? Icons.my_location : Icons.location_searching,
                  ),
                ),
                const SizedBox(height: 12),
                if (_recorder.recording) ...[
                  FloatingActionButton.small(
                    heroTag: 'pause',
                    tooltip: _recorder.paused ? 'Reprendre' : 'Pause',
                    onPressed: _recorder.togglePause,
                    child: Icon(
                      _recorder.paused ? Icons.play_arrow : Icons.pause,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                FloatingActionButton.small(
                  heroTag: 'rec',
                  tooltip: _recorder.recording
                      ? 'Arrêter l\'enregistrement'
                      : 'Enregistrer une trace',
                  backgroundColor: _recorder.recording ? Colors.red : null,
                  foregroundColor: _recorder.recording ? Colors.white : null,
                  onPressed: _toggleRecording,
                  child: Icon(
                    _recorder.recording
                        ? Icons.stop
                        : Icons.fiber_manual_record,
                  ),
                ),
              ],
            ),
          ),
          SpotDot(
            layout: spot,
            outlined: true,
            tooltip: 'Couches et options',
            onTap: _openOptions,
          ),
          if (_recorder.recording)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 48),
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
    );
  }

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
