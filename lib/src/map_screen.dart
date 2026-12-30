import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart' show Position;
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_only.dart';
import 'avalanche_sheet.dart';
import 'contact.dart';
import 'info_button.dart';
import 'ma_sortie.dart';
import 'ma_sortie_pick.dart';
import 'ma_sortie_net.dart' show forecastSummary;
import 'ma_sortie_ui.dart';
import 'track_backup.dart';
import 'spot_cloud.dart';

import 'geocoding.dart';
import 'gpx.dart';
import 'home_animations.dart';
import 'home_screen.dart' show showWindyKeyDialog;
import 'italy_slopes.dart';
import 'layers.dart';
import 'legal.dart';
import 'faces3d.dart';
import 'meteo3d.dart';
import 'map_download.dart';
import 'modes_logo.dart';
import 'offline.dart';
import 'om_cache.dart';
import 'hut_sheet.dart';
import 'huts.dart';
import 'install_spot.dart';
import 'outings.dart';
import 'place_actions.dart';
import 'radar.dart';
import 'radar_motion.dart';
import 'permissions.dart';
import 'satellite_snow.dart';
import 'settings.dart';
import 'share_spot.dart';
import 'skitour.dart';
import 'slf_stations.dart';
import 'snow.dart';
import 'snow_info.dart';
import 'snow_maps.dart';
import 'sources_page.dart';
import 'spot_brand.dart';
import 'spot_server.dart';
import 'tracking.dart';
import 'tuto_page.dart';
import 'updates.dart';
import 'usage_ping.dart';
import 'weather.dart';
import 'weather_layers.dart';
import 'weather_sheet.dart';
import 'webcam_view.dart';
import 'wind_stations.dart';
import 'v3.dart';
import 'wind_stations_ui.dart';

const _ua = 'ch.francois.carto_meteo_gps';

