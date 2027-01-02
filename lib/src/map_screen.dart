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

import 'alps_overview.dart';
import 'couches/layer_info.dart';
import 'couches/map_layer.dart';
import 'couches/map_layers.dart';
import 'ma_sortie.dart';
import 'ma_sortie_pick.dart';
import 'ma_sortie_net.dart' show forecastSummary;
import 'ma_sortie_ui.dart';
import 'track_backup.dart';

import 'favorites.dart';
import 'geocoding.dart';
import 'gpx.dart';
import 'layers.dart';
import 'live_share.dart';
import 'faces3d.dart';
import 'meteo3d.dart';
import 'map_download.dart';
import 'menu/bottom_panel.dart';
import 'menu/icon_column.dart';
import 'menu/map_panels.dart';
import 'menu/map_settings.dart';
import 'menu/map_settings_page.dart';
import 'menu/menu_theme.dart';
import 'menu/settings_page.dart';
import 'offline.dart';
import 'place_actions.dart';
import 'permissions.dart';
import 'settings.dart';
import 'snow.dart';
import 'spot_brand.dart';
import 'tracking.dart';
import 'trip/trip_button.dart';
import 'trip/trip_frame.dart';
import 'trip/trip_prep.dart';
import 'trip/trip_sheets.dart';
import 'weather.dart' show useModelOf;
import 'weather_sheet.dart';
import 'tile_tints.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final _map = MapController();

  /// Grand écran (ordinateur, tablette couchée) : la colonne montre les noms
  /// complets et elle est ouverte au départ.
  static const _wideMinWidth = 900.0;
  bool _isWide(Size s) => s.width >= _wideMinWidth;

  /// Menu latéral ouvert par le soleil, et menu du bas (modèle et légende)
  /// ouvert par son bouton ;
  /// null : pas encore touché, donc ouverts sur un grand écran seulement.
  bool? _menuOpen, _legendOpen;

  final _recorder = TrackRecorder();

  /// Mode, fond de carte et réglages des cartes, partagés avec le menu.
  final _settings = MapSettings();

  /// Toutes les couches : météo, neige, avalanches, webcams…
  late final _layers = MapLayers(
    MapHost(
      context: () => context,
      mounted: () => mounted,
      mode: () => _mode,
      map: _map,
      save: _savePrefs,
      showWeather: _showWeather,
      showTrack: _showTrack,
    ),
  );

  /// Fond réellement affiché. Le Plan IGN laisse la place à OpenTopoMap là où
  /// il n'a pas de détail.
  BaseLayer get _viewLayer {
    final l = _settings.viewLayer(data: _layers.coversMap);
    if (l.id != 'ign_plan') return l;
    final (center, zoom) = _view;
    return ignPlanCovers(center, zoom) ? l : baseLayer('opentopomap');
  }

  /// Ouverture : autour du dernier lieu consulté, sinon des Alpes.
  final _startCenter = lastPlace?.point ?? const LatLng(46.5, 7.0);
  static const _startZoom = 8.0;

  /// Centre et zoom de la carte, même avant qu'elle ait sa taille.
  (LatLng, double) get _view {
    try {
      return (_map.camera.center, _map.camera.zoom);
    } catch (_) {
      return (_startCenter, _startZoom);
    }
  }

  /// Le fond passe en gris sous les couches, si c'est demandé.
  bool get _grey => _settings.greyMode && _layers.coversMap;

  /// Couleurs du mode ; en gris, le fond garde celles d'origine, que le gris
  /// remplace.
  TileTint? get _tint => _grey ? null : tintOf(_viewLayer, _mode);

  // Ma sortie en cours : partage de position, prévision du départ.
  LiveShare? _share;

  /// Le partage en cours, null s'il n'y en a pas, s'il est arrêté ou
  /// si le serveur l'a effacé.
  LiveShare? get _live =>
      _share != null && _share!.active && !_share!.expired ? _share : null;
  bool _wantForecast = false;

  /// Spot passe en arrière-plan : la trace en cours est écrite tout de suite.
  late final AppLifecycleListener _life;
  bool _reminded = false;

  LatLng? _weatherPoint;

  /// Lieu choisi : point bleu, météogramme au toucher. À l'ouverture, le
  /// dernier consulté.
  Place? _place = lastPlace;

  /// Icônes météogramme et 3D sous le lieu choisi : 10 secondes.
  bool _placeActions = false;

  /// « Préparer sa sortie » : le cadre est posé sur la carte.
  bool _framing = false;

  /// Zone préparée dont le contour est affiché.
  OfflineZone? _shownZone;
  Timer? _placeActionsHide;
  List<TrackPoint>? _shownTrack;
  bool _follow = false;
  Timer? _clock;
  Timer? _moveDebounce;

  SpotMode get _mode => _settings.mode;
  bool get _neige => _mode == SpotMode.neige;

  /// Bouton « Ma sortie » ou « Trace » : en Spot Neige seulement. Commencé là,
  /// un enregistrement garde son bouton d'arrêt dans les autres modes.
  bool get _showRecord => _neige || _recorder.recording;

  @override
  void initState() {
    super.initState();
    _settings.addListener(_refresh);
    _layers.addListener(_refresh);
    leftHanded.addListener(_refresh);
    shownSorties.addListener(_onShownSorties);
    _recorder.explain = (kind) async =>
        mounted && await explainLocation(context, kind);
    _recorder.addListener(_onRecorder);
    mapDownload.addListener(_onMapDownload);
    if (!kIsWeb) {
      tripPrep.addListener(_onTrip);
      tripPrep.load();
    }
    _recorder.onPoint = _onRecordedPoint;
    _life = AppLifecycleListener(
      onHide: _recorder.flush,
      onPause: _recorder.flush,
      onDetach: _recorder.flush,
      onResume: _layers.onResume,
    );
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
    // Même lien qu'avant l'interruption.
    if (r.sortie) _share = await LiveShare.restore(r.file.name);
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
    // Fin d'un partage terminé sans réseau.
    unawaited(LiveShare.finishPending());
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
    // Copernicus devient la source par défaut de la hauteur de neige (une
    // fois : le choix fait ensuite est gardé).
    if (p.getBool('defaultCopernicus') != true) {
      await p.setString('snowSource', SnowView.satellite.id);
      await p.setBool('defaultCopernicus', true);
    }
    _legendOpen = p.getBool('basOuvert');
    await _settings.load();
    await useModelOf(_mode.name);
    // Premier affichage sans aucune couche : l'utilisateur choisit ensuite.
    _layers.read(p);
    // Attend que la carte ait sa taille pour connaître la zone visible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _layers.start();
    });
  }

  /// Change de mode : chaque mode garde ses propres couches.
  Future<void> _setMode(SpotMode m) async {
    if (m == _mode) return;
    await _savePrefs();
    final p = await SharedPreferences.getInstance();
    await p.setString('mode', m.name);
    _layers.reset();
    await _loadPrefs();
  }

  Future<void> _savePrefs() async {
    final p = await SharedPreferences.getInstance();
    await _settings.save();
    await _layers.write(p);
  }

  /// Un réglage partagé avec le menu a changé (fond, côté du soleil…).
  void _refresh() {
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
    _settings.dispose();
    _clock?.cancel();
    _moveDebounce?.cancel();
    _placeActionsHide?.cancel();
    _life.dispose();
    _layers.dispose();
    _recorder.removeListener(_onRecorder);
    mapDownload.removeListener(_onMapDownload);
    tripPrep.removeListener(_onTrip);
    leftHanded.removeListener(_refresh);
    shownSorties.removeListener(_onShownSorties);
    _share?.dispose();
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
      _layers.onMoved();
    });
  }

  void _onTap(LatLng p) {
    // Toucher la trace affichée ouvre ses réglages, pas le point.
    if (_traceHit.value != null && _allShown.isNotEmpty) return;
    if (!_layers.onTap(p)) _pickPoint(p);
  }

  /// Point touché sur la carte : point bleu, son nom et les deux icônes
  /// (météogramme, 3D) ; toucher le point ouvre aussi le météogramme.
  Future<void> _pickPoint(LatLng p) async {
    final place = Place(name: unnamedPlace, point: p);
    _setPlace(place);
    _showPlaceActions();
    final name = await reverseGeocode(p);
    if (!mounted || name == null || !identical(_place, place)) return;
    _setPlace(Place(name: name, point: p));
  }

  /// Lieu choisi, retenu pour la prochaine ouverture de Spot.
  void _setPlace(Place p) {
    setState(() => _place = p);
    rememberPlace(p);
  }

  void _showPlaceActions() {
    _placeActionsHide?.cancel();
    setState(() => _placeActions = true);
    _placeActionsHide = Timer(const Duration(seconds: 10), () {
      if (mounted) setState(() => _placeActions = false);
    });
  }

  void _showFace(Place pl) =>
      openFaces3d(context, pl.point, pl.name == unnamedPlace ? null : pl.name);

  /// Ouvre [show] pour le lieu choisi ; sans lieu, dit comment en choisir un.
  void _withPlace(void Function(Place) show) {
    if (_place case final pl?) return show(pl);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 3),
          content: Text(
            'Choisis d\'abord un lieu : touche la carte ou cherche-le.',
          ),
        ),
      );
  }

  void _show3d(Place pl) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Meteo3dPage(
        point: pl.point,
        mode: _mode,
        name: identical(pl, _place) && pl.name != unnamedPlace ? pl.name : null,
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
    _setPlace(p);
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
              data: menuTheme(),
              child: WeatherPage(
                point: point,
                mode: _mode,
                title: title,
                avalanche: _layers.avalanche.data,
              ),
            ),
          ),
        )
        .whenComplete(() {
          if (mounted) setState(() => _weatherPoint = null);
        });
  }

  // ---------------------------------------------------------------- Sorties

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

  // ------------------------------------------------------------------ Flux

  Future<void> _showBases() => showBasePanel(
    context,
    settings: _settings,
    onDownload: _downloadShownMap,
    onMapSettings: _openMapSettings,
  );

  Future<void> _showLayers() => showLayersPanel(
    context,
    layers: _layers.infos,
    live: Listenable.merge([_layers, _layers.live]),
    opacity: _layers.host.opacity,
    onFocus: _layers.focus,
    onSave: _savePrefs,
  );

  Future<void> _showInfo() => showSources(
    context,
    layer: _layers.infos().firstOrNull,
    base: baseName(_viewLayer, _mode),
    credits: _credits(),
  );

  Future<void> _openMapSettings() =>
      openMapSettings(context, settings: _settings, camera: () => _map.camera);

  void _openSettings() => openSettings(
    context,
    SettingsPage(
      settings: _settings,
      attribution: _attribution,
      onMode: _setMode,
      onSorties: _openSorties,
      onSortieSettings: _refresh,
      onRestoreTracks: _restoreTracks,
      onMapSettings: _openMapSettings,
      onWeatherModel: _layers.colours.load,
    ),
  );

  /// Remet dans « Mes sorties » les traces du dossier choisi.
  Future<void> _restoreTracks() async {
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
  }

  /// Télécharge la carte affichée, avec ses surcouches.
  void _downloadShownMap() {
    final cam = _map.camera;
    showMapDownload(
      context,
      bounds: cam.visibleBounds,
      zoom: cam.zoom,
      base: _viewLayer,
      overlays: [
        for (final o in overlaysFor(_viewLayer.id))
          if (_settings.overlayIds.contains(o.id)) o,
      ],
      slopes: _layers.slopes.on,
    );
  }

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

  // ---------------------------------------------------- Préparer sa sortie

  void _onTripButton() {
    if (tripPrep.running) {
      showTripProgress(context, tripPrep);
    } else if (tripPrep.zones.isEmpty) {
      _startFrame();
    } else {
      showTripZones(
        context,
        tripPrep,
        onShow: _showZone,
        onUpdate: _runTrip,
        onNew: _startFrame,
      );
    }
  }

  void _startFrame() => setState(() {
    _framing = true;
    _follow = false;
    _shownZone = null;
  });

  Future<void> _chooseTripContent(LatLngBounds b) async {
    // Le lieu choisi, s'il est dans le cadre ; sinon le milieu de la zone.
    final place = _place;
    final inside = place != null && b.contains(place.point);
    final point = inside ? place.point : b.center;
    final name = ValueNotifier(
      inside && place.name != unnamedPlace ? place.name : tripDefaultName,
    );
    if (name.value == tripDefaultName) {
      unawaited(
        reverseGeocode(point).then((n) {
          if (n != null) name.value = n;
        }, onError: (_) {}),
      );
    }
    final zone = await showTripContent(
      context,
      bounds: b,
      name: name,
      point: point,
      base: _viewLayer,
      // Pentes, avalanches et refuges sont des couches de Spot Neige.
      parts: _neige ? TripPart.values : const [TripPart.carte, TripPart.meteo],
    );
    if (zone == null || !mounted) return;
    setState(() => _framing = false);
    await _runTrip(zone);
  }

  Future<void> _runTrip(OfflineZone zone) {
    setState(() => _shownZone = zone);
    return tripPrep.run(zone);
  }

  /// Montre la zone avec sa carte, la seule qui s'affiche sans réseau.
  void _showZone(OfflineZone z) {
    final base = allBaseLayers
        .where((l) => z.sources.contains(l.id))
        .firstOrNull;
    final change = base != null && base.id != _viewLayer.id;
    if (change) _settings.update(() => _settings.layer = base);
    setState(() {
      _shownZone = z;
      _follow = false;
    });
    _map.fitCamera(
      CameraFit.bounds(
        bounds: z.bounds,
        padding: const EdgeInsets.fromLTRB(30, 70, 30, 260),
        maxZoom: z.maxZoom.toDouble(),
      ),
    );
    if (change) _say('Fond de carte : ${base.name}, celui de la zone.');
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Annonce la fin de la préparation.
  bool _wasPreparing = false;
  void _onTrip() {
    final ended = _wasPreparing && !tripPrep.running;
    _wasPreparing = tripPrep.running;
    if (!mounted) return;
    final z = tripPrep.current;
    if (_shownZone != null && z == null) setState(() => _shownZone = null);
    if (!ended || z == null) return;
    _say(
      !z.complete
          ? 'Téléchargement de ${z.name} arrêté. Le sac à dos permet de le '
                'reprendre.'
          : z.missing.isNotEmpty
          ? '${z.name} : téléchargement fini, mais il manque des données. Le '
                'sac à dos dit lesquelles.'
          : '${z.name} est prête, même sans réseau.',
    );
  }

  /// Contour jaune et nom de la zone préparée.
  List<Widget> _zoneLayers(OfflineZone z) => [
    PolygonLayer(
      polygons: [
        Polygon(
          points: [
            z.bounds.northWest,
            z.bounds.northEast,
            z.bounds.southEast,
            z.bounds.southWest,
          ],
          borderColor: spotYellow,
          borderStrokeWidth: 2.5,
        ),
      ],
    ),
    MarkerLayer(
      markers: [
        Marker(
          point: z.bounds.northWest,
          width: 180,
          height: 30,
          alignment: Alignment.topRight,
          child: IgnorePointer(
            child: Align(
              alignment: Alignment.centerLeft,
              child: TripLabel(z.name),
            ),
          ),
        ),
      ],
    ),
  ];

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
      final old = _share;
      if (old != null) {
        await old.resume(_recorder.points);
        if (!old.expired) {
          if (mounted) {
            setState(() {});
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Le partage reprend sur le lien déjà envoyé.'),
              ),
            );
          }
          return;
        }
        // Effacé du serveur (plus de 24 h sans nouvelles) : nouveau lien.
        _share = null;
      }
      final live = _share = await LiveShare.create(_recorder.currentFileName!);
      live.push(_recorder.points, force: true);
      await shareLiveLink(live.link);
    } catch (e) {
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
                      'Continuer à la partager, sur le même lien ?'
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
        final sent = live.pause(_recorder.points);
        setState(() {});
        await sent;
      } else {
        await live.push(_recorder.points, force: true);
        if (!mounted || !live.expired) return;
        // Plus de 24 h sans nouvelles : le serveur a effacé l'ancien lien.
        await _startLiveShare();
      }
    } else if (ok && (_share != null || await explainLiveShare(context))) {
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
                    if (_share != null || await explainLiveShare(context)) {
                      _startLiveShare();
                    }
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
    final share = _share;
    _share = null;
    if (share != null) unawaited(share.finish(pts));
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

  /// Trace choisie dans une couche : la cadre et, si [draw], la dessine.
  void _showTrack(List<LatLng> pts, {bool draw = false}) {
    setState(() {
      _follow = false;
      if (draw) {
        _shownTrack = [for (final p in pts) TrackPoint(p, DateTime.now())];
      }
    });
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: pts,
        padding: const EdgeInsets.all(48),
      ),
    );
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

  // -------------------------------------------------------------- Commandes

  /// Tout ce qui est posé sur la carte : le panneau du bas avec sa ligne de
  /// boutons, et, ouverte par le soleil, la colonne d'icônes avec le bouton de
  /// trace. En haut, seulement la trace en cours ou affichée. Gaucher : tout
  /// passe en miroir.
  Widget _controls(BuildContext context, TrackStats stats) {
    final size = MediaQuery.sizeOf(context);
    final wide = _isWide(size);
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final open = _menuOpen ?? wide;
    final left = leftHanded.value;
    const gap = 8.0;
    final all = _allShown;
    return SafeArea(
      minimum: const EdgeInsets.all(gap),
      child: LayoutBuilder(
        builder: (context, box) {
          // Écran bas (téléphone couché) : le panneau laisse à la colonne
          // toute la hauteur, à côté de lui.
          final count = IconColumn.countFor(
            flux: _layers.menu.length,
            record: _showRecord,
          );
          final columnWidth = IconColumn.widthFor(
            wide: wide,
            height: box.maxHeight,
            count: count,
          );
          final low = open && box.maxHeight < 480 && box.maxWidth > 480;
          final room = box.maxWidth - (low ? columnWidth + gap : 0);
          final panelWidth = math.min(room, BottomPanel.maxWidth);
          final beside =
              low || (box.maxWidth - panelWidth) / 2 >= columnWidth + gap;
          final showColumn = open && !typing;
          final near = left ? Alignment.topRight : Alignment.topLeft;
          final column = IconColumn(
            wide: wide,
            flux: _layers.menu,
            isOn: _layers.isOn,
            onToggle: (id) => _layers.toggle(id, context),
            onBase: _showBases,
            record: _showRecord ? _recordItem(wide) : null,
            onMenu: _openSettings,
          );
          final top = Align(
            alignment: near,
            child: Padding(
              padding: EdgeInsets.only(
                left: showColumn && left && beside ? columnWidth + gap : 0,
                right: showColumn && !left && beside ? columnWidth + gap : 0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: left
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  if (_recorder.recording)
                    Padding(
                      padding: const EdgeInsets.only(top: gap),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _recPill(stats),
                      ),
                    ),
                  if (all.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: gap),
                      child: InputChip(
                        avatar: const Icon(Icons.route, size: 18),
                        label: Text(
                          all.length > 1
                              ? '${all.length} traces affichées'
                              : 'Trace affichée',
                        ),
                        onPressed: _traceSheet,
                        onDeleted: _hideAllTraces,
                      ),
                    ),
                  if (_layers.webcams.needsKey)
                    Padding(
                      padding: const EdgeInsets.only(top: gap),
                      child: ActionChip(
                        avatar: const Icon(Icons.videocam, size: 18),
                        label: const Text('Clé Windy à saisir'),
                        onPressed: _layers.webcams.askKey,
                      ),
                    ),
                ],
              ),
            ),
          );
          return Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      textDirection: left
                          ? ui.TextDirection.rtl
                          : ui.TextDirection.ltr,
                      children: [
                        Expanded(child: top),
                        if (showColumn && !beside) ...[
                          const SizedBox(width: gap),
                          column,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: gap),
                  Align(
                    alignment: !low
                        ? Alignment.center
                        : left
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: SizedBox(
                      width: panelWidth,
                      child: _panel(open, wide),
                    ),
                  ),
                ],
              ),
              if (showColumn && beside)
                Align(
                  alignment: left ? Alignment.topLeft : Alignment.topRight,
                  child: column,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _panel(bool open, bool wide) => ListenableBuilder(
    listenable: Listenable.merge([_layers.live, if (!kIsWeb) tripPrep]),
    builder: (context, _) {
      final place = _place;
      return BottomPanel(
        status: !kIsWeb && tripPrep.running
            ? Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
                child: Text(
                  '${tripPrep.current?.name ?? tripDefaultName} · encore '
                  '${tripPrep.remaining}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              )
            : null,
        open: open,
        legendOpen: _legendOpen ?? wide,
        onLegend: () {
          final shown = !(_legendOpen ?? wide);
          setState(() => _legendOpen = shown);
          SharedPreferences.getInstance().then(
            (p) => p.setBool('basOuvert', shown),
          );
        },
        layers: _layers.infos(),
        time: _layers.colours.timeLine,
        credits: _attribution(),
        onLayer: _showLayers,
        onChoices: (LayerInfo l) => showLayerChoices(context, l),
        onSun: () => setState(() => _menuOpen = !open),
        onSunLong: _openSettings,
        search: PlaceSearchBar(
          place: place,
          onSelected: _searchPlace,
          onCleared: () => setState(() => _place = null),
          onInfo: _showInfo,
          near: () => _map.camera.center,
        ),
        actions: [
          if (meteo3dAvailable)
            PanelButton(
              tip: 'Vue 3D',
              enabled: place != null,
              onTap: () => _withPlace(_show3d),
              child: const Text3d(fontSize: 14),
            ),
          PanelButton(
            tip: 'Météogramme',
            enabled: place != null,
            onTap: () =>
                _withPlace((pl) => _showWeather(pl.point, title: pl.name)),
            child: const GramIcon(size: 23),
          ),
          if (faces3dAvailable)
            PanelButton(
              tip: 'Vue des faces',
              enabled: place != null,
              onTap: () => _withPlace(_showFace),
              child: const Icon(Icons.landscape, color: Colors.white, size: 25),
            ),
          // Version web : pas de téléchargement.
          if (!kIsWeb) TripButton(prep: tripPrep, onTap: _onTripButton),
          // Version web : pas de position, réservée à l'appli Android.
          if (!kIsWeb)
            PanelButton(
              tip: 'Ma position',
              onTap: _locate,
              child: Icon(
                _follow ? Icons.my_location : Icons.location_searching,
                color: spotYellow,
                size: 23,
              ),
            ),
        ],
      );
    },
  );

  /// En Spot Neige, la trace ou « Ma sortie ».
  ColumnButton _recordItem(bool wide) {
    final sortie = SortieSettings.enabled.value;
    final rec = _recorder.recording;
    return (
      icon: RecIcon(size: 26, recording: rec, paused: rec && _recorder.paused),
      label: sortie
          ? 'Ma sortie'
          : rec
          ? 'Arrêter'
          : wide
          ? 'Enregistrer'
          : 'Tracer',
      tip: sortie
          ? 'Ma sortie'
          : rec
          ? 'Arrêter la trace'
          : 'Enregistrer une trace',
      onTap: sortie ? _onSortieButton : _toggleRecording,
    );
  }

  /// Mentions de source : le fond, ses surcouches, puis les couches.
  List<String> _credits() {
    final base = _viewLayer.attribution;
    final parts = <String>[if (_tint != null) '$base, $tintCredit' else base];
    final ov = overlaysFor(_viewLayer.id)
        .where((o) => _settings.overlayIds.contains(o.id));
    if (ov.any((o) => o.id.startsWith('otm'))) {
      parts.add('Chemins : waymarkedtrails.org');
    }
    if (ov.any((o) => o.id.startsWith('ch')) && !base.contains('swisstopo')) {
      parts.add('© swisstopo');
    }
    return _layers.credits(parts);
  }

  String _attribution() => _credits().join(' · ');

  @override
  Widget build(BuildContext context) {
    final pos = _recorder.lastPosition;
    final stats = TrackStats(_recorder.points);
    final base = _viewLayer, tint = _tint;
    return PopScope(
      // Pendant un enregistrement, le retour Android demande avant de fermer.
      // Le cadre posé, il le retire.
      canPop: !_recorder.recording && !_framing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_framing) return setState(() => _framing = false);
        _confirmQuit();
      },
      child: Scaffold(
        body: Stack(
          children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _startCenter,
                initialZoom: _startZoom,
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
                  colorFilter: _grey
                      ? _greyFilter
                      : const ColorFilter.mode(
                          Colors.transparent,
                          BlendMode.dst,
                        ),
                  child: tint == TileTint.winter
                      ? WinterBase(base: base, userAgent: appUserAgent)
                      : TileLayer(
                          key: ValueKey('${base.id}${tint?.name ?? ''}'),
                          tileProvider: baseTiles(base, tint),
                          urlTemplate: base.urlTemplate,
                          maxNativeZoom: base.maxNativeZoom,
                          userAgentPackageName: appUserAgent,
                        ),
                ),
                for (final o in overlaysFor(base.id))
                  if (_settings.overlayIds.contains(o.id))
                    TileLayer(
                      key: ValueKey(o.id),
                      tileProvider: OfflineTileProvider(o.id),
                      urlTemplate: o.urlTemplate,
                      maxNativeZoom: o.maxNativeZoom,
                      userAgentPackageName: appUserAgent,
                    ),
                ..._layers.surfaces(),
                if (tint == TileTint.winter) const OverviewNames(),
                // Noms des villes et routes en noir par-dessus les couleurs.
                if (_grey)
                  IgnorePointer(
                    child: ColorFiltered(
                      colorFilter: _labelsFilter,
                      child: TileLayer(
                        key: ValueKey('labels_${base.id}'),
                        tileProvider: baseTiles(base, null),
                        urlTemplate: base.urlTemplate,
                        maxNativeZoom: base.maxNativeZoom,
                        userAgentPackageName: appUserAgent,
                      ),
                    ),
                  ),
                ..._layers.measures(),
                if (_allShown case final all when all.isNotEmpty)
                  ..._shownTrackLayers(all),
                ..._layers.places(),
                if (_shownZone case final z? when !_framing) ..._zoneLayers(z),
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
            if (_framing)
              Positioned.fill(
                child: TripFrame(
                  map: _map,
                  start: _place?.point,
                  onClose: () => setState(() => _framing = false),
                  onChoose: _chooseTripContent,
                ),
              )
            else
              _controls(context, stats),
          ],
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
                    _pillIcon(
                      paused ? Icons.play_arrow : Icons.pause,
                      paused ? 'Reprendre' : 'Pause',
                      _recorder.togglePause,
                    ),
                    _pillIcon(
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

  Widget _pillIcon(IconData icon, String tip, VoidCallback onTap) => IconButton(
    tooltip: tip,
    visualDensity: VisualDensity.compact,
    iconSize: 18,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    icon: Icon(icon),
    onPressed: onTap,
  );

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
}

String _fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// Utilisé par l'écran des traces.
String formatDuration(Duration d) => _fmtDuration(d);