/// Couleurs officielles de l'échelle européenne du risque d'avalanche.
const avalancheColors = avalancheLevelColors;

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Grand écran (ordinateur, tablette couchée) : le volet devient un panneau
  /// à droite de la carte, qui peut rester ouvert. Le point jaune l'ouvre et
  /// le ferme.
  static const _wideMinWidth = 900.0;
  static const _panelWidth = 320.0;
  bool _panelOpen = true;
  bool _isWide(Size s) => s.width >= _wideMinWidth;

  /// Nombre d'activations de chaque flux, pour classer le volet.
  Map<String, int> _usage = {};
  final _recorder = TrackRecorder();
  final _italySlopes = ItalySlopeTileProvider();
  final _satelliteSnow = SatelliteSnowTileProvider();
  final _snowMaps = SnowMaps();

  // Gardés d'une construction à l'autre : sinon la couche repart de zéro et
  // oublie les tuiles à charger.
  late final _snowTiles = {
    for (final k in SnowMapKind.values)
      k: SnowMapTileProvider(
        _snowMaps,
        k,
        day: k == SnowMapKind.fresh ? () => _gridHour : null,
      ),
  };
  SnowView _snowView = SnowView.satellite;

  final _afterMove = TileUpdateTransformers.debounce(
    const Duration(milliseconds: 400),
  );
  BaseLayer _layer = _defaultLayer;
  static final _defaultLayer = allBaseLayers.firstWhere(
    (l) => l.id == 'opentopomap',
  );

  /// Surcouches activées (chemins, remontées, ski de rando…), affichées
  /// sur le fond auquel elles appartiennent.
  Set<String> _overlayIds = {};
  bool _slopes = false;

  /// Mode gris : le fond de carte passe en gris quand une couche est
  /// affichée, pour mieux lire les couleurs.
  bool _greyMode = true;

  /// Fond utilisé quand une couche est affichée ('same' = le fond choisi).
  /// Plan IGN par défaut.
  String _layerBaseId = 'ign_plan';

  /// Fonds proposés dans le menu du volet (réglages des cartes).
  Set<String> _shownLayerIds = {for (final l in allBaseLayers) l.id};

  /// Stations de neige SLF sur la couche « Hauteur de neige ».
  // Version web : l'API des stations SLF refuse les appels depuis un site.
  bool _slfOn = slfAvailable;
  List<SlfStation> _slf = const [];

  /// Modèle de l'ensoleillement et de la neige fraîche.
  WeatherModel _dailyModel = weatherModels.first;

  /// Fond réellement affiché.
  BaseLayer get _viewLayer {
    if (!_anyLayer || _layerBaseId == 'same') return _layer;
    return allBaseLayers.firstWhere(
      (l) => l.id == _layerBaseId,
      orElse: () => _layer,
    );
  }

  List<BaseLayer> get _shownLayers => [
    for (final l in allBaseLayers)
      if (_shownLayerIds.contains(l.id) || l.id == _layer.id) l,
  ];

  /// Transparence de chaque couche, réglable dans le bandeau du bas.
  final Map<String, double> _opacity = {};
  double _op(String id) => _opacity[id] ?? _defaultOpacity(id);
  static double _defaultOpacity(String id) => switch (id) {
    'slopes' => 0.5,
    'avalanche' => 0.45,
    'cloudCover' => 1.0,
    'snowDepth' || 'freshSnow' => 0.7,
    'wind' => 0.65,
    'pressure' => 0.35,
    'thunder' => 0.6,
    _ => 0.55,
  };

  // Couche colorée (météo, neige fine, ensoleillement).
  WeatherField? _wField;
  WeatherGrid? _grid;
  ui.Image? _gridImg;

  /// Cran du curseur du temps : heure de la grille, ou rang dans [_steps].
  int _gridHour = 0;

  /// Précipitations : images radar, radar prolongé, puis prévision (vide si le
  /// radar n'est pas affiché).
  List<PrecipStep> _steps = const [];
  Timer? _radarTimer;

  /// Vrai tant que l'utilisateur n'a pas choisi d'heure : la carte suit la
  /// dernière image radar.
  bool _radarLive = true;

  /// Crans du curseur du temps.
  List<DateTime> get _times => _wField == WeatherField.freshSnow
      ? _snowMaps.fresh?.days ?? const []
      : _steps.isEmpty
      ? _grid?.times ?? const []
      : [for (final s in _steps) s.time];

  /// Grille et heure affichées sur la carte.
  (WeatherGrid, int)? get _shownGrid {
    final g = _grid;
    if (g == null) return null;
    if (_steps.isEmpty) return (g, _gridHour);
    final s = _steps[_gridHour.clamp(0, _steps.length - 1)];
    return (s.grid, s.hour);
  }

  PrecipStep? get _shownStep =>
      _steps.isEmpty ? null : _steps[_gridHour.clamp(0, _steps.length - 1)];

  /// Image radar affichée, mesurée ou prolongée.
  bool get _radarShown => _shownStep != null && !_shownStep!.forecast;

  /// Vrai pendant qu'on fait glisser le curseur du temps : la date des
  /// données s'affiche en haut de l'écran.
  bool _scrubbing = false;
  Timer? _scrubHide;
  bool _gridLoading = false;
  String? _gridError;

  // Mode Neige.
  bool _webcams = false;
  List<Webcam> _webcamList = const [];
  String? _webcamMsg;
  bool _webcamLoading = false;

  // Mode Vent : balises en direct.
  bool _balises = false;
  final _windLoader = WindStationsLoader();
  List<WindStation> _windStations = const [];
  String? _balisesMsg;
  bool _balisesLoading = false;
  int _balisesReq = 0;
  Timer? _balisesTimer;

  bool _avalanche = false;
  AvalancheData? _ava;

  // Sorties de ski de rando (Camptocamp et sites partenaires).
  bool _outings = false;
  List<Outing> _outingList = const [];
  String? _outingMsg;
  bool _outingLoading = false;
  int _outingReq = 0;

  // Refuges, cabanes, abris et bivouacs (refuges.info et Camptocamp).
  bool _huts = false;
  List<Hut> _hutList = const [];
  String? _hutMsg;
  bool _hutLoading = false;
  int _hutReq = 0;

  /// Zone dont tous les refuges sont déjà chargés.
  LatLngBounds? _hutArea;

  /// Cette zone a-t-elle été chargée avec ses points d'eau ?
  bool _hutWater = false;

  /// Points d'eau : à partir de ce zoom, sinon la carte est illisible.
  static const _waterZoom = 11.0;

  // Sorties publiées par les utilisateurs de Spot (7 jours).
  bool _spotOutings = false;
  List<PublishedSortie> _spotList = const [];
  String? _spotMsg;
  bool _spotLoading = false;

  // Ma sortie en cours : partage de position, prévision du départ.
  LiveShare? _live;
  bool _wantForecast = false;

  /// Spot passe en arrière-plan : la trace en cours est écrite tout de suite.
  late final AppLifecycleListener _life;
  bool _reminded = false;

  /// Parties des paramètres ouvertes (les autres ne montrent que leur titre).
  final Set<String> _openSettingsParts = {};
  int _avaDay = 0;
  bool _avaLoading = false;
  String? _avaError;

  LatLng? _weatherPoint;

  /// Ville cherchée avec la loupe : point bleu, météogramme au toucher.
  Place? _place;

  /// Icônes météogramme et 3D sous le lieu choisi : 10 secondes.
  bool _placeActions = false;
  Timer? _placeActionsHide;
  List<TrackPoint>? _shownTrack;
  bool _follow = false;
  Timer? _clock;
  Timer? _moveDebounce;

  SpotMode _mode = SpotMode.neige;
  bool get _neige => _mode == SpotMode.neige;
  bool get _vent => _mode == SpotMode.vent;

  /// Bouton « Ma sortie » ou « Trace » : en Spot Neige seulement. Commencé là,
  /// un enregistrement garde son bouton d'arrêt dans les autres modes.
  bool get _showRecord => _neige || _recorder.recording;
  String get _m => _mode.name;

  @override
  void initState() {
    super.initState();
    leftHanded.addListener(_onHand);
    shownSorties.addListener(_onShownSorties);
    _recorder.explain = (kind) async =>
        mounted && await explainLocation(context, kind);
    _recorder.addListener(_onRecorder);
    mapDownload.addListener(_onMapDownload);
    _recorder.onPoint = _onRecordedPoint;
    _life = AppLifecycleListener(
      onHide: _recorder.flush,
      onPause: _recorder.flush,
      onDetach: _recorder.flush,
      onResume: () {
        _reviewSatellite();
        if (_dailySnowOn) _loadSnowMap();
      },
    );
    satelliteStatus.addListener(_reviewSatellite);
    _loadPrefs();
    if (kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkInterrupted());
    } else {
      _loadSorties();
    }
  }

  /// Au lancement : Spot avait été fermé pendant une trace ou une sortie.
  /// Proposer de la reprendre ou de la terminer, rien n'est perdu.
  Future<void> _checkInterrupted() async {
    final r = await TrackRecorder.interrupted();
    if (r == null || !mounted || _recorder.recording) return;
    final when = r.lastTime;
    final quoi = r.sortie ? 'Ta sortie' : 'Ta trace';
    final resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => recThemed(
        AlertDialog(
          title: RecTitle(
            r.sortie ? 'Sortie interrompue' : 'Trace interrompue',
            size: 20,
          ),
          content: Text(
            '$quoi n\'est pas perdue : Spot a été fermé pendant '
            'l\'enregistrement${when != null ? ' (dernier point à ${DateFormat('HH:mm').format(when)})' : ''}. '
            '${r.points.length} points sont gardés.\n\n'
            'Reprendre l\'enregistrement, ou terminer avec ce qui est déjà '
            'enregistré ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Terminer'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Reprendre'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || resume == null) return;
    if (!await _recorder.restore(r, listen: resume)) return;
    if (!mounted) return;
    if (resume) {
      _wantForecast = r.sortie && _recorder.meteoPrevue.isEmpty;
      setState(() => _follow = true);
      if (r.sortie) await _askContinueShare();
    } else if (r.sortie) {
      await _endSortie();
    } else {
      await _toggleRecording();
    }
  }

  /// Réglages et liste de « Ma sortie », puis rappel d'une sortie à compléter.
  Future<void> _loadSorties() async {
    await SortieSettings.load();
    await SortieStore.instance.load();
    await _restoreShownSorties();
    if (mounted) setState(() {});
    _remindSortie();
  }

  static const _kShown = 'sortiesSurLaCarte';
  bool _shownRestored = false;

  /// Les sorties affichées sur la carte le restent après une fermeture ou une
  /// mise à jour de Spot.
  Future<void> _restoreShownSorties() async {
    try {
      final p = await SharedPreferences.getInstance();
      final ids = (p.getStringList(_kShown) ?? const []).toSet();
      final add = <String, List<TrackPoint>>{};
      for (final s in SortieStore.instance.of(Sortie.modeNeige)) {
        if (!ids.contains(s.id)) continue;
        final pts = await sortieTrack(s);
        final shown = pts.isNotEmpty
            ? pts
            : s.sommet != null
            ? [TrackPoint(s.sommet!, s.date)]
            : const <TrackPoint>[];
        if (shown.isNotEmpty) add[s.id] = shown;
      }
      if (add.isNotEmpty) shownSorties.value = {...add, ...shownSorties.value};
    } catch (_) {}
    _shownRestored = true;
  }

  /// Pendant 24 h, à l'ouverture de Spot, rappelle qu'une sortie attend ses
  /// informations. L'utilisateur peut aussi abandonner (« Ne plus me rappeler »).
  Future<void> _remindSortie() async {
    await _checkInterrupted();
    // Les sorties sont en Spot Neige : pas de rappel dans les autres modes.
    if (await loadSpotMode() != SpotMode.neige) return;
    final s = SortieStore.instance.waitingForInfo(Sortie.modeNeige);
    if (s == null || _reminded || !mounted) return;
    _reminded = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => recThemed(
        AlertDialog(
          title: const RecTitle('Ma sortie', size: 20),
          content: Text(
            'Votre sortie du ${DateFormat('EEEE d MMMM', 'fr_FR').format(s.date)} '
            'attend ses informations.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'jamais'),
              child: const Text('Ne plus me rappeler'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Plus tard'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'remplir'),
              child: const Text('Compléter'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'remplir') {
      await _openSortieForm(s);
    } else if (choice == 'jamais') {
      s.reminderOff = true;
      await SortieStore.instance.save(s);
    }
  }

  /// Chaque point enregistré : prévision du départ, partage en direct.
  void _onRecordedPoint(List<TrackPoint> pts) {
    if (_wantForecast && pts.isNotEmpty) {
      _wantForecast = false;
      forecastSummary(pts.first.position)
          .then((t) => _recorder.setMeteoPrevue(t ?? ''));
    }
    _live?.push(pts);
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    // Avant le reste : reconnaît une première ouverture.
    final mode = await loadSpotMode();
    // OpenTopoMap devient le fond par défaut (une fois, pour tout le monde).
    if (p.getBool('defaultOpenTopo') != true) {
      await p.setString('layer', _defaultLayer.id);
      await p.setBool('defaultOpenTopo', true);
    }
    // Copernicus devient la source par défaut de la hauteur de neige (une
    // fois : le choix fait ensuite dans le bandeau est gardé).
    if (p.getBool('defaultCopernicus') != true) {
      await p.setString('snowSource', SnowView.satellite.id);
      await p.setBool('defaultCopernicus', true);
    }
    final id = p.getString('layer');
    _mode = mode;
    // Premier affichage sans aucun filtre : l'utilisateur choisit ensuite.
    final fieldName = p.getString('field_$_m') ?? '';
    setState(() {
      _layer = allBaseLayers.firstWhere(
        (l) => l.id == id,
        orElse: () => _defaultLayer,
      );
      _overlayIds =
          (p.getStringList('overlays') ??
                  [if (p.getBool('hiking') ?? false) 'ch_chemins'])
              .toSet();
      _greyMode = p.getBool('greyMode') ?? true;
      _layerBaseId = p.getString('layerBase') ?? 'ign_plan';
      if (p.getStringList('shownLayers') case final l?) {
        _shownLayerIds = l.toSet();
      }
      _dailyModel = modelById(p.getString('dailyModel') ?? 'best_match');
      _snowView = SnowView.of(p.getString('snowSource'));
      _slfOn = slfAvailable && (p.getBool('slfStations') ?? true);
      _slopes =
          _fluxIds.contains('slopes') && (p.getBool('slopes_$_m') ?? false);
      if (p.getDouble('slopeOpacity') case final v?) _opacity['slopes'] = v;
      for (final k in p.getKeys()) {
        if (k.startsWith('opacity_')) {
          _opacity[k.substring(8)] = p.getDouble(k) ?? 0.5;
        }
      }
      _webcams =
          p.getBool('webcams_$_m') ??
          (_neige && (p.getBool('webcams') ?? false));
      _balises = _vent && (p.getBool('windStations') ?? false);
      _huts = _fluxIds.contains('huts') && (p.getBool('huts_$_m') ?? false);
      _avalanche = _neige && (p.getBool('avalanche') ?? false);
      _outings = _outingsAvailable && _neige && (p.getBool('outings') ?? false);
      // Sorties Spot : affichées avec les sorties ski de rando.
      _spotOutings = _outings;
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
      if (_balises) _startBalises();
      if (_huts) _loadHuts();
      if (_avalanche) _loadAvalanche();
      if (_outings) _loadOutings();
      if (_spotOutings) _loadSpotOutings();
    });
  }

  /// Change de mode : chaque mode garde ses propres couches.
  Future<void> _setMode(SpotMode m) async {
    if (m == _mode) return;
    await _savePrefs();
    final p = await SharedPreferences.getInstance();
    await p.setString('mode', m.name);
    setState(() {
      _wField = null;
      _grid = null;
      _steps = const [];
      _gridError = null;
      _webcamList = const [];
      _webcamMsg = null;
      _balises = false;
      _windStations = const [];
      _balisesMsg = null;
      _outingList = const [];
      _outingMsg = null;
      _hutList = const [];
      _hutMsg = null;
      _hutArea = null;
      _spotList = const [];
      _spotMsg = null;
    });
    _balisesTimer?.cancel();
    await _loadPrefs();
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('layer', _layer.id);
    await p.setStringList('overlays', _overlayIds.toList());
    await p.setBool('greyMode', _greyMode);
    await p.setString('layerBase', _layerBaseId);
    await p.setStringList('shownLayers', _shownLayerIds.toList());
    await p.setString('dailyModel', _dailyModel.id);
    await p.setString('snowSource', _snowView.id);
    await p.setBool('slfStations', _slfOn);
    await p.setBool('slopes_$_m', _slopes);
    for (final e in _opacity.entries) {
      await p.setDouble('opacity_${e.key}', e.value);
    }
    await p.setString('field_$_m', _wField?.name ?? '');
    await p.setBool('webcams_$_m', _webcams);
    if (_vent) await p.setBool('windStations', _balises);
    await p.setBool('huts_$_m', _huts);
    if (_neige) {
      await p.setBool('avalanche', _avalanche);
      await p.setBool('outings', _outings);
    }
  }

  /// Droitier ou gaucher : le logo et le volet changent de côté.
  void _onHand() {
    if (mounted) setState(() {});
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
    _balisesTimer?.cancel();
    _radarTimer?.cancel();
    _placeActionsHide?.cancel();
    _life.dispose();
    satelliteStatus.removeListener(_reviewSatellite);
    _snowMaps.dispose();
    _recorder.removeListener(_onRecorder);
    mapDownload.removeListener(_onMapDownload);
    leftHanded.removeListener(_onHand);
    shownSorties.removeListener(_onShownSorties);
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
      _reviewSatellite();
      if (_webcams) _loadWebcams();
      if (_balises) _loadBalises();
      if (_huts) _loadHuts();
      if (_outings) _loadOutings();
    });
  }

  void _onTap(LatLng p) {
    // Toucher la trace affichée ouvre ses réglages, pas le point.
    if (_traceHit.value != null && _allShown.isNotEmpty) return;
    final r = _avalanche ? _ava?.regionAt(p) : null;
    if (r != null) {
      _showAvalanche(r, p);
    } else if (_zoneAt(p) case final zone?) {
      _showSnowZone(zone, p);
    } else {
      _pickPoint(p);
    }
  }

  /// Zone colorée sous [p], quand la skiabilité est affichée.
  SnowZone? _zoneAt(LatLng p) {
    if (_wField != WeatherField.snowDepth || _snowView != SnowView.zones) {
      return null;
    }
    final ski = _snowMaps.alps?.ski ?? const <String, SkiZone>{};
    for (final z in _snowMaps.zones ?? const <SnowZone>[]) {
      if (ski.containsKey(z.id) && z.contains(p)) {
        return z;
      }
    }
    return null;
  }

  void _showSnowZone(SnowZone zone, LatLng p) {
    final map = _snowMaps.alps!;
    final ski = map.ski[zone.id]!;
    final note = ski.note;
    final at = DateFormat('EEE d MMM à HH:mm', 'fr_FR').format(map.validAt);
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(zone.name, style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              Row(
                children: [
                  if (note != null) ...[
                    Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: skiColor(note),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      note == null
                          ? 'Skiabilité : pas de neige'
                          : 'Skiabilité : ${skiNote(note)} sur 5'
                                '${ski.origin == 'modele' ? ' (sans mesure)' : ''}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text('Hauteur moyenne de neige, selon l\'altitude :'),
              const SizedBox(height: 4),
              for (var i = map.skiBands.length - 1; i >= 0; i--)
                Text(
                  'De ${map.skiBands[i].low} à ${map.skiBands[i].high} m : '
                  '${ski.depths[i] == null ? 'pas assez de terrain' : '${ski.depths[i]} cm, note ${ski.indices[i]}'}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                map.bulletins.contains(zone.id)
                    ? 'D\'après les épaisseurs du dernier bulletin de '
                          'Météo-France (moyenne des versants nord et sud).'
                    : ski.origin == 'stations'
                    ? 'Modèle MétéoSuisse, $at, corrigé par les stations du '
                          'SLF proches.'
                    : 'Estimation du modèle MétéoSuisse, $at, sans mesure '
                          'proche.',
                style: const TextStyle(fontSize: 12),
              ),
              TextButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showWeather(p);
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

  /// Point touché sur la carte : point bleu, son nom et les deux icônes
  /// (météogramme, 3D) ; toucher le point ouvre aussi le météogramme.
  Future<void> _pickPoint(LatLng p) async {
    const fallback = 'Point choisi';
    final place = Place(name: fallback, point: p);
    setState(() => _place = place);
    _showPlaceActions();
    final name = await reverseGeocode(p);
    if (!mounted || name == null || !identical(_place, place)) return;
    setState(() => _place = Place(name: name, point: p));
  }

  void _showPlaceActions() {
    _placeActionsHide?.cancel();
    setState(() => _placeActions = true);
    _placeActionsHide = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _placeActions = false);
    });
  }

  void _showFace(Place pl) => openFaces3d(
    context,
    pl.point,
    pl.name == 'Point choisi' ? null : pl.name,
  );

  void _show3d(Place pl) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Meteo3dPage(
        point: pl.point,
        mode: _mode,
        name: pl.name == 'Point choisi' ? null : pl.name,
        onGram: () {
          Navigator.of(context).pop();
          _showWeather(pl.point, title: pl.name);
        },
      ),
    ),
  );

  /// Ville choisie dans la barre de recherche : la marque d'un point bleu
  /// et cadre la carte sur 100 km autour d'elle.
  void _searchPlace(Place p) {
    setState(() => _place = p);
    _showPlaceActions();
    const d = Distance();
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: [
          for (final bearing in [0.0, 90.0, 180.0, 270.0])
            d.offset(p.point, 100000, bearing),
        ],
      ),
    );
  }

  void _showWeather(LatLng point, {String? title}) {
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
              child: WeatherPage(
                point: point,
                mode: _mode,
                title: title,
                avalanche: _ava,
              ),
            ),
          ),
        )
        .whenComplete(() {
          if (mounted) setState(() => _weatherPoint = null);
        });
  }

  // ---------------------------------------------------------------- Grilles

  /// Cartes de neige du jour, sans grille ni modèle à choisir.
  bool get _dailySnowOn =>
      _wField == WeatherField.snowDepth || _wField == WeatherField.freshSnow;

  /// Hauteur de neige affichée avec les images satellite Copernicus.
  bool get _satelliteOn =>
      _wField == WeatherField.snowDepth && _snowView == SnowView.satellite;

  bool _askingSatellite = false;

  void _refreshSatellite(Iterable<(int, int, int)> tiles) =>
      setState(() => refreshSatelliteSnow(tiles));

  /// Enneigement gardé depuis plus de 24 h dans la zone affichée : demande une
  /// fois s'il faut l'actualiser ; après 4 jours, l'actualise d'office.
  Future<void> _reviewSatellite() async {
    if (!mounted ||
        !_satelliteOn ||
        _askingSatellite ||
        satelliteStatus.loading ||
        ModalRoute.of(context)?.isCurrent == false ||
        _safeZoom().round() < satelliteMinZoom) {
      return;
    }
    List<(int, int, int)> toUpdate() =>
        satelliteStatus.review(_map.camera.visibleBounds, _safeZoom()).update;
    final checked = satelliteStatus
        .review(_map.camera.visibleBounds, _safeZoom())
        .ask;
    if (checked != null) {
      _askingSatellite = true;
      try {
        await askSatelliteUpdate(context, checked);
      } finally {
        _askingSatellite = false;
      }
      if (!mounted) return;
    }
    // Après un « Actualiser », les tuiles de plus de 24 h en font partie.
    final tiles = toUpdate();
    if (tiles.isNotEmpty) _refreshSatellite(tiles);
  }

  DateTime? _snowMapAsked;

  /// Carte de neige du jour, avec la même règle d'âge que les images
  /// satellite. Celle des Alpes est lue aussi pour la vue satellite : elle dit
  /// si la hauteur relative est disponible.
  Future<void> _loadSnowMap({bool force = false}) async {
    final field = _wField, fresh = field == WeatherField.freshSnow;
    final kind = fresh
        ? SnowMapKind.fresh
        : _snowView == SnowView.relative
        ? SnowMapKind.relative
        : SnowMapKind.depth;
    final before = _snowMaps.fresh;
    if (_satelliteOn && _snowMaps.alps != null && !force) return;
    final zones = !fresh && _snowView == SnowView.zones;
    if (zones) unawaited(_snowMaps.loadZones());
    var checked = await _snowMaps.load(
      kind,
      force: force,
      alpsOnly: _satelliteOn || zones,
    );
    // Carte gardée d'avant l'arrivée des zones : on la relit une fois.
    if (zones && !force && _snowMaps.alps?.ski.isEmpty == true) {
      checked = await _snowMaps.load(kind, force: true, alpsOnly: true);
    }
    // Les mentions de source, hors du bandeau, dépendent de la carte lue.
    if (mounted) setState(() {});
    if (fresh) _pickFreshDay(before);
    if (checked == null ||
        !mounted ||
        _wField != field ||
        _satelliteOn ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    // Une seule question toutes les 4 heures.
    final asked = _snowMapAsked, now = DateTime.now();
    if (asked != null && now.difference(asked).inHours < 4) return;
    _snowMapAsked = now;
    final title = fresh ? 'Neige fraîche' : 'Hauteur de neige';
    if (await askUpdate(context, title, checked) && mounted) {
      final old = _snowMaps.fresh;
      await _snowMaps.load(kind, force: true, alpsOnly: zones);
      if (fresh) _pickFreshDay(old);
    }
  }

  /// Après la lecture d'une nouvelle carte de neige fraîche : garde le jour
  /// affiché s'il y est encore, sinon aujourd'hui.
  void _pickFreshDay(FreshSnow? before) {
    final f = _snowMaps.fresh;
    if (!mounted ||
        f == null ||
        identical(f, before) ||
        _wField != WeatherField.freshSnow) {
      return;
    }
    final day = before?.days.elementAtOrNull(_gridHour);
    final kept = day == null ? -1 : f.days.indexOf(day);
    setState(() => _gridHour = kept < 0 ? f.todayIndex() : kept);
  }

  Future<void> _loadGrid() async {
    final f = _wField;
    if (f == null) return;
    // Hauteur de neige, neige fraîche : des cartes du jour, sans grille.
    if (_dailySnowOn) {
      setState(() {
        _grid = null;
        _gridImg = null;
        _gridError = null;
      });
      _loadSnowMap();
      return;
    }
    final b = _map.camera.visibleBounds;
    final old = _times;
    final keepTime = old.isNotEmpty
        ? old[_gridHour.clamp(0, old.length - 1)]
        : null;
    setState(() {
      _gridLoading = true;
      _gridError = null;
    });
    try {
      final g = switch (f) {
        WeatherField.sunshine => await fetchSunshineGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          model: _dailyModel,
        ),
        WeatherField.pressure ||
        WeatherField.thunder => await _loadSynoptic(b, f),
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
      setState(() {
        _grid = g;
        _steps = const [];
        _gridHour = idx;
        if (g.times.isEmpty) {
          _gridError =
              '${g.model.name} ne couvre pas cette zone '
              'ou ne fournit pas « ${f.label} ».';
        }
      });
      _updateImage();
      if (f == WeatherField.precipitation) _loadRadar(g, keepTime);
    } catch (e) {
      if (mounted && _wField == f) {
        setState(() => _gridError = '$e');
        // Prévision injoignable : le radar reste utile, seul.
        if (f == WeatherField.precipitation && _times.isEmpty) {
          final g = _emptyGrid(b, f);
          setState(() => _grid = g);
          _loadRadar(g, null);
        }
      }
    } finally {
      if (mounted) setState(() => _gridLoading = false);
    }
  }

  /// Isobares et orages. Les isobares couvrent au moins 8° x 5° autour de
  /// la vue pour montrer les dépressions et anticyclones. Si le modèle
  /// choisi ne fournit pas la variable (AROME HD…), on prend le modèle
  /// automatique.
  Future<WeatherGrid> _loadSynoptic(LatLngBounds b, WeatherField f) async {
    var sw = b.southWest, ne = b.northEast;
    var cols = 10, rows = 8;
    if (f == WeatherField.pressure) {
      final c = b.center;
      final dLon = math.max(8.0, ne.longitude - sw.longitude) / 2;
      final dLat = math.max(5.0, ne.latitude - sw.latitude) / 2;
      sw = LatLng(c.latitude - dLat, c.longitude - dLon);
      ne = LatLng(c.latitude + dLat, c.longitude + dLon);
      cols = 12;
      rows = 10;
    }
    Future<WeatherGrid> get(WeatherModel? m) => fetchWeatherGrid(
      southWest: sw,
      northEast: ne,
      field: f,
      model: m,
      cols: cols,
      rows: rows,
    );
    final g = await get(null);
    if (g.times.isNotEmpty || g.model.id == weatherModels.first.id) return g;
    return get(weatherModels.first);
  }

  /// Grille sans aucune heure, qui ne porte que la zone affichée.
  WeatherGrid _emptyGrid(LatLngBounds b, WeatherField f) => WeatherGrid(
    field: f,
    model: selectedModel.value,
    times: const [],
    cells: [GridCell(b.center, const [], const [])],
    dLat: b.north - b.south,
    dLon: b.east - b.west,
  );

  /// Radar des trois dernières heures devant la prévision [g]. Sans radar
  /// (réseau, zone non couverte), la prévision reste seule.
  Future<void> _loadRadar(WeatherGrid g, DateTime? keepTime) async {
    if (g.cells.isEmpty) return;
    final b = gridBounds(g);
    WeatherGrid? temp;
    if (g.times.isNotEmpty) {
      try {
        temp = await fetchWeatherGrid(
          southWest: b.southWest,
          northEast: b.northEast,
          field: WeatherField.temperature,
        );
      } catch (_) {
        // Facultative : sert à distinguer la pluie de la neige.
      }
    }
    final radar = await fetchRadar(
      b,
      snowShare: snowShareFrom(g, temp, DateTime.now()),
    );
    // Puis son mouvement, prolongé d'1 h 30.
    final estimate = await fetchRadarEstimate(b, radar);
    if (!mounted || !identical(_grid, g) || radar.isEmpty) return;
    final steps = precipSteps(g, radar, estimate);
    final want = _radarLive
        ? radar.last.times[0]
        : _times.isEmpty || keepTime == null
        ? _times.elementAtOrNull(_gridHour)
        : keepTime;
    var idx = steps.indexWhere((s) => want != null && !s.time.isBefore(want));
    if (idx < 0) idx = radar.length - 1;
    setState(() {
      _steps = steps;
      _gridHour = idx;
    });
    _updateImage();
  }

  /// Image lissée de la grille pour l'heure choisie.
  Future<void> _updateImage() async {
    final shown = _shownGrid;
    if (shown == null) return;
    final img = await gridImage(
      shown.$1,
      shown.$2,
      missing: _radarShown ? radarMissingColor : null,
    );
    // Ignore une image devenue obsolète (autre grille ou autre heure).
    if (!mounted || _shownGrid != shown) return;
    setState(() => _gridImg = img);
  }

  void _setHour(int h) {
    if (h == _gridHour) return;
    _radarLive = false;
    setState(() => _gridHour = h);
    _updateImage();
  }

  void _setField(WeatherField? f) {
    setState(() {
      _wField = f;
      _grid = null;
      _steps = const [];
      _radarLive = true;
      // Neige fraîche déjà en mémoire : on part d'aujourd'hui.
      _gridHour = f == WeatherField.freshSnow
          ? _snowMaps.fresh?.todayIndex() ?? 0
          : 0;
      _gridImg = null;
      _gridError = null;
    });
    _savePrefs();
    if (f != null) _loadGrid();
    if (f == WeatherField.snowDepth) _loadSlf();
    // Précipitations : une nouvelle image radar tous les quarts d'heure.
    _radarTimer?.cancel();
    if (f == WeatherField.precipitation) {
      _radarTimer = Timer.periodic(const Duration(minutes: 5), (_) {
        final s = WidgetsBinding.instance.lifecycleState;
        final front = s == null || s == AppLifecycleState.resumed;
        final g = _grid;
        if (front && !_gridLoading && !_scrubbing && g != null) {
          _loadRadar(g, _times.elementAtOrNull(_gridHour));
        }
      });
    }
  }

  // ------------------------------------------------------- Stations SLF

  Future<void> _loadSlf() async {
    if (!_slfOn || _slf.isNotEmpty) return;
    try {
      final l = await fetchSlfStations();
      if (mounted) setState(() => _slf = l);
    } catch (_) {
      // Stations facultatives : la couche du modèle reste affichée.
    }
  }

  void _showSlf(SlfStation st) {
    final fmt = DateFormat('EEE d MMM', 'fr_FR');
    String cm(double v) => v.isNaN ? '—' : '${v.round()} cm';
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${st.label} · ${st.elevation.round()} m',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const Text(
                'Station automatique SLF (mesures)',
                style: TextStyle(color: Colors.black54, fontSize: 12),
              ),
              const SizedBox(height: 8),
              Table(
                columnWidths: const {0: FlexColumnWidth(1.4)},
                children: [
                  const TableRow(
                    children: [
                      Text(
                        'Jour',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Hauteur',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Fraîche 24 h',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  for (final d in st.days.reversed)
                    TableRow(
                      children: [
                        Text(fmt.format(d.date)),
                        Text(cm(d.snowHeight)),
                        Text(cm(d.newSnow)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                slfAttribution,
                style: TextStyle(color: Colors.black45, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _slfLayers() => [
    MarkerLayer(
      markers: [
        for (final st in _slf)
          if (st.last case final d? when !d.snowHeight.isNaN)
            Marker(
              point: st.position,
              width: 44,
              height: 22,
              child: GestureDetector(
                onTap: () => _showSlf(st),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color:
                        colorFor(WeatherField.snowDepth, d.snowHeight) ??
                        Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.black, width: 1.5),
                  ),
                  child: Text(
                    '${d.snowHeight.round()}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: d.snowHeight >= 120 ? Colors.white : Colors.black,
                    ),
                  ),
                ),
              ),
            ),
      ],
    ),
  ];

  // -------------------------------------------------------- Balises de vent

  /// Charge les balises, puis les actualise toutes les 5 minutes tant que
  /// Spot est à l'écran.
  void _startBalises() {
    _balisesTimer?.cancel();
    _balisesTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) _loadBalises();
    });
    _loadBalises();
  }

  Future<void> _loadBalises({bool force = false}) async {
    if (!_balises) return;
    final req = ++_balisesReq;
    setState(() => _balisesLoading = true);
    try {
      final l = await _windLoader.load(_map.camera.visibleBounds, force: force);
      if (!mounted || !_balises || req != _balisesReq) return;
      setState(() {
        _windStations = l;
        _balisesMsg = null;
      });
    } catch (_) {
      if (mounted && req == _balisesReq) {
        setState(() => _balisesMsg = 'Balises injoignables pour le moment');
      }
    } finally {
      if (mounted && req == _balisesReq) {
        setState(() => _balisesLoading = false);
      }
    }
  }

  void _setBalises(bool v) {
    setState(() {
      _balises = v;
      _balisesMsg = null;
      if (!v) _windStations = const [];
    });
    _savePrefs();
    if (v) {
      _startBalises();
    } else {
      _balisesTimer?.cancel();
    }
  }

  Widget _balisesRow() => _bandRow(
    title: 'Balises de vent en direct',
    source: 'winds.mobi, OpenWindMap',
    busy: _balisesLoading,
    onRefresh: () => _loadBalises(force: true),
    onClose: () => _setBalises(false),
    extra: Text(
      _balisesMsg ??
          (_windStations.isEmpty && _balisesLoading
              ? 'Chargement des balises…'
              : 'Moyenne | rafale en km/h · touchez une balise'),
      style: const TextStyle(fontSize: 12),
    ),
    // La légende du vent est déjà là si la couche Vent est affichée.
    child: _wField == WeatherField.wind
        ? const SizedBox.shrink()
        : const WeatherLegend(field: WeatherField.wind),
  );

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

  // ---------------------------------------------------------------- Refuges

  Future<void> _loadHuts() async {
    if (!_huts) return;
    final b = _map.camera.visibleBounds;
    // Déjà chargée : rien à redemander (et la carte reste utilisable sans
    // réseau dans cette zone).
    final water = _map.camera.zoom >= _waterZoom;
    if ((_hutArea?.containsBounds(b) ?? false) && (_hutWater || !water)) {
      return;
    }
    final req = ++_hutReq;
    setState(() => _hutLoading = true);
    try {
      final r = await fetchHuts(
        southWest: b.southWest,
        northEast: b.northEast,
        water: water,
      );
      if (!mounted || !_huts || req != _hutReq) return;
      setState(() {
        _hutList = r.huts;
        _hutWater = water;
        // Source en panne : on redemandera au prochain déplacement.
        _hutArea = r.complete && r.missing == null ? b : null;
        final notes = [
          if (r.huts.isEmpty) 'Aucun refuge dans cette zone',
          if (!r.complete) 'zoomez pour les voir tous',
          if (r.missing != null) '${r.missing} ne répond pas',
        ];
        _hutMsg = notes.isEmpty ? null : notes.join(' · ');
      });
    } catch (_) {
      if (mounted && req == _hutReq) {
        setState(() => _hutMsg = 'Refuges indisponibles (réseau ?)');
      }
    } finally {
      if (mounted && req == _hutReq) setState(() => _hutLoading = false);
    }
  }

  void _setHuts(bool v) {
    setState(() {
      _huts = v;
      _hutMsg = null;
      _hutArea = null;
      _hutLoading = false;
      if (!v) _hutList = const [];
    });
    _savePrefs();
    if (v) _loadHuts();
  }

  void _showHut(Hut h) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => HutSheet(
        hut: h,
        onWeather: () {
          Navigator.of(ctx).pop();
          _showWeather(h.position, title: h.name);
        },
      ),
    );
  }

  /// Refuges dans la partie affichée (la zone chargée peut être plus grande).
  int get _visibleHuts {
    final b = _map.camera.visibleBounds;
    return _hutList
        .where((h) => h.kind != HutKind.water && b.contains(h.position))
        .length;
  }

  /// Pastilles réduites de loin, pour ne pas couvrir la carte.
  Widget _hutLayer(double zoom) {
    final size = zoom >= 11.5 ? 28.0 : (zoom >= 10 ? 20.0 : 12.0);
    // Zone à toucher un peu plus grande que la petite pastille.
    final box = math.max(size, 22.0);
    return MarkerLayer(
      markers: [
        // Points d'eau dessous, et de près seulement.
        for (final h in [
          if (zoom >= _waterZoom)
            ..._hutList.where((h) => h.kind == HutKind.water),
          ..._hutList.where((h) => h.kind != HutKind.water),
        ])
          Marker(
            point: h.position,
            width: box,
            height: box,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showHut(h),
              child: Center(
                child: HutBadge(
                  h.kind,
                  size: h.kind == HutKind.water ? size * 0.75 : size,
                  closed: h.closed != null,
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- Sorties

  Future<void> _loadOutings() async {
    if (!_outings) return;
    final b = _map.camera.visibleBounds;
    final req = ++_outingReq;
    setState(() => _outingLoading = true);
    try {
      final r = await fetchOutings(
        southWest: b.southWest,
        northEast: b.northEast,
        skitour: skitourApi,
      );
      if (!mounted || !_outings || req != _outingReq) return;
      setState(() {
        _outingList = r.outings;
        _outingMsg = r.outings.isEmpty
            ? 'Aucune sortie ces $outingsDays derniers jours dans cette zone'
            : [
                r.total > r.outings.length
                    ? '${r.outings.length} sorties sur ${r.total} · '
                          'zoomez pour voir les autres'
                    : '${r.outings.length} sorties en $outingsDays jours · '
                          'touchez-en une',
                if (_outingList.any((o) => o.skitour?.hasTrack ?? false))
                  'traces Skitour',
                if (!r.partners) 'Camptocamp seul (partenaires injoignables)',
                if (r.skitourError != null) 'traces Skitour indisponibles',
              ].join(' · ');
      });
    } catch (e) {
      if (mounted && req == _outingReq) {
        setState(() => _outingMsg = 'Sorties indisponibles : $e');
      }
    } finally {
      if (mounted && req == _outingReq) {
        setState(() => _outingLoading = false);
      }
    }
  }

  void _setOutings(bool v) {
    setState(() {
      _outings = v;
      _outingMsg = null;
      if (!v) _outingList = const [];
    });
    _savePrefs();
    if (v) _loadOutings();
    _setSpotOutings(v);
  }

  Future<void> _loadSpotOutings() async {
    if (!_spotOutings) return;
    setState(() => _spotLoading = true);
    try {
      final list = await fetchPublishedSorties();
      if (!mounted || !_spotOutings) return;
      setState(() {
        _spotList = list;
        _spotMsg = list.isEmpty
            ? 'Aucune sortie publiée ces 7 derniers jours'
            : '${list.length} sorties publiées en 7 jours · touchez-en une';
      });
    } catch (e) {
      if (mounted) setState(() => _spotMsg = 'Sorties Spot indisponibles : $e');
    } finally {
      if (mounted) setState(() => _spotLoading = false);
    }
  }

  void _setSpotOutings(bool v) {
    setState(() {
      _spotOutings = v;
      _spotMsg = null;
      if (!v) _spotList = const [];
    });
    _savePrefs();
    if (v) _loadSpotOutings();
  }

  void _showSpotOuting(PublishedSortie o) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141414),
      builder: (ctx) => recThemed(
        PublishedSortieSheet(
          sortie: o,
          onShowTrack: (pts) {
            Navigator.of(ctx).pop();
            setState(() {
              _follow = false;
              _shownTrack = [
                for (final p in pts) TrackPoint(p, DateTime.now()),
              ];
            });
            _map.fitCamera(
              CameraFit.coordinates(
                coordinates: pts,
                padding: const EdgeInsets.all(48),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _spotOutingLayers() => [
    MarkerLayer(
      markers: [
        for (final o in _spotList.reversed)
          Marker(
            point: o.position,
            width: 30,
            height: 30,
            child: GestureDetector(
              onTap: () => _showSpotOuting(o),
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

  /// Couleur d'une sortie selon son ancienneté.
  static Color _outingColor(Outing o) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(o.date.year, o.date.month, o.date.day);
    final age = today.difference(d).inDays;
    if (age <= 1) return const Color(0xFF1B7F3B); // aujourd'hui, hier
    if (age <= 3) return const Color(0xFFE07B00);
    return const Color(0xFF7A7A7A);
  }

  void _showOuting(Outing o) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _OutingSheet(
        outing: o,
        onShowTrack: (pts) {
          Navigator.of(ctx).pop();
          setState(() => _follow = false);
          _map.fitCamera(
            CameraFit.coordinates(
              coordinates: pts,
              padding: const EdgeInsets.all(48),
            ),
          );
        },
      ),
    );
  }

  /// Trace en cours : ligne rouge bordée de blanc (lisible sur toutes les
  /// couches), reliée à la position actuelle, et point de départ.
  List<Widget> _liveTrackLayers(Position? pos) {
    final pts = [for (final p in _recorder.points) p.position];
    // Le dernier tronçon suit la position en direct (sauf en pause).
    if (_recorder.recording && !_recorder.paused && pos != null) {
      pts.add(LatLng(pos.latitude, pos.longitude));
    }
    return [
      if (pts.length > 1)
        PolylineLayer(
          // Pas de simplification : le tracé suit chaque point reçu.
          simplificationTolerance: 0,
          polylines: [
            Polyline(
              points: pts,
              color: const Color(0xFFE53935),
              strokeWidth: 5,
              borderColor: Colors.white,
              borderStrokeWidth: 2,
              strokeCap: StrokeCap.round,
              strokeJoin: StrokeJoin.round,
            ),
          ],
        ),
      if (_recorder.points.isNotEmpty)
        MarkerLayer(
          markers: [
            Marker(
              point: _recorder.points.first.position,
              width: 16,
              height: 16,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF2E7D32),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [
                    BoxShadow(blurRadius: 3, color: Colors.black38),
                  ],
                ),
              ),
            ),
          ],
        ),
    ];
  }

  List<Widget> _outingLayers() => [
    // Traces GPS Skitour, sous les pastilles.
    PolylineLayer(
      polylines: [
        for (final o in _outingList.reversed)
          if (o.skitour case final s? when s.hasTrack)
            Polyline(
              points: s.track,
              color: _outingColor(o).withValues(alpha: 0.9),
              strokeWidth: 3,
              borderColor: Colors.white,
              borderStrokeWidth: 1.5,
            ),
      ],
    ),
    MarkerLayer(
      markers: [
        // Les plus anciennes d'abord : les récentes sont dessinées dessus.
        for (final o in _outingList.reversed)
          Marker(
            point: o.position,
            width: 30,
            height: 30,
            child: GestureDetector(
              onTap: () => _showOuting(o),
              child: Opacity(
                opacity: o.approximate ? 0.55 : 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: _outingColor(o),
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
  ];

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
    showAvalancheSheet(
      context,
      data: _ava!,
      region: r,
      day: _avaDay,
      onWeather: () => _showWeather(p),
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

  /// Sorties : toujours dans l'appli ; dans la version web seulement avec le
  /// serveur Spot (Camptocamp et Skitour refusent les appels depuis un site).
  bool get _outingsAvailable => !kIsWeb || serverHas('outings');

  /// Couches proposées dans le volet, dans un ordre fixe.
  List<String> get _fluxIds => [
    for (final id in _fluxIdsAll)
      if (id != 'outings' || _outingsAvailable) id,
  ];

  List<String> get _fluxIdsAll => _neige
      // Mode neige : pentes, sorties, webcams, avalanches d'abord ;
      // pas de température (demande de François).
      ? const [
          'slopes',
          'outings',
          'webcams',
          'huts',
          'avalanche',
          'wind',
          'cloudCover',
          'precipitation',
          'sunshine',
          'snowDepth',
          'freshSnow',
        ]
      : [
          'temperature',
          'wind',
          // Spotidien : comme le mode Vent, sans les balises.
          if (_vent) 'balises',
          'pressure',
          'thunder',
          'cloudCover',
          'precipitation',
          'sunshine',
          'webcams',
        ];

  /// Une couche météo, neige ou avalanche est-elle affichée ? (le fond passe
  /// alors en gris). Sorties, pentes, webcams et refuges gardent le fond choisi.
  bool get _anyLayer => _wField != null || _avalanche;

  (String, IconData) _fluxInfo(String id) => switch (id) {
    'avalanche' => ('Risque d\'avalanche', Icons.warning_amber_rounded),
    'webcams' => ('Webcams', Icons.videocam_outlined),
    'huts' => ('Refuges et cabanes', Icons.cabin),
    'outings' => ('Sorties ski de rando', Icons.downhill_skiing),
    'slopes' => ('Pentes > 30°', Icons.terrain),
    'snowDepth' => ('Hauteur de neige', Icons.ac_unit),
    'freshSnow' => ('Neige fraîche', Icons.cloudy_snowing),
    'sunshine' => ('Ensoleillement', Icons.wb_sunny_outlined),
    'precipitation' => ('Précipitations', Icons.water_drop_outlined),
    'cloudCover' => ('Nébulosité', Icons.cloud_outlined),
    'temperature' => ('Température', Icons.thermostat),
    'wind' => ('Vent', Icons.air),
    'balises' => ('Balises de vent en direct', Icons.sensors),
    'pressure' => ('Isobares', Icons.speed),
    'thunder' => ('Orages', Icons.thunderstorm_outlined),
    _ => (id, Icons.layers),
  };

  bool _fluxOn(String id) => switch (id) {
    'avalanche' => _avalanche,
    'webcams' => _webcams,
    'balises' => _balises,
    'huts' => _huts,
    'outings' => _outings,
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
        if (on && windyKeyNeeded && ctx.mounted) {
          await showWindyKeyDialog(ctx);
        }
        _setWebcams(on);
      case 'balises':
        _setBalises(on);
      case 'huts':
        _setHuts(on);
      case 'outings':
        _setOutings(on);
      case 'slopes':
        setState(() => _slopes = on);
        _savePrefs();
      default:
        // Une seule couche colorée à la fois.
        _setField(on ? WeatherField.values.byName(id) : null);
    }
  }

  /// Volet de droite : flux du mode, puis Paramètres, Position, Trace.
  /// [persistent] : panneau fixe des grands écrans, qui ne se ferme pas seul.
  Widget _drawer(BuildContext context, {bool persistent = false}) {
    return Drawer(
      backgroundColor: Colors.black,
      width: persistent
          ? _panelWidth
          : math.min(_panelWidth, MediaQuery.sizeOf(context).width * 0.82),
      elevation: persistent ? 0 : null,
      shape: const RoundedRectangleBorder(),
      child: Theme(
        data: _darkTheme(),
        // Texte clair par défaut : le volet est noir.
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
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
                          _mode.title,
                          style: const TextStyle(color: spotYellow),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey(_shownLayers.length),
                                  initialValue: _layer.id,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Fond de carte',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: [
                                    for (final l in _shownLayers)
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
                              // Version web : pas de cartes hors ligne, le
                              // logo ouvre les réglages des cartes. Ailleurs
                              // ils sont dans Paramètres > Cartes.
                              if (kIsWeb)
                                IconButton(
                                  tooltip: 'Réglages des cartes',
                                  onPressed: () async {
                                    await _openMapSettings();
                                    setDrawer(() {});
                                  },
                                  icon: const SpotLogo(size: 30, mono: true),
                                )
                              else
                                _downloadButton(ctx),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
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
                        // Version web : enregistrement et position grisés,
                        // un appui renvoie vers l'appli Android.
                        if (kIsWeb) ...[
                          if (_neige)
                            const AppOnlyButton(
                              icon: Icons.fiber_manual_record,
                              label: 'Enregistrer',
                            ),
                          const AppOnlyButton(
                            icon: Icons.location_searching,
                            label: 'Ma position',
                          ),
                        ] else if (_showRecord && SortieSettings.enabled.value)
                          _sortieButton(() async {
                            if (!persistent) Navigator.pop(ctx);
                            await _onSortieButton();
                          })
                        else if (_showRecord)
                          _drawerButton(
                            Icon(
                              _recorder.recording
                                  ? Icons.stop
                                  : Icons.fiber_manual_record,
                              color: _recorder.recording
                                  ? Colors.red
                                  : spotYellow,
                              size: 28,
                            ),
                            _recorder.recording ? 'Arrêter' : 'Trace',
                            () async {
                              if (!persistent) Navigator.pop(ctx);
                              await _toggleRecording();
                            },
                          ),
                        if (!kIsWeb)
                          _drawerButton(
                            Icon(
                              _follow
                                  ? Icons.my_location
                                  : Icons.location_searching,
                              color: spotYellow,
                              size: 28,
                            ),
                            'Position',
                            () {
                              if (!persistent) Navigator.pop(ctx);
                              _locate();
                            },
                          ),
                        // Paramètres : le logo soleil sobre, comme pour les
                        // réglages des cartes.
                        _drawerButton(
                          const SpotLogo(size: 28, mono: true),
                          'Menu',
                          () {
                            if (!persistent) Navigator.pop(ctx);
                            _openSettings();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Télécharge la carte affichée ; un cercle montre la progression.
  Widget _downloadButton(BuildContext ctx) => ListenableBuilder(
    listenable: mapDownload,
    builder: (_, _) => IconButton(
      tooltip: 'Télécharger la carte affichée',
      onPressed: () {
        final cam = _map.camera;
        showMapDownload(
          ctx,
          bounds: cam.visibleBounds,
          zoom: cam.zoom,
          base: _viewLayer,
          overlays: [
            for (final o in overlaysFor(_viewLayer.id))
              if (_overlayIds.contains(o.id)) o,
          ],
          slopes: _slopes,
        );
      },
      icon: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.download,
            color: spotYellow,
            size: mapDownload.running ? 18 : 28,
          ),
          if (mapDownload.running)
            SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: spotYellow,
                value: mapDownload.total == 0
                    ? null
                    : mapDownload.done / mapDownload.total,
              ),
            ),
        ],
      ),
    ),
  );

  /// Annonce la fin du téléchargement de la carte.
  bool _wasDownloading = false;
  void _onMapDownload() {
    final d = mapDownload;
    final ended = _wasDownloading && !d.running;
    _wasDownloading = d.running;
    if (!ended || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          d.cancelled
              ? 'Téléchargement de la carte arrêté.'
              : d.failed > 0
              ? 'Carte téléchargée, mais ${d.failed} images manquent : '
                    'relancez le téléchargement pour les reprendre.'
              : 'Carte téléchargée : cette zone s\'affiche sans réseau.',
        ),
      ),
    );
  }

  /// Bouton « Ma sortie » : au repos, REC (clignote) ou Pause, avec la durée.
  Widget _sortieButton(VoidCallback onTap) {
    final rec = _recorder.recording;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 28,
              child: Center(
                child: RecIcon(
                  size: 26,
                  recording: rec,
                  paused: rec && _recorder.paused,
                ),
              ),
            ),
            const SizedBox(height: 4),
            if (!rec)
              const Text(
                'Ma sortie',
                style: TextStyle(fontSize: 12, color: Colors.white),
              )
            else ...[
              Text(
                _recorder.paused ? 'Pause' : 'REC',
                style: TextStyle(
                  fontSize: 12,
                  color: _recorder.paused ? Colors.white : recRed,
                  fontWeight: _recorder.paused ? null : FontWeight.bold,
                  letterSpacing: _recorder.paused ? null : 1,
                ),
              ),
              Text(
                fmtDuration(_recorder.activeDuration),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Colors.white70,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _drawerButton(Widget icon, String label, VoidCallback onTap) =>
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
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

  /// Réglages des cartes (petit logo à côté du menu des fonds) : fonds
  /// proposés, fond des couches et mode gris, téléchargements.
  Future<void> _openMapSettings() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Theme(
        data: _darkTheme(),
        child: StatefulBuilder(builder: _mapSettingsPage),
      ),
    ),
  );

  Widget _mapSettingsPage(BuildContext ctx, StateSetter setPage) {
    void upd(VoidCallback f) {
      setState(f);
      setPage(() {});
      _savePrefs();
    }

    final title = Theme.of(ctx).textTheme.titleSmall
        ?.copyWith(color: spotYellow, letterSpacing: 1.5);
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
      child: Text(t.toUpperCase(), style: title),
    );
    void download(String baseId) {
      final cam = _map.camera;
      Navigator.of(ctx).push(
        MaterialPageRoute<void>(
          builder: (_) => Theme(
            data: _darkTheme(),
            child: DownloadScreen(
              bounds: cam.visibleBounds,
              zoom: cam.zoom,
              baseLayerId: baseId,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Row(
          children: [
            SpotLogo(size: 26, mono: true),
            SizedBox(width: 10),
            Text('Réglages des cartes'),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          section('Cartes proposées'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Fonds affichés dans le menu « Fond de carte ».',
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ),
          for (final (i, l) in allBaseLayers.indexed) ...[
            CheckboxListTile(
              dense: true,
              title: Text(l.name),
              value: _shownLayerIds.contains(l.id),
              onChanged: (v) => upd(() {
                if (v ?? false) {
                  _shownLayerIds.add(l.id);
                } else if (_shownLayerIds.length > 1) {
                  _shownLayerIds.remove(l.id);
                }
              }),
            ),
            // Après le dernier fond d'une famille : ses surcouches.
            if (overlaysFor(l.id).isNotEmpty &&
                (i + 1 == allBaseLayers.length ||
                    overlaysFor(allBaseLayers[i + 1].id) != overlaysFor(l.id)))
              Padding(
                padding: const EdgeInsets.only(left: 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 16, top: 2),
                      child: Text(
                        'Afficher :',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                    for (final o in overlaysFor(l.id))
                      CheckboxListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        title: Text(o.name),
                        value: _overlayIds.contains(o.id),
                        onChanged: (v) => upd(
                          () => (v ?? false)
                              ? _overlayIds.add(o.id)
                              : _overlayIds.remove(o.id),
                        ),
                      ),
                  ],
                ),
              ),
          ],
          section('Carte pour les couches'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButtonFormField<String>(
              initialValue: _layerBaseId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Fond quand une couche est affichée',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(
                  value: 'same',
                  child: Text('Le fond choisi dans le menu'),
                ),
                for (final l in allBaseLayers)
                  DropdownMenuItem(
                    value: l.id,
                    child: Text(l.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) => upd(() => _layerBaseId = id ?? 'same'),
            ),
          ),
          CheckboxListTile(
            title: const Text('Mode gris'),
            subtitle: const Text('Fond en gris pour mieux lire les couches'),
            value: _greyMode,
            onChanged: (v) => upd(() => _greyMode = v ?? true),
          ),
          // Version web : pas de stockage de fichiers, donc pas de cartes
          // hors ligne (le navigateur garde déjà un cache des tuiles vues).
          if (!kIsWeb) ...[
            section('Téléchargements'),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Télécharger la zone affichée'),
              subtitle: Text(
                'Fond « ${_layer.name} », utilisable sans réseau. '
                'Les zones déjà téléchargées sont listées et supprimables.',
              ),
              onTap: () => download(_layer.id),
            ),
            if (_layerBaseId != 'same' && _layerBaseId != _layer.id)
              ListTile(
                leading: const Icon(Icons.layers_outlined),
                title: const Text('Télécharger la carte des couches'),
                subtitle: Text(
                  allBaseLayers
                      .firstWhere(
                        (l) => l.id == _layerBaseId,
                        orElse: () => _layer,
                      )
                      .name,
                ),
                onTap: () => download(_layerBaseId),
              ),
          ],
        ],
      ),
    );
  }

  /// Page noire des paramètres (appui long sur le point jaune). Le point
  /// reste à sa place et referme la page.
  Widget _settingSwitch(
    StateSetter setPage,
    ValueNotifier<bool> n,
    String title,
    String subtitle,
    Widget icon,
  ) => SwitchListTile(
    secondary: icon,
    title: Text(title),
    subtitle: Text(subtitle),
    value: n.value,
    onChanged: (v) async {
      await SortieSettings.set(n, v);
      setPage(() {});
      if (mounted) setState(() {});
    },
  );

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
    final size = MediaQuery.sizeOf(ctx);
    final spot = handLayout(size);
    final title = Theme.of(ctx).textTheme.titleSmall
        ?.copyWith(color: spotYellow, letterSpacing: 1.5);
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
      child: Text(t.toUpperCase(), style: title),
    );
    // Parties repliées : seul le titre s'affiche, un appui les ouvre.
    // Point rouge de Spot REC, à côté des titres « Ma sortie ».
    Widget recTitle(String t) => Row(
      children: [
        Flexible(child: Text(t.toUpperCase(), style: title)),
        const SizedBox(width: 6),
        Container(
          width: 9,
          height: 9,
          decoration: const BoxDecoration(
            color: recRed,
            shape: BoxShape.circle,
          ),
        ),
      ],
    );
    List<Widget> fold(String t, List<Widget> kids, {bool rec = false}) {
      final open = _openSettingsParts.contains(t);
      return [
        InkWell(
          onTap: () => setPage(
            () =>
                open ? _openSettingsParts.remove(t) : _openSettingsParts.add(t),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: rec
                      ? recTitle(t)
                      : Text(t.toUpperCase(), style: title),
                ),
                Icon(
                  open ? Icons.expand_less : Icons.expand_more,
                  color: spotYellow,
                ),
              ],
            ),
          ),
        ),
        if (open) ...kids,
        const Divider(color: Colors.white12, height: 1, indent: 16),
      ];
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.only(bottom: size.height - spot.dot.top + 24),
              children: [
                // Le mot « Spot » ramène à la carte.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: true,
                      label: 'Revenir à la carte',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => Navigator.of(ctx).maybePop(),
                        child: const SpotSmall(),
                      ),
                    ),
                  ),
                ),
                // Tout en haut : partager le lien de téléchargement.
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 18, 16, 0),
                  child: ShareSpotButton(),
                ),
                // Version web : installer Spot sur ce téléphone.
                if (installOffer case final offer?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ListTile(
                      leading: const Icon(
                        Icons.install_mobile,
                        color: spotYellow,
                      ),
                      title: Text(offer.target.label),
                      subtitle: Text(offer.target.detail.replaceAll('\n', ' ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showInstallHelp(ctx, offer.target),
                    ),
                  ),
                section('Mode'),
                // Le logo du mode choisi ; toucher ouvre le panneau des trois.
                InkWell(
                  onTap: () async {
                    final m = await chooseMode(ctx, _mode);
                    if (m == null || m == _mode) return;
                    await _setMode(m);
                    setPage(() {});
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: ModeLogo(_mode),
                      ),
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Text(
                          'Changer',
                          style: TextStyle(color: spotYellow, fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
                // « Mes sorties » : titre jaune comme les autres parties,
                // un appui ouvre le tableau. En Spot Neige seulement.
                if (!kIsWeb && _neige) ...[
                  const SizedBox(height: 4),
                  const Divider(color: Colors.white12, height: 1, indent: 16),
                  InkWell(
                    onTap: () async {
                      Navigator.pop(ctx);
                      await _openSorties();
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 8, 6),
                      child: Row(
                        children: [
                          Expanded(child: recTitle('Mes sorties')),
                          const Icon(Icons.chevron_right, color: spotYellow),
                        ],
                      ),
                    ),
                  ),
                  const Divider(color: Colors.white12, height: 1, indent: 16),
                ],
                if (!kIsWeb && _neige)
                  ...fold('Enregistrer ma sortie', [
                    _settingSwitch(
                      setPage,
                      SortieSettings.enabled,
                      'Module « Ma sortie »',
                      'Désactivé : le bouton enregistre une simple trace',
                      const Padding(
                        padding: EdgeInsets.all(3),
                        child: RecIcon(size: 20),
                      ),
                    ),
                    _settingSwitch(
                      setPage,
                      SortieSettings.publishEnabled,
                      'Partage sur Spot',
                      'Proposer de publier la sortie 7 jours',
                      const Icon(Icons.public),
                    ),
                    _settingSwitch(
                      setPage,
                      SortieSettings.liveEnabled,
                      'Partage en temps réel',
                      'Proposer d\'envoyer un lien qui suit ma position',
                      const Icon(Icons.share_location),
                    ),
                    _settingSwitch(
                      setPage,
                      SortieSettings.anonymous,
                      'Rester anonyme',
                      'Ne pas publier les participants (par défaut)',
                      const Icon(Icons.visibility_off_outlined),
                    ),
                    if (TrackBackup.available) ...[
                      _settingSwitch(
                        setPage,
                        SortieSettings.backup,
                        'Sauvegarde des traces',
                        'Copie automatique dans Téléchargements/$backupFolder',
                        const Icon(Icons.save_alt),
                      ),
                      ListTile(
                        leading: const Icon(Icons.restore),
                        title: const Text('Restaurer mes traces'),
                        subtitle: const Text(
                          'Après une réinstallation : choisir le dossier '
                          'Téléchargements/$backupFolder',
                        ),
                        onTap: () async {
                          final n = await TrackBackup.restore();
                          if (!mounted || n == null) return;
                          setState(() {});
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                n == 0
                                    ? 'Aucune nouvelle trace dans ce dossier.'
                                    : '$n trace(s) remise(s) dans Mes sorties.',
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Text(
                        'Spot diffuse les sorties de façon anonyme et ne garde '
                        'aucune donnée au-delà de 7 jours : sorties publiées, '
                        'photos et positions partagées sont effacées du '
                        'serveur. Les sorties gardées restent sur ce téléphone.',
                        style: TextStyle(color: Colors.white70, height: 1.35),
                      ),
                    ),
                  ], rec: true),
                ...fold('Cartes', [
                  ListTile(
                    leading: const SpotLogo(size: 26, mono: true),
                    title: const Text('Réglages des cartes'),
                    subtitle: const Text(
                      'Cartes proposées, carte des couches, téléchargements',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await _openMapSettings();
                      setPage(() {});
                    },
                  ),
                ]),
                ...fold('Météo', [
                  ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: const Text('Choix des modèles'),
                    subtitle: Text(
                      '${modelMode.value.label} · ${modelMode.value.detail}',
                    ),
                    onTap: () async {
                      if (await showModelModePicker(ctx)) _loadGrid();
                      setPage(() {});
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.tune),
                    title: Text(
                      modelMode.value == ModelMode.pimo
                          ? 'Pays par défaut'
                          : 'Modèle météo par défaut',
                    ),
                    subtitle: Text(
                      '${selectedModel.value.name} · '
                      '${selectedModel.value.detail}',
                    ),
                    onTap: () async {
                      if (await showModelPicker(ctx)) _loadGrid();
                      setPage(() {});
                    },
                  ),
                  if (modelMode.value == ModelMode.pimo)
                    ListTile(
                      leading: const Icon(Icons.flag_outlined),
                      title: const Text('Pays utilisés'),
                      subtitle: Text(
                        [
                          for (final c in modelCountries)
                            if (enabledCountries.value.contains(c.code)) c.name,
                        ].join(', '),
                      ),
                      onTap: () async {
                        await showCountriesPicker(ctx);
                        setPage(() {});
                      },
                    )
                  else
                    ListTile(
                      leading: const Icon(Icons.checklist),
                      title: Text(
                        modelMode.value == ModelMode.auto
                            ? 'Modèles compilés'
                            : 'Modèles proposés',
                      ),
                      subtitle: Text(
                        '${enabledModelIds.value.length} sur '
                        '${weatherModels.length}'
                        '${modelMode.value == ModelMode.auto ? ' · du plus précis au moins précis' : ' · dans le bandeau et le météogramme'}',
                      ),
                      onTap: () async {
                        await showEnabledModelsPicker(ctx);
                        setPage(() {});
                      },
                    ),
                  ValueListenableBuilder<double>(
                    valueListenable: omCallsToday,
                    builder: (_, n, _) => ListTile(
                      leading: const Icon(Icons.data_usage),
                      title: Text(
                        'Appels Open-Meteo aujourd\'hui : ${n.round()} '
                        'sur 10 000',
                      ),
                      subtitle: const Text(
                        'Les données déjà chargées sont gardées et ne sont '
                        'redemandées qu\'à la sortie d\'un nouveau calcul du modèle.',
                      ),
                    ),
                  ),
                ]),
                ...fold('Sources', [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                    child: Text(
                      'Spot fonctionne avec des flux de données libres. '
                      'Les modèles les plus précis pour l\'arc alpin sont '
                      'disponibles. La limitation des modèles gratuits est la '
                      'durée de la prévision.',
                      style: TextStyle(color: Colors.white70, height: 1.35),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text(
                      'Voir tous les modèles disponibles, leur période et '
                      'leurs pas',
                    ),
                    onTap: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Theme(
                          data: _darkTheme(),
                          child: const SourcesPage(),
                        ),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.copyright),
                    title: const Text(
                      'Droits d\'auteur et conditions d\'utilisation',
                    ),
                    onTap: () => Navigator.of(ctx).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            Theme(data: _darkTheme(), child: const LegalPage()),
                      ),
                    ),
                  ),
                ]),
                ...fold('Contact', [
                  ListTile(
                    leading: const Icon(Icons.mail_outline),
                    title: const Text('Envoyer un message à Spot'),
                    subtitle: const Text('Une idée, un problème, une remarque'),
                    onTap: () => showContactDialog(ctx),
                  ),
                ]),
                if (updatesSupported)
                  ...fold('Mises à jour', [
                    FutureBuilder<String>(
                      future: installedVersion(),
                      builder: (_, snap) => ListTile(
                        leading: const Icon(Icons.system_update_outlined),
                        title: const Text('Rechercher une mise à jour'),
                        subtitle: Text(
                          snap.hasData
                              ? 'Version installée : ${snap.data}'
                              : 'Version installée : …',
                        ),
                        onTap: () => checkForUpdateManually(ctx),
                      ),
                    ),
                  ]),
                if (tutosSupported)
                  ...fold('Tuto', [
                    ListTile(
                      leading: const Icon(Icons.play_circle_outline),
                      title: const Text('Voir le tuto'),
                      subtitle: const Text(
                        'Tous les tutos à la suite, ou un seul',
                      ),
                      onTap: () => Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Theme(
                            data: _darkTheme(),
                            child: const TutoPage(),
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: homeAnimationsEnabled,
                      builder: (_, on, _) => SwitchListTile(
                        secondary: const Icon(Icons.movie_outlined),
                        title: const Text('Tuto à l\'ouverture'),
                        subtitle: const Text(
                          'Une vidéo à chaque lancement, à tour de rôle. '
                          'Toucher l\'écran ouvre la carte.',
                        ),
                        value: on,
                        onChanged: setHomeAnimationsEnabled,
                      ),
                    ),
                  ]),
                ...fold('Comptes', [
                  ValueListenableBuilder<bool>(
                    valueListenable: usageEnabled,
                    builder: (_, on, _) => SwitchListTile(
                      secondary: const Icon(Icons.bar_chart_outlined),
                      title: const Text('Compter mon utilisation'),
                      subtitle: const Text(
                        'Anonyme : un signal par jour et les plantages, '
                        'sans position ni donnée personnelle',
                      ),
                      value: on,
                      onChanged: setUsageEnabled,
                    ),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    'Sources : ${_attribution()}',
                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                ),
                // Tout en bas : conception PIMO (logo sans fond).
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                  child: Row(
                    children: [
                      const Text(
                        'Conception :',
                        style: TextStyle(fontSize: 12, color: Colors.white60),
                      ),
                      const SizedBox(width: 8),
                      Image.asset(
                        'assets/images/pimo.png',
                        height: 26,
                        semanticLabel: 'PIMO',
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Jérôme PETER',
                        style: TextStyle(fontSize: 12, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    spotCopyright,
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                ),
              ],
            ),
          ),
          _handBand(ctx, size),
        ],
      ),
    );
  }

  /// Bas des paramètres : bandeau noir, un soleil de chaque côté. Toucher
  /// un côté le choisit et ramène à la carte.
  Widget _handBand(BuildContext ctx, Size size) {
    final right = spotLayout(size);
    Widget label(String text, bool left) {
      final on = leftHanded.value == left;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _chooseHand(ctx, left),
            child: Align(
              alignment: left ? Alignment.centerLeft : Alignment.centerRight,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 16,
                  color: on ? spotYellow : Colors.white60,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final dot = right.dot;
    // Place prise par le soleil de chaque côté, marge comprise.
    final side = size.width - dot.left + 12;
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: dot.top - 12,
            bottom: 0,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black,
                border: Border(top: BorderSide(color: Colors.white24)),
              ),
            ),
          ),
          Positioned(
            left: side,
            right: side,
            top: dot.top,
            height: dot.height,
            child: Row(
              children: [label('Gaucher', true), label('Droitier', false)],
            ),
          ),
          SpotDot(
            layout: right.mirrored(size.width),
            tooltip: 'Gaucher',
            onTap: () => _chooseHand(ctx, true),
          ),
          SpotDot(
            layout: right,
            tooltip: 'Droitier',
            onTap: () => _chooseHand(ctx, false),
          ),
        ],
      ),
    );
  }

  void _chooseHand(BuildContext ctx, bool left) {
    setLeftHanded(left);
    Navigator.pop(ctx);
  }

  Future<void> _toggleRecording() async {
    if (_recorder.recording) {
      final started = _recorder.startedAt ?? DateTime.now();
      final f = await _recorder.stop();
      // La trace est rangée tout de suite dans « Mes sorties », comme une
      // sortie, pour ne jamais rester invisible sur le téléphone.
      if (f != null && !kIsWeb) {
        await SortieStore.instance.save(
          newSortie(trackFile: f.name, date: started)
            ..keep = true
            ..reminderOff = true
            ..nom =
                'Trace du ${DateFormat('d MMMM y', 'fr_FR').format(started)}',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            f == null
                ? 'Aucun point enregistré.'
                : kIsWeb
                ? 'Trace enregistrée : ${f.name}'
                : _neige
                ? 'Trace gardée dans Mes sorties.'
                : 'Trace gardée dans Mes sorties, en Spot Neige.',
          ),
        ),
      );
    } else {
      await _recorder.start();
      if (_recorder.recording) setState(() => _follow = true);
      if (kIsWeb && _recorder.recording && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 8),
            content: Text(
              'Version web : gardez la page ouverte et l\'écran allumé, '
              'sinon le navigateur arrête le GPS.',
            ),
          ),
        );
      }
    }
  }

  // ------------------------------------------------------------- Ma sortie

  /// Bouton « Ma sortie » : menu de départ, ou commandes pendant la sortie.
  Future<void> _onSortieButton() async {
    if (_recorder.recording) return _sortieRunningSheet();
    final r = await showSortieStartSheet(context);
    if (r == null || !mounted) return;
    final (choice, share) = r;
    if (choice == SortieStart.noTrack) {
      final s = newSortie()..publish = SortieSettings.publishEnabled.value;
      await _openSortieForm(s);
      return;
    }
    _wantForecast = true;
    await _recorder.start(sortie: true);
    if (!_recorder.recording) return;
    setState(() => _follow = true);
    if (share) await _startLiveShare();
  }

  Future<void> _startLiveShare() async {
    try {
      _live = await LiveShare.create();
      _live!.push(_recorder.points, force: true);
      await shareLiveLink(_live!.link);
    } catch (e) {
      _live = null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Partage de position impossible : $e')),
        );
      }
    }
    if (mounted) setState(() {});
  }

  /// Reprise après une interruption : toujours demander si le partage de
  /// position continue (ou s'il faut le lancer).
  Future<void> _askContinueShare() async {
    final live = _live;
    if (live == null && !SortieSettings.liveEnabled.value) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => recThemed(
        AlertDialog(
          title: RecTitle(
            live != null ? 'Continuer le partage ?' : 'Partager ma position ?',
            size: 20,
          ),
          content: Text(
            live != null
                ? 'Tes proches voient ta position pendant la sortie. '
                      'Continuer à la partager ?'
                : 'Tes proches pourront suivre ta position pendant la '
                      'suite de la sortie.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(live != null ? 'Arrêter le partage' : 'Non'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(live != null ? 'Continuer' : 'Partager'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || ok == null) return;
    if (live != null) {
      if (!ok) {
        _live = null;
        await live.push(_recorder.points, end: true);
        if (mounted) setState(() {});
      }
    } else if (ok && await explainLiveShare(context)) {
      await _startLiveShare();
    }
  }

  /// Retour Android pendant un enregistrement : toujours demander avant de
  /// fermer. Fermer laisse l'enregistrement continuer en arrière-plan.
  Future<void> _confirmQuit() async {
    final sortie = _recorder.sortie;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => recThemed(
        AlertDialog(
          title: const RecTitle('Fermer Spot ?', size: 20),
          content: Text(
            '${sortie ? 'Ta sortie' : 'Ta trace'} est en cours '
            'd\'enregistrement${_live != null ? ' et ta position est partagée' : ''}. '
            'Si tu fermes Spot, l\'enregistrement continue en arrière-plan '
            '(notification « Enregistrement de la trace »).',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'fin'),
              child: Text(sortie ? 'Terminer la sortie' : 'Arrêter la trace'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'fermer'),
              child: const Text('Fermer'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Rester'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'fin') {
      sortie ? await _endSortie() : await _toggleRecording();
    } else if (choice == 'fermer') {
      await _recorder.flush();
      await SystemNavigator.pop();
    }
  }

  /// Pendant la sortie : pause, fin, partage de position.
  Future<void> _sortieRunningSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xFF141414),
      builder: (ctx) => recThemed(
        SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: RecTitle('Ma sortie', size: 20),
              ),
              ListTile(
                leading: Icon(
                  _recorder.paused ? Icons.play_arrow : Icons.pause,
                  size: 30,
                ),
                title: Text(_recorder.paused ? 'Reprendre' : 'Pause'),
                onTap: () {
                  Navigator.pop(ctx);
                  _recorder.togglePause();
                  if (!_recorder.paused) _askContinueShare();
                },
              ),
              ListTile(
                leading: const Icon(Icons.stop, size: 30, color: recRed),
                title: const Text('Terminer la sortie'),
                onTap: () {
                  Navigator.pop(ctx);
                  _endSortie();
                },
              ),
              if (_live != null)
                ListTile(
                  leading: const Icon(Icons.share_location, size: 28),
                  title: const Text('Renvoyer le lien de ma position'),
                  onTap: () {
                    Navigator.pop(ctx);
                    shareLiveLink(_live!.link);
                  },
                )
              else if (SortieSettings.liveEnabled.value)
                ListTile(
                  leading: const Icon(Icons.share_location, size: 28),
                  title: const Text('Partager ma position'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (await explainLiveShare(context)) _startLiveShare();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Fin de la sortie : la trace est gardée, puis garder / publier / remplir.
  Future<void> _endSortie() async {
    final started = _recorder.startedAt ?? DateTime.now();
    final pts = List.of(_recorder.points);
    final meteo = _recorder.meteoPrevue;
    final f = await _recorder.stop();
    final live = _live;
    _live = null;
    if (live != null) await live.push(pts, end: true);
    if (!mounted) return;
    if (f == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Aucun point enregistré.')));
      return;
    }
    final c = await askEndChoice(context);
    if (!mounted) return;
    if (c == null) {
      // « Ne rien enregistrer » : la trace est effacée.
      await f.delete();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sortie effacée, rien n\'est gardé.')),
        );
      }
      return;
    }
    final s = newSortie(trackFile: f.name, date: started)
      ..keep = c.keep
      ..publish = c.publish
      ..meteoPrevue = meteo;
    await SortieStore.instance.save(s);
    if (c.fillNow) {
      await _openSortieForm(s);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Sortie gardée. Spot vous rappellera de la compléter pendant 24 h '
            '(${_neige ? '' : 'en Spot Neige, '}Paramètres > Mes sorties).',
          ),
        ),
      );
    }
  }

  Future<void> _openSortieForm(Sortie s) async {
    pickPlaceCenter = _map.camera.center;
    await Navigator.push(
      context,
      MaterialPageRoute<bool>(builder: (_) => SortieFormScreen(sortie: s)),
    );
    if (mounted) setState(() {});
  }

  /// « Mes sorties » : les sorties choisies s'affichent sur la carte
  /// (plusieurs à la fois) ; la carte se cadre sur celles qui viennent
  /// d'être ajoutées.
  Future<void> _openSorties() async {
    pickPlaceCenter = _map.camera.center;
    final pts = await Navigator.push<List<TrackPoint>>(
      context,
      MaterialPageRoute(builder: (_) => const MesSortiesScreen()),
    );
    if (pts == null || pts.isEmpty || !mounted) return;
    setState(() => _follow = false);
    _fitPoints(pts.map((p) => p.position).toList());
  }

  void _fitPoints(List<LatLng> pts) {
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      _map.move(pts.first, 13);
    } else {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.all(40),
        ),
      );
    }
  }

  /// Traces affichées : celle d'une sortie de rando ou d'un fichier, et les
  /// sorties choisies dans « Mes sorties ». Cachées hors de Spot Neige, elles
  /// reviennent avec lui.
  List<List<LatLng>> get _allShown => [
    if (_neige) ...[
      if (_shownTrack case final t?) [for (final p in t) p.position],
      for (final t in shownSorties.value.values)
        [for (final p in t) p.position],
    ],
  ];

  void _hideAllTraces() {
    shownSorties.value = {};
    setState(() => _shownTrack = null);
  }

  void _onShownSorties() {
    if (_shownRestored) {
      final ids = shownSorties.value.keys.toList();
      SharedPreferences.getInstance().then(
        (p) => p.setStringList(_kShown, ids),
      );
    }
    if (mounted) setState(() {});
  }

  /// Trace affichée : touchée (ou son étiquette), elle ouvre ses réglages.
  final _traceHit = LayerHitNotifier<String>(null);

  List<Widget> _shownTrackLayers(List<List<LatLng>> all) {
    final w = TraceStyle.width.value;
    Marker end(LatLng p, Color c) => Marker(
      point: p,
      width: 16,
      height: 16,
      child: Container(
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
        ),
      ),
    );
    return [
      GestureDetector(
        onTap: () {
          if (_traceHit.value != null) _traceSheet();
        },
        child: PolylineLayer<String>(
          hitNotifier: _traceHit,
          // Zone de toucher plus large que la trace, pour le doigt.
          minimumHitbox: 18,
          polylines: [
            for (final pts in all)
              if (pts.length > 1)
                Polyline(
                  points: pts,
                  color: Color(TraceStyle.color.value),
                  strokeWidth: w,
                  borderColor: Colors.white70,
                  borderStrokeWidth: w >= 4 ? 1.5 : 0,
                  hitValue: 'trace',
                ),
          ],
        ),
      ),
      MarkerLayer(
        markers: [
          for (final pts in all)
            if (pts.length == 1)
              // Sortie sans trace : son sommet.
              Marker(
                point: pts.first,
                width: 36,
                height: 36,
                alignment: Alignment.topCenter,
                child: const Icon(Icons.location_on, color: recRed, size: 36),
              )
            else if (TraceStyle.ends.value && pts.isNotEmpty) ...[
              end(pts.first, const Color(0xFF43A047)),
              end(pts.last, recRed),
            ],
        ],
      ),
    ];
  }

  Future<void> _traceSheet() async {
    await showTraceStyleSheet(
      context,
      onCenter: () {
        final all = [for (final t in _allShown) ...t];
        if (all.isEmpty) return;
        setState(() => _follow = false);
        _fitPoints(all);
      },
      onHide: _hideAllTraces,
    );
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- Bandeau

  static const _searchBarHeight = 44.0;

  /// Barre du temps : largeur des flèches, marge du curseur à chaque bout.
  static const _barArrowWidth = 38.0;
  static const _barInset = 18.0;

  /// Côté de la zone à toucher des boutons actualiser et masquer.
  static const _bandButtonSize = 44.0;

  /// Hauteur de la ligne des crédits, tout en bas du bandeau.
  static const _attributionHeight = 14.0;

  /// Bandeau du bas : une ligne par flux affiché, avec sa légende et la
  /// source ou le modèle utilisé.
  Widget _legendBand(BuildContext context, SpotLayout spot, Size size) {
    final rows = <Widget>[
      if (_place case final pl?)
        _bandRow(
          title: pl.name,
          source: pl.detail,
          onClose: () => setState(() => _place = null),
          child: PlaceButtons(
            onGram: () => _showWeather(pl.point, title: pl.name),
            on3d: meteo3dAvailable ? () => _show3d(pl) : null,
            onFace: faces3dAvailable ? () => _showFace(pl) : null,
          ),
        ),
      if (_wField != null) _gridRow(),
      if (_balises) _balisesRow(),
      if (_avalanche) _avalancheRow(),
      if (_slopes)
        _bandRow(
          title: 'Pentes > 30°',
          source: 'IGN · swisstopo · TINITALY (Italie, zoom ≥ 10)',
          opacityId: 'slopes',
          onClose: () {
            setState(() => _slopes = false);
            _savePrefs();
          },
          child: const SlopeLegend(),
        ),
      if (_outings)
        _bandRow(
          title: 'Sorties ski de rando',
          source: 'camptocamp.org, skitour.fr (traces), gipfelbuch.ch…',
          busy: _outingLoading || _spotLoading,
          onClose: () => _setOutings(false),
          child: Text(
            [
              _outingMsg ?? 'Chargement des sorties…',
              // Sorties publiées par les utilisateurs de Spot (pastille noire).
              if (_spotList.isNotEmpty)
                '${_spotList.length} sorties Spot (pastille noire)'
              else if (_spotMsg != null && _spotMsg!.contains('indisponibles'))
                'sorties Spot indisponibles',
            ].join(' · '),
            style: const TextStyle(fontSize: 12),
          ),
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
      if (_huts)
        _bandRow(
          title: 'Refuges et cabanes',
          source: 'refuges.info · camptocamp.org',
          busy: _hutLoading,
          onClose: () => _setHuts(false),
          child: Column(
            children: [
              Text(
                _hutList.isEmpty
                    ? _hutMsg ?? 'Chargement des refuges…'
                    : '$_visibleHuts refuges · '
                          '${_hutMsg ?? 'touchez-en un pour sa fiche'}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 4),
              HutLegend(water: _safeZoom() >= _waterZoom),
            ],
          ),
        ),
    ];
    final bottomPad = 2 + MediaQuery.paddingOf(context).bottom;
    // Espace entre la barre de recherche et les crédits, pour que la barre
    // soit centrée sur le logo soleil (téléphone, clavier fermé).
    final alignGap =
        _isWide(size) || MediaQuery.viewInsetsOf(context).bottom > 0
        ? 0.0
        : math.max(
            0.0,
            size.height -
                bottomPad -
                _attributionHeight -
                _searchBarHeight / 2 -
                spot.dot.center.dy,
          );
    // Le point jaune (logo) est intégré au bandeau, à droite : le bandeau
    // monte au moins jusqu'à lui et le contenu s'arrête avant.
    // Bandeau noir, texte clair (comme la barre de recherche).
    final dark = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: spotYellow,
        brightness: Brightness.dark,
        surface: Colors.black,
      ),
    );
    return Theme(
      data: dark,
      child: Material(
        color: Colors.black,
        elevation: 6,
        textStyle: const TextStyle(color: Colors.white),
        child: ConstrainedBox(
          // Grand écran : le bandeau prend juste la hauteur de son contenu,
          // la carte garde tout le reste de la fenêtre.
          constraints: BoxConstraints(
            minHeight: _isWide(MediaQuery.sizeOf(context))
                ? 0
                : size.height - spot.dot.top + 12,
          ),
          child: Padding(
            padding: leftHanded.value
                ? EdgeInsets.fromLTRB(spot.dot.right + 10, 4, 10, bottomPad)
                : EdgeInsets.fromLTRB(
                    10,
                    4,
                    size.width - spot.dot.left + 10,
                    bottomPad,
                  ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(height: 6, color: Colors.white24),
                  rows[i],
                ],
                // Barre de recherche des lieux, sur la ligne du logo soleil.
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: PlaceSearchBar(
                    place: _place,
                    onSelected: _searchPlace,
                    height: _searchBarHeight,
                    near: () => _map.camera.center,
                  ),
                ),
                SizedBox(height: alignGap),
                // Crédits tout en bas.
                SizedBox(
                  height: _attributionHeight,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        _attribution(),
                        style: const TextStyle(
                          fontSize: 9,
                          color: Colors.white54,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bandRow({
    required String title,
    required String source,
    required Widget child,
    List<(String, String)>? sources,
    String? sourceValue,
    ValueChanged<String>? onSource,
    VoidCallback? onClose,
    VoidCallback? onRefresh,
    bool busy = false,
    Widget? extra,
    String? opacityId,
    (String, InfoSections)? info,
  }) {
    // De part et d'autre du titre, la même largeur : il reste centré, avec ou
    // sans bouton.
    Widget side(Widget? button) => SizedBox(
      width: _bandButtonSize,
      height: _bandButtonSize,
      child: button,
    );
    return DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              side(
                busy
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : onRefresh == null
                    ? null
                    : _roundBandButton(
                        Icons.refresh,
                        'Actualiser',
                        onRefresh,
                        filled: true,
                      ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: sources == null || onSource == null
                              ? Text(
                                  source,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.white60,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : _sourceMenu(
                                  source,
                                  sources,
                                  sourceValue,
                                  onSource,
                                ),
                        ),
                        if (opacityId != null) ...[
                          const SizedBox(width: 8),
                          _opacitySlider(opacityId),
                        ],
                        if (info != null)
                          _bandIcon(
                            Icons.info_outline,
                            'Fonctionnement et sources',
                            () => showInfo(
                              context,
                              title: info.$1,
                              sections: info.$2,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              side(
                onClose == null
                    ? null
                    : _roundBandButton(Icons.close, 'Masquer', onClose),
              ),
            ],
          ),
          ?extra,
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
        ],
      ),
    );
  }

  /// Petit menu déroulant des sources d'une couche.
  Widget _sourceMenu(
    String label,
    List<(String, String)> sources,
    String? value,
    ValueChanged<String> onSource,
  ) => PopupMenuButton<String>(
    tooltip: 'Choisir la source',
    initialValue: value,
    onSelected: onSource,
    itemBuilder: (_) => [
      for (final (id, name) in sources)
        CheckedPopupMenuItem(
          value: id,
          checked: id == value,
          child: Text(name),
        ),
    ],
    child: Container(
      padding: const EdgeInsets.fromLTRB(6, 1, 2, 1),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white38),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 18, color: Colors.white70),
        ],
      ),
    ),
  );

  /// Curseur compact de transparence d'une couche.
  Widget _opacitySlider(String id) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.opacity, size: 15, color: Colors.white70),
      SizedBox(
        width: 74,
        height: 28,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: Colors.white,
            inactiveTrackColor: Colors.white24,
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

  /// Bouton bien visible au bout d'une ligne du bandeau : rond blanc plein
  /// ([filled]) ou cercle à contour jaune, comme les flèches du temps.
  static Widget _roundBandButton(
    IconData icon,
    String tip,
    VoidCallback onTap, {
    bool filled = false,
  }) => IconButton(
    tooltip: tip,
    padding: EdgeInsets.zero,
    onPressed: onTap,
    icon: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? Colors.white : null,
        border: filled ? null : Border.all(color: spotYellow, width: 1.5),
      ),
      child: Icon(icon, size: 23, color: filled ? Colors.black : spotYellow),
    ),
  );

  /// Flèche du temps dans un cercle, grisée au bout de la période.
  static Widget _circled(IconData icon, bool enabled) {
    final color = enabled ? spotYellow : Colors.white24;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
      child: Icon(icon, size: 26, color: color),
    );
  }

  /// Barre du temps : une flèche de chaque côté avance ou recule d'un cran.
  /// La flèche gauche écarte aussi le curseur du bord de l'écran, d'où part
  /// le geste « retour » d'Android.
  Widget _timeBar(List<DateTime> times, bool daily, DateFormat fmt) {
    final n = times.length;
    final radar = _steps.where((s) => s.radar).length;
    final estimate = _steps.where((s) => s.estimate).length;
    Widget arrow(IconData icon, String tip, int step) {
      final h = _gridHour + step;
      return IconButton(
        tooltip: tip,
        constraints: const BoxConstraints.tightFor(
          width: _barArrowWidth,
          height: 44,
        ),
        padding: EdgeInsets.zero,
        onPressed: h < 0 || h >= n
            ? null
            : () {
                _setHour(h);
                _keepBanner();
              },
        icon: _circled(icon, h >= 0 && h < n),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            arrow(Icons.chevron_left, 'Reculer d\'un cran', -1),
            Expanded(
              child: SizedBox(
                height: 44,
                // Bouton du curseur agrandi (×1,7) pour le doigt.
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 6,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 17,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 26,
                    ),
                    showValueIndicator: ShowValueIndicator.onDrag,
                  ),
                  // Sans « divisions » : les crans du radar et de la
                  // prévision n'ont pas la même largeur.
                  child: Slider(
                    value: timePosition(
                      _gridHour.clamp(0, n - 1),
                      n,
                      radar,
                      estimate,
                    ),
                    label: fmt.format(times[_gridHour.clamp(0, n - 1)]),
                    semanticFormatterCallback: (_) =>
                        fmt.format(times[_gridHour.clamp(0, n - 1)]),
                    padding: const EdgeInsets.symmetric(horizontal: _barInset),
                    onChanged: (v) =>
                        _setHour(timeIndexAt(v, n, radar, estimate)),
                    onChangeStart: (_) {
                      _scrubHide?.cancel();
                      setState(() => _scrubbing = true);
                    },
                    onChangeEnd: (_) => _keepBanner(),
                  ),
                ),
              ),
            ),
            arrow(Icons.chevron_right, 'Avancer d\'un cran', 1),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _barArrowWidth),
          child: TimeTicks(
            times: times,
            daily: daily,
            inset: _barInset,
            current: _gridHour,
            radarCount: radar,
            estimateCount: estimate,
          ),
        ),
      ],
    );
  }

  Widget _gridRow() {
    final g = _grid;
    final f = _wField!;
    if (f == WeatherField.snowDepth) {
      return ListenableBuilder(
        listenable: Listenable.merge([satelliteStatus, _snowMaps]),
        builder: (_, _) => _snowRow(),
      );
    }
    if (f == WeatherField.freshSnow) {
      return ListenableBuilder(
        listenable: _snowMaps,
        builder: (_, _) => _freshSnowRow(),
      );
    }
    final daily = f == WeatherField.sunshine;
    final fmt = DateFormat(daily ? 'EEE d MMM' : 'EEE d · HH:mm', 'fr_FR');
    final model = switch (f) {
      WeatherField.sunshine => _dailyModel.name,
      // Isobares et orages : le modèle automatique a pu prendre le relais.
      _ when _radarShown => _shownStep!.grid.model.name,
      _ => g?.model.name ?? selectedModel.value.name,
    };
    final modelChoices = [for (final m in enabledModels) (m.id, m.name)];
    final (
      List<(String, String)> sources,
      String sourceValue,
      ValueChanged<String> onSource,
    ) = switch (f) {
      WeatherField.sunshine => (
        modelChoices,
        _dailyModel.id,
        (String id) {
          setState(() => _dailyModel = modelById(id));
          _savePrefs();
          _loadGrid();
        },
      ),
      _ => (
        modelChoices,
        selectedModel.value.id,
        (String id) async {
          await setSelectedModel(modelById(id));
          if (mounted) setState(() {});
          _loadGrid();
        },
      ),
    };
    final times = _times;
    final when = times.isNotEmpty ? ' · ${fmt.format(times[_gridHour])}' : '';
    return _bandRow(
      title: '${_fluxInfo(f.name).$1}$when',
      source: model,
      sources: sources,
      sourceValue: sourceValue,
      onSource: onSource,
      busy: _gridLoading,
      onRefresh: _loadGrid,
      opacityId: f.name,
      onClose: () => _setField(null),
      extra: Column(
        children: [
          if (_gridError != null)
            Text(
              _gridError!,
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
            ),
          if (times.length > 1) _timeBar(times, daily, fmt),
          if (_radarShown && _grid!.times.isEmpty)
            const Text(
              'Radar seul : sans prévision, pluie et neige ne sont pas '
              'distinguées.',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          if (_radarShown && radarPartial(_shownGrid!.$1))
            const Text(
              'Zone grise : hors de portée du radar (l\'Italie ne le partage '
              'pas). La prévision, elle, couvre toute la carte.',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
        ],
      ),
      child: WeatherLegend(field: f),
    );
  }

  /// Bandeau de la neige fraîche : le jour, puis la légende.
  Widget _freshSnowRow() {
    final f = _snowMaps.fresh;
    final fmt = DateFormat('EEE d MMM', 'fr_FR');
    final day = f?.days[_gridHour.clamp(0, f.days.length - 1)];
    final now = DateTime.now();
    final past =
        day != null && day.isBefore(DateTime(now.year, now.month, now.day));
    final String text;
    if (f == null) {
      text = _snowMaps.loading
          ? 'Lecture de la carte…'
          : 'Pas de carte pour l\'instant.';
    } else if (past) {
      text = 'Alpes. Jour passé : prévision de ce jour-là, pas une mesure.';
    } else {
      final at = DateFormat('EEE d à HH:mm', 'fr_FR').format(f.computedAt);
      text = 'Alpes, prévision du $at.';
    }
    return _bandRow(
      title: 'Neige fraîche${day == null ? '' : ' · ${fmt.format(day)}'}',
      source: 'MétéoSuisse',
      busy: _snowMaps.loading,
      onRefresh: () => _loadSnowMap(force: true),
      opacityId: WeatherField.freshSnow.name,
      info: ('Neige fraîche', freshSnowInfo),
      onClose: () => _setField(null),
      extra: Column(
        children: [
          if (f != null && f.days.length > 1) _timeBar(f.days, true, fmt),
          Text(text, style: const TextStyle(fontSize: 12)),
          if (_snowMaps.failed)
            Text(
              'Carte de neige injoignable, réessayez plus tard.',
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
            ),
        ],
      ),
      child: const WeatherLegend(field: WeatherField.freshSnow),
    );
  }

  /// Bouton du bandeau de la neige. [colors] : fond en dégradé, aux couleurs de
  /// la carte ; un contour blanc montre alors le choix.
  Widget _snowChip(
    String label,
    bool selected,
    ValueChanged<bool> onSelected, {
    List<Color>? colors,
    Widget? leading,
  }) {
    final text = Text(
      label,
      style: TextStyle(
        fontSize: 12,
        color: colors == null ? null : Colors.white,
        fontWeight: colors == null ? null : FontWeight.bold,
        shadows: colors == null
            ? null
            : const [Shadow(blurRadius: 3), Shadow(blurRadius: 3)],
      ),
    );
    final chip = FilterChip(
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      // Dans l'appli, boutons resserrés pour tenir sur deux lignes.
      padding: kIsWeb ? null : const EdgeInsets.symmetric(horizontal: 4),
      labelPadding: kIsWeb ? null : const EdgeInsets.symmetric(horizontal: 4),
      color: colors == null
          ? null
          : const WidgetStatePropertyAll(Colors.transparent),
      checkmarkColor: colors == null ? null : Colors.white,
      side: colors == null
          ? null
          : BorderSide(
              color: selected ? Colors.white : Colors.transparent,
              width: 2,
            ),
      label: leading == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [leading, const SizedBox(width: 6), text],
            ),
      selected: selected,
      onSelected: onSelected,
    );
    return colors == null
        ? chip
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              gradient: LinearGradient(colors: colors),
            ),
            // La puce peint sinon un fond opaque sur le dégradé.
            child: Theme(
              data: Theme.of(context).copyWith(canvasColor: Colors.transparent),
              child: chip,
            ),
          );
  }

  void _setSnowView(SnowView v) {
    if (v == _snowView) return;
    setState(() => _snowView = v);
    _savePrefs();
    _loadSnowMap();
    _reviewSatellite();
  }

  /// Boutons de la hauteur de neige. Dans l'appli, deux lignes au plus : les
  /// hauteurs et la skiabilité, puis le satellite et les stations, réduites
  /// si l'écran est trop étroit.
  Widget _snowChips() {
    Widget view(SnowView v) => _snowChip(
      v.label,
      v == _snowView,
      (_) => _setSnowView(v),
      colors: switch (v) {
        SnowView.zones => skiColors,
        SnowView.satellite => const [satelliteSnowColor, satelliteSnowColor],
        _ => null,
      },
    );
    final lines = [
      [
        view(SnowView.depth),
        view(SnowView.zones),
        if (_snowMaps.slfAllowed || _snowView == SnowView.relative)
          view(SnowView.relative),
      ],
      [
        view(SnowView.satellite),
        if (slfAvailable)
          _snowChip('Stations SLF', _slfOn, (v) {
            setState(() => _slfOn = v);
            _savePrefs();
            if (v) _loadSlf();
          }, leading: const SwissFlag()),
      ],
    ];
    if (kIsWeb) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [for (final l in lines) ...l],
      );
    }
    return Column(
      children: [
        for (final (i, l) in lines.indexed) ...[
          if (i > 0) const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (k, chip) in l.indexed) ...[
                  if (k > 0) const SizedBox(width: 6),
                  chip,
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Bandeau de la hauteur de neige : le choix de la vue, les stations, puis
  /// la date des données. La hauteur relative dépend des cartes du SLF, qui
  /// peuvent être coupées à distance.
  Widget _snowRow() {
    final satellite = _snowView == SnowView.satellite;
    final (String text, bool zoomIn, bool failed) = satellite
        ? _satelliteText()
        : _snowMapText();
    final far =
        satellite && !zoomIn && _safeZoom().round() < satelliteDetailZoom;
    return _bandRow(
      title: 'Hauteur de neige',
      source: switch (_snowView) {
        SnowView.satellite => 'Neige ou sol nu',
        SnowView.relative => 'SLF',
        SnowView.zones => _snowMaps.alps?.credits ?? 'MétéoSuisse',
        SnowView.depth =>
          _snowMaps.slfDepth == null ? 'MétéoSuisse' : 'SLF, MétéoSuisse',
      },
      busy: satellite ? satelliteStatus.loading : _snowMaps.loading,
      onRefresh: satellite
          ? () => _refreshSatellite(
              satelliteStatus.tilesIn(_map.camera.visibleBounds, _safeZoom()),
            )
          : () => _loadSnowMap(force: true),
      opacityId: WeatherField.snowDepth.name,
      info: (_snowView.label, snowInfo(_snowView)),
      onClose: () => _setField(null),
      extra: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _snowChips(),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (zoomIn) ...[
                const Icon(Icons.zoom_in, size: 18, color: Color(0xFFFFD54F)),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: zoomIn ? 13 : 12,
                    fontWeight: zoomIn ? FontWeight.bold : null,
                    color: zoomIn ? const Color(0xFFFFD54F) : null,
                  ),
                ),
              ),
            ],
          ),
          if (far)
            const Text(
              'Carte simplifiée : pentes à l\'ombre estimées. Zoomez pour le '
              'détail.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
          if (failed)
            Text(
              satellite
                  ? 'Images satellite injoignables, réessayez plus tard.'
                  : 'Carte de neige injoignable, réessayez plus tard.',
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
            ),
        ],
      ),
      child: switch (_snowView) {
        SnowView.satellite => const SatelliteSnowLegend(),
        SnowView.relative => const RelativeSnowLegend(),
        SnowView.zones => const SkiLegend(),
        SnowView.depth => const WeatherLegend(field: WeatherField.snowDepth),
      },
    );
  }

  /// Dates des images satellite : texte, faut-il zoomer, échec.
  (String, bool, bool) _satelliteText() {
    final zoom = _safeZoom(), failed = satelliteStatus.failed;
    if (zoom.round() < satelliteMinZoom) {
      return ('Zoomez pour afficher la vue satellite.', true, failed);
    }
    final dates = satelliteStatus.datesIn(_map.camera.visibleBounds, zoom);
    final fmt = DateFormat('d MMM', 'fr_FR');
    final text = dates == null
        ? (satelliteStatus.loading
              ? 'Lecture des images satellite…'
              : 'Pas d\'image sans nuage ces 30 derniers jours.')
        : dates.$1 == dates.$2
        ? 'Image du ${fmt.format(dates.$2)}'
        : 'Images du ${fmt.format(dates.$1)} au ${fmt.format(dates.$2)}, '
              'selon les nuages';
    return (text, false, failed);
  }

  (String, bool, bool) _snowMapText() {
    final relative = _snowView == SnowView.relative;
    final r = relative
        ? _snowMaps.slfRelative
        : _snowView == SnowView.zones
        ? _snowMaps.alps
        : _snowMaps.slfDepth ?? _snowMaps.alps;
    if (r == null) {
      final text = _snowMaps.loading
          ? 'Lecture de la carte…'
          : relative
          ? 'Pas de carte de hauteur relative pour l\'instant.'
          : 'Pas de carte pour l\'instant.';
      return (text, false, _snowMaps.failed);
    }
    final at = DateFormat('EEE d MMM à HH:mm', 'fr_FR').format(r.validAt);
    if (_snowView == SnowView.zones) {
      return (
        r.ski.isEmpty
            ? 'Pas de skiabilité pour l\'instant.'
            : 'Note de 0 à 5 selon l\'épaisseur de neige. $at. Touchez une '
                  'zone pour les hauteurs par altitude.',
        false,
        _snowMaps.failed,
      );
    }
    return (
      relative
          ? 'Suisse, $at. 100 % = moyenne 1991-2020 du même jour.'
          : _snowMaps.slfDepth == null
          ? 'Alpes, $at : estimation du modèle'
                '${r.bulletins.isEmpty ? '' : ', corrigée en France par les bulletins'}.'
          : 'Suisse, $at. Ailleurs, estimation du modèle.',
      false,
      _snowMaps.failed,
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
              style: TextStyle(color: Colors.red.shade300, fontSize: 12),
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
    final base = _viewLayer.attribution;
    final parts = <String>[base];
    final ov = overlaysFor(_viewLayer.id)
        .where((o) => _overlayIds.contains(o.id));
    if (ov.any((o) => o.id.startsWith('otm'))) {
      parts.add('Chemins : waymarkedtrails.org');
    }
    final swissOv = ov.any((o) => o.id.startsWith('ch'));
    if ((swissOv || _slopes) && !base.contains('swisstopo')) {
      parts.add('© swisstopo');
    }
    if (_slopes && !base.contains('IGN')) parts.add('© IGN');
    if (_slopes) parts.add(tinitalyAttribution);
    if (_wField == WeatherField.snowDepth && _slfOn) parts.add(slfAttribution);
    if (_satelliteOn) {
      parts.add(satelliteSnowAttribution);
    } else if (_wField == WeatherField.freshSnow) {
      parts.add('Neige fraîche : MétéoSuisse');
    } else if (_wField == WeatherField.snowDepth) {
      parts.add(switch (_snowMaps.alps) {
        // La carte en couleur n'utilise pas les stations du SLF.
        final a? when _snowView == SnowView.zones =>
          'Hauteur de neige : ${a.credits}',
        final a? =>
          '$snowMapsAttribution'
              '${_snowMaps.slfAllowed ? ', SLF' : ''}'
              '${a.bulletins.isEmpty ? '' : ', Météo-France'}',
        null => snowMapsAttribution,
      });
    } else if (_wField != null) {
      parts.add('Météo : Open-Meteo.com');
    }
    if (_balises) parts.add(windStationsAttribution);
    if (_steps.isNotEmpty) parts.add(radarAttribution);
    if (_avalanche) parts.add('Avalanches : EAWS');
    if (_webcams) parts.add('Webcams : Windy.com');
    if (_huts) parts.add(hutsAttribution);
    if (_outings) parts.add(outingsAttribution);
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final pos = _recorder.lastPosition;
    final stats = TrackStats(_recorder.points);
    final zoom = _safeZoom();
    final screen = MediaQuery.sizeOf(context);
    final wide = _isWide(screen);
    // Sur grand écran, la carte occupe la place laissée par le panneau.
    final size = wide && _panelOpen
        ? Size(screen.width - _panelWidth, screen.height)
        : screen;
    final spot = handLayout(size);
    final left = leftHanded.value;
    return PopScope(
      // Pendant un enregistrement, le retour Android demande avant de fermer.
      canPop: !_recorder.recording,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmQuit();
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: wide || !left ? null : _drawer(context),
        endDrawer: wide || left ? null : _drawer(context),
        body: _withPanel(
          context,
          wide,
          Stack(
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
                        : const ColorFilter.mode(
                            Colors.transparent,
                            BlendMode.dst,
                          ),
                    child: TileLayer(
                      key: ValueKey(_viewLayer.id),
                      tileProvider: OfflineTileProvider(_viewLayer.id),
                      urlTemplate: _viewLayer.urlTemplate,
                      maxNativeZoom: _viewLayer.maxNativeZoom,
                      userAgentPackageName: _ua,
                    ),
                  ),
                  for (final o in overlaysFor(_viewLayer.id))
                    if (_overlayIds.contains(o.id))
                      TileLayer(
                        key: ValueKey(o.id),
                        tileProvider: OfflineTileProvider(o.id),
                        urlTemplate: o.urlTemplate,
                        maxNativeZoom: o.maxNativeZoom,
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
                  if (_satelliteOn)
                    Opacity(
                      opacity: _op(WeatherField.snowDepth.name),
                      child: TileLayer(
                        key: ValueKey('satellite_$satelliteGeneration'),
                        tileProvider: _satelliteSnow,
                        urlTemplate: 'copernicus://{z}/{x}/{y}',
                        minZoom: satelliteMinZoom - 0.5,
                        minNativeZoom: satelliteMinZoom,
                        maxNativeZoom: satelliteMaxNativeZoom,
                        // Une carte gardée remplacée par une plus récente ne
                        // disparaît pas entre les deux.
                        tileDisplay: const TileDisplay.fadeIn(
                          reloadStartOpacity: 1,
                        ),
                        // Tuiles lourdes : seulement la zone à l'écran, et
                        // une fois la carte arrêtée.
                        panBuffer: 0,
                        tileUpdateTransformer: _afterMove,
                        userAgentPackageName: _ua,
                      ),
                    ),
                  if (_wField == WeatherField.snowDepth && !_satelliteOn)
                    ListenableBuilder(
                      listenable: _snowMaps,
                      builder: (_, _) {
                        if (_snowView == SnowView.zones) {
                          final zones = _snowMaps.zones, a = _snowMaps.alps;
                          return zones == null || a == null
                              ? const SizedBox.shrink()
                              : SnowZonesLayer(
                                  zones: zones,
                                  ski: a.ski,
                                  opacity: _op(WeatherField.snowDepth.name),
                                );
                        }
                        final kind = _snowView == SnowView.relative
                            ? SnowMapKind.relative
                            : SnowMapKind.depth;
                        if (!_snowMaps.ready(kind)) {
                          return const SizedBox.shrink();
                        }
                        return Opacity(
                          opacity: _op(WeatherField.snowDepth.name),
                          child: TileLayer(
                            key: ValueKey(
                              'neige_${kind.name}_${_snowMaps.generation}',
                            ),
                            tileProvider: _snowTiles[kind],
                            urlTemplate: 'neige://{z}/{x}/{y}',
                            maxNativeZoom: 13,
                            userAgentPackageName: _ua,
                          ),
                        );
                      },
                    ),
                  if (_wField == WeatherField.freshSnow)
                    ListenableBuilder(
                      listenable: _snowMaps,
                      builder: (_, _) => !_snowMaps.ready(SnowMapKind.fresh)
                          ? const SizedBox.shrink()
                          : Opacity(
                              opacity: _op(WeatherField.freshSnow.name),
                              child: TileLayer(
                                key: ValueKey(
                                  'fraiche_${_snowMaps.generation}',
                                ),
                                tileProvider: _snowTiles[SnowMapKind.fresh],
                                // Le jour dans l'adresse : les tuiles se
                                // redessinent sans disparaître entre deux.
                                urlTemplate: 'fraiche://$_gridHour/{z}/{x}/{y}',
                                tileDisplay: const TileDisplay.fadeIn(
                                  reloadStartOpacity: 1,
                                ),
                                maxNativeZoom: 13,
                                userAgentPackageName: _ua,
                              ),
                            ),
                    ),
                  if (_shownGrid case final shown?)
                    ...weatherMapLayers(
                      shown.$1,
                      shown.$2,
                      image: _gridImg,
                      // Couches lissées : valeurs écrites seulement pour la
                      // température.
                      labels: _grid!.field == WeatherField.temperature,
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
                    // Italie : pente TINITALY (INGV), visible à partir du zoom 10.
                    Opacity(
                      opacity: _op('slopes'),
                      child: TileLayer(
                        tileProvider: _italySlopes,
                        urlTemplate: 'tinitaly://{z}/{x}/{y}',
                        minZoom: 10,
                        minNativeZoom: 10,
                        maxNativeZoom: 14,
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
                          key: ValueKey('labels_${_viewLayer.id}'),
                          tileProvider: OfflineTileProvider(_viewLayer.id),
                          urlTemplate: _viewLayer.urlTemplate,
                          maxNativeZoom: _viewLayer.maxNativeZoom,
                          userAgentPackageName: _ua,
                        ),
                      ),
                    ),
                  if (_wField == WeatherField.snowDepth && _slfOn)
                    ..._slfLayers(),
                  if (_balises && _windStations.isNotEmpty)
                    WindStationsLayer(
                      stations: _windStations,
                      onTap: (s) => showWindStation(context, s),
                    ),
                  if (_allShown case final all when all.isNotEmpty)
                    ..._shownTrackLayers(all),
                  if (_huts) _hutLayer(zoom),
                  if (_outings) ..._outingLayers(),
                  if (_spotOutings) ..._spotOutingLayers(),
                  if (_webcams)
                    MarkerLayer(
                      markers: [
                        for (final w in _webcamList)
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
                                  border: Border.all(
                                    color: Colors.indigo,
                                    width: 2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      blurRadius: 3,
                                      color: Colors.black26,
                                    ),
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
                  // Trace en cours d'enregistrement, au-dessus des couches météo
                  // et des sorties, juste sous la position.
                  if (_recorder.points.isNotEmpty) ..._liveTrackLayers(pos),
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
                      if (_place case final pl?)
                        Marker(
                          point: pl.point,
                          width: 120,
                          height: 52,
                          child: GestureDetector(
                            onTap: () => _showWeather(pl.point, title: pl.name),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1565C0),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: Colors.white,
                                      width: 4,
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        blurRadius: 5,
                                        color: Colors.black38,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.9),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    pl.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0D47A1),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      // Sous le nom du lieu : météogramme et 3D, 10 secondes.
                      if (_place case final pl?)
                        Marker(
                          point: pl.point,
                          width: faces3dAvailable ? 130 : 100,
                          height: 62,
                          alignment: Alignment.bottomCenter,
                          child: IgnorePointer(
                            ignoring: !_placeActions,
                            child: AnimatedOpacity(
                              opacity: _placeActions ? 1 : 0,
                              duration: const Duration(milliseconds: 400),
                              child: Padding(
                                padding: const EdgeInsets.only(top: 24),
                                child: Center(
                                  child: PlaceActions(
                                    onGram: () =>
                                        _showWeather(pl.point, title: pl.name),
                                    on3d: meteo3dAvailable
                                        ? () => _show3d(pl)
                                        : null,
                                    onFace: faces3dAvailable
                                        ? () => _showFace(pl)
                                        : null,
                                  ),
                                ),
                              ),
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
                      if (_allShown case final all when all.isNotEmpty)
                        InputChip(
                          avatar: const Icon(Icons.route, size: 18),
                          label: Text(
                            all.length > 1
                                ? '${all.length} traces affichées'
                                : 'Trace affichée',
                          ),
                          onPressed: _traceSheet,
                          onDeleted: _hideAllTraces,
                        ),
                      if (_webcams && windyKeyNeeded)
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
              if (_scrubbing && _times.isNotEmpty)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      // La marge autour du cadre absorbe les appuis à côté
                      // des flèches : ils choisissaient un lieu sur la carte.
                      child: Center(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {},
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: _timeBanner(),
                          ),
                        ),
                      ),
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
                onTap: () => wide
                    ? setState(() => _panelOpen = !_panelOpen)
                    : left
                    ? _scaffoldKey.currentState?.openDrawer()
                    : _scaffoldKey.currentState?.openEndDrawer(),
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
                      child: Center(child: _recPill(stats)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pastille noire en haut de la carte pendant l'enregistrement : REC
  /// (ou Pause), durée, distance, dénivelé. Un appui ouvre les commandes.
  Widget _recPill(TrackStats stats) {
    final sortie = !kIsWeb && SortieSettings.enabled.value;
    final paused = _recorder.paused;
    return Material(
      color: Colors.black.withValues(alpha: 0.85),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: sortie ? _sortieRunningSheet : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RecIcon(size: 16, recording: true, paused: paused),
              const SizedBox(width: 8),
              Text(
                paused ? 'Pause' : 'REC',
                style: TextStyle(
                  color: paused ? Colors.white : recRed,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${fmtDuration(_recorder.activeDuration)} · '
                '${(stats.distanceMeters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km · '
                '+${stats.ascent.round()} m',
                style: const TextStyle(
                  color: Colors.white70,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
              if (_live != null)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.share_location,
                    size: 16,
                    color: spotYellow,
                  ),
                ),
              IconTheme(
                data: const IconThemeData(color: Colors.white),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _bandIcon(
                      paused ? Icons.play_arrow : Icons.pause,
                      paused ? 'Reprendre' : 'Pause',
                      _recorder.togglePause,
                    ),
                    _bandIcon(
                      Icons.stop,
                      'Terminer',
                      sortie ? _endSortie : _toggleRecording,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Grand écran : carte et panneau du volet (s'il est ouvert), à droite ou,
  /// pour un gaucher, à gauche.
  Widget _withPanel(BuildContext context, bool wide, Widget map) {
    if (!wide) return map;
    return Row(
      children: [
        if (_panelOpen && leftHanded.value) _drawer(context, persistent: true),
        Expanded(child: map),
        if (_panelOpen && !leftHanded.value) _drawer(context, persistent: true),
      ],
    );
  }

  /// Rectangle noir avec la date et l'heure des données affichées.
  Widget _timeBanner() {
    final f = _wField;
    final daily = f == WeatherField.sunshine || f == WeatherField.freshSnow;
    final times = _times;
    final t = times[_gridHour.clamp(0, times.length - 1)];
    final text = DateFormat(
      daily ? 'EEEE d MMMM' : 'EEEE d MMMM · HH:mm',
      'fr_FR',
    ).format(t);
    Widget arrow(IconData icon, int step) {
      final h = _gridHour + step;
      final ok = h >= 0 && h < times.length;
      return IconButton(
        // Zone à toucher de 48 (40 avant, +20 %), plus large que le cercle.
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        padding: EdgeInsets.zero,
        onPressed: ok
            ? () {
                _setHour(h);
                _keepBanner();
              }
            : null,
        icon: _circled(icon, ok),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: spotYellow, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrow(Icons.chevron_left, -1),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text[0].toUpperCase() + text.substring(1),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_steps.isNotEmpty)
                  Text(
                    switch (_shownStep!.source) {
                      PrecipSource.radar => 'Radar (mesuré)',
                      PrecipSource.estimate => 'Radar prolongé (estimation)',
                      PrecipSource.forecast => 'Prévision',
                    },
                    style: TextStyle(
                      color: switch (_shownStep!.source) {
                        PrecipSource.radar => radarColor,
                        PrecipSource.estimate => radarEstimateColor,
                        PrecipSource.forecast => Colors.white70,
                      },
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            arrow(Icons.chevron_right, 1),
          ],
        ),
      ),
    );
  }

  /// Garde la date affichée en haut quelques secondes après le dernier
  /// geste, le temps d'utiliser les flèches.
  void _keepBanner() {
    _scrubHide?.cancel();
    if (!_scrubbing) setState(() => _scrubbing = true);
    _scrubHide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _scrubbing = false);
    });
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

/// Fiche d'une sortie : détails, trace Skitour, lien et crédit de l'auteur.
class _OutingSheet extends StatefulWidget {
  const _OutingSheet({required this.outing, required this.onShowTrack});
  final Outing outing;
  final void Function(List<LatLng>) onShowTrack;

  @override
  State<_OutingSheet> createState() => _OutingSheetState();
}

class _OutingSheetState extends State<_OutingSheet> {
  late Outing _o = widget.outing;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final id = _o.skitourId;
    if (_o.skitour == null && id != null && skitourApi.enabled) {
      _loading = true;
      skitourApi
          .outing(id)
          .then(
            (s) {
              if (!mounted) return;
              setState(() {
                if (s != null) _o = _o.withSkitour(s);
                _loading = false;
              });
            },
            onError: (_) {
              if (mounted) setState(() => _loading = false);
            },
          );
    }
  }

  Future<void> _open(String url, String what) async {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Impossible d\'ouvrir $what.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final s = o.skitour;
    final fmt = DateFormat('EEEE d MMMM', 'fr_FR');
    const grey = TextStyle(color: Colors.black54, fontSize: 12.5);
    final facts = [
      if (o.heightDiffUp != null) 'D+ ${o.heightDiffUp} m',
      if (o.elevationMax != null) 'Alt. max ${o.elevationMax} m',
      if (o.rating != null) 'Cotation ${o.rating}',
      if (o.orientations.isNotEmpty) o.orientations.join(', '),
      if (s?.skiability != null) 'Skiabilité ${s!.skiability}/5',
    ];
    Widget section(String title, String text, {int? maxLines}) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            text,
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(o.title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                [
                  fmt.format(o.date),
                  if (o.author != null) 'par ${o.author}',
                  o.site,
                ].join(' · '),
                style: grey,
              ),
              if (o.region != null) Text(o.region!, style: grey),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(facts.join(' · ')),
              ],
              if (s != null && s.sommets.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${s.sommets.length > 1 ? 'Sommets' : 'Sommet'} : '
                    '${s.sommets.join(', ')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              if (s?.depart != null)
                Text(
                  'Départ : ${s!.depart}',
                  style: const TextStyle(fontSize: 13),
                ),
              if (s != null && s.topos.isNotEmpty)
                Text(
                  'Topo : ${s.topos.join(' ; ')}',
                  style: const TextStyle(fontSize: 13),
                ),
              if (o.conditions != null)
                section('Conditions', o.conditions!, maxLines: 14),
              if (s?.story != null) section('Récit', s!.story!, maxLines: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (s != null && s.hasTrack) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.route, size: 18),
                      label: const Text('Voir la trace'),
                      onPressed: () => widget.onShowTrack(s.track),
                    ),
                    if (s.gpxUrl != null)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.download, size: 18),
                        label: const Text('Fichier GPX'),
                        onPressed: () => _open(s.gpxUrl!, 'le GPX'),
                      ),
                  ],
                ),
              ] else if (s != null && !_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Pas de trace GPS pour cette sortie.',
                    style: TextStyle(color: Colors.black45, fontSize: 12),
                  ),
                ),
              if (o.approximate && s == null) ...[
                const SizedBox(height: 6),
                const Text(
                  'Position approximative (centre du massif).',
                  style: TextStyle(color: Colors.black45, fontSize: 12),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(
                    s != null && s.photoCount > 0
                        ? 'Lire la sortie et voir les ${s.photoCount} photos'
                        : 'Lire la sortie sur ${o.site}',
                  ),
                  onPressed: () => _open(o.url, 'la sortie'),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                s != null
                    ? '© ${o.author ?? 'l\'auteur'} sur skitour.fr · '
                          'texte et trace sous licence $skitourLicence'
                    : '© ${o.author ?? 'l\'auteur'} sur ${o.site}, '
                          'via camptocamp.org',
                style: const TextStyle(color: Colors.black45, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
