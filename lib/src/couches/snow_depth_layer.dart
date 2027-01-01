import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../satellite_snow.dart';
import '../slf_stations.dart';
import '../snow.dart';
import '../snow_info.dart';
import '../snow_maps.dart';
import '../weather.dart';
import '../weather_layers.dart';
import 'band_row.dart';
import 'daily_snow_maps.dart';
import 'map_layer.dart';

/// Hauteur de neige : carte du jour, skiabilité, hauteur relative ou vue
/// satellite Copernicus, avec les stations de mesure du SLF.
class SnowDepthLayer extends MapLayer {
  SnowDepthLayer(
    super.host, {
    required this.daily,
    required this.isOn,
    required this.onClose,
  });

  final DailySnowMaps daily;
  final bool Function() isOn;
  final VoidCallback onClose;
  SnowMaps get _maps => daily.maps;

  bool get on => isOn();

  SnowView _view = SnowView.satellite;
  final _satelliteTiles = SatelliteSnowTileProvider();

  // Gardés d'une construction à l'autre : sinon la couche repart de zéro et
  // oublie les tuiles à charger.
  late final _tiles = {
    for (final k in [SnowMapKind.depth, SnowMapKind.relative])
      k: SnowMapTileProvider(_maps, k),
  };

  final _afterMove = TileUpdateTransformers.debounce(
    const Duration(milliseconds: 400),
  );

  /// Stations de neige SLF.
  // Version web : l'API des stations SLF refuse les appels depuis un site.
  bool _slfOn = slfAvailable;
  List<SlfStation> _slf = const [];

  @override
  void init() => satelliteStatus.addListener(_reviewSatellite);

  @override
  void dispose() {
    satelliteStatus.removeListener(_reviewSatellite);
    super.dispose();
  }

  @override
  void read(SharedPreferences p) {
    _view = SnowView.of(p.getString('snowSource'));
    _slfOn = slfAvailable && (p.getBool('slfStations') ?? true);
  }

  @override
  Future<void> write(SharedPreferences p) async {
    await p.setString('snowSource', _view.id);
    await p.setBool('slfStations', _slfOn);
  }

  @override
  void onMoved() => _reviewSatellite();

  @override
  void onResume() {
    _reviewSatellite();
    if (on) load();
  }

  /// Images satellite Copernicus affichées.
  bool get _satelliteOn => on && _view == SnowView.satellite;

  bool _askingSatellite = false;

  void _refreshSatellite(Iterable<(int, int, int)> tiles) =>
      update(() => refreshSatelliteSnow(tiles));

  /// Enneigement gardé depuis plus de 24 h dans la zone affichée : demande une
  /// fois s'il faut l'actualiser ; après 4 jours, l'actualise d'office.
  Future<void> _reviewSatellite() async {
    if (!mounted ||
        !_satelliteOn ||
        _askingSatellite ||
        satelliteStatus.loading ||
        ModalRoute.of(context)?.isCurrent == false ||
        host.zoom.round() < satelliteMinZoom) {
      return;
    }
    List<(int, int, int)> toUpdate() =>
        satelliteStatus.review(camera.visibleBounds, host.zoom).update;
    final checked = satelliteStatus.review(camera.visibleBounds, host.zoom).ask;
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

  /// Carte de neige du jour, avec la même règle d'âge que les images
  /// satellite. Celle des Alpes est lue aussi pour la vue satellite : elle dit
  /// si la hauteur relative est disponible.
  Future<void> load({bool force = false}) async {
    if (_satelliteOn && _maps.alps != null && !force) return;
    final kind = _view == SnowView.relative
        ? SnowMapKind.relative
        : SnowMapKind.depth;
    final zones = _view == SnowView.zones;
    if (zones) unawaited(_maps.loadZones());
    var checked = await _maps.load(
      kind,
      force: force,
      alpsOnly: _satelliteOn || zones,
    );
    // Carte gardée d'avant l'arrivée des zones : on la relit une fois.
    if (zones && !force && _maps.alps?.ski.isEmpty == true) {
      checked = await _maps.load(kind, force: true, alpsOnly: true);
    }
    // Les mentions de source, hors du bandeau, dépendent de la carte lue.
    update(() {});
    if (checked == null || !mounted || !on || _satelliteOn) return;
    if (await daily.askRefresh(host, 'Hauteur de neige', checked) && mounted) {
      await _maps.load(kind, force: true, alpsOnly: zones);
    }
  }

  Future<void> loadStations() async {
    if (!_slfOn || _slf.isNotEmpty) return;
    try {
      final l = await fetchSlfStations();
      if (mounted) update(() => _slf = l);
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

  @override
  bool onTap(LatLng p) {
    final zone = _zoneAt(p);
    if (zone == null) return false;
    _showZone(zone, p);
    return true;
  }

  /// Zone colorée sous [p], quand la skiabilité est affichée.
  SnowZone? _zoneAt(LatLng p) {
    if (!on || _view != SnowView.zones) {
      return null;
    }
    final ski = _maps.alps?.ski ?? const <String, SkiZone>{};
    for (final z in _maps.zones ?? const <SnowZone>[]) {
      if (ski.containsKey(z.id) && z.contains(p)) {
        return z;
      }
    }
    return null;
  }

  void _showZone(SnowZone zone, LatLng p) {
    final map = _maps.alps!;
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
                  host.showWeather(p);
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

  void _setView(SnowView v) {
    if (v == _view) return;
    update(() => _view = v);
    host.save();
    load();
    _reviewSatellite();
  }

  /// Boutons de la hauteur de neige. Dans l'appli, deux lignes au plus : les
  /// hauteurs et la skiabilité, puis le satellite et les stations, réduites
  /// si l'écran est trop étroit.
  Widget _snowChips() {
    Widget view(SnowView v) => _snowChip(
      v.label,
      v == _view,
      (_) => _setView(v),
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
        if (_maps.slfAllowed || _view == SnowView.relative)
          view(SnowView.relative),
      ],
      [
        view(SnowView.satellite),
        if (slfAvailable)
          _snowChip('Stations SLF', _slfOn, (v) {
            update(() => _slfOn = v);
            host.save();
            if (v) loadStations();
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

  @override
  Widget band() => ListenableBuilder(
    listenable: Listenable.merge([satelliteStatus, _maps]),
    builder: (_, _) => _row(),
  );

  /// Bandeau de la hauteur de neige : le choix de la vue, les stations, puis
  /// la date des données. La hauteur relative dépend des cartes du SLF, qui
  /// peuvent être coupées à distance.
  Widget _row() {
    final satellite = _view == SnowView.satellite;
    final (String text, bool zoomIn, bool failed) = satellite
        ? _satelliteText()
        : _snowMapText();
    final far = satellite && !zoomIn && host.zoom.round() < satelliteDetailZoom;
    return BandRow(
      host: host,
      title: 'Hauteur de neige',
      source: switch (_view) {
        SnowView.satellite => 'Neige ou sol nu',
        SnowView.relative => 'SLF',
        SnowView.zones => _maps.alps?.credits ?? 'MétéoSuisse',
        SnowView.depth =>
          _maps.slfDepth == null ? 'MétéoSuisse' : 'SLF, MétéoSuisse',
      },
      busy: satellite ? satelliteStatus.loading : _maps.loading,
      onRefresh: satellite
          ? () => _refreshSatellite(
              satelliteStatus.tilesIn(camera.visibleBounds, host.zoom),
            )
          : () => load(force: true),
      opacityId: WeatherField.snowDepth.name,
      info: (_view.label, snowInfo(_view)),
      onClose: onClose,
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
      child: switch (_view) {
        SnowView.satellite => const SatelliteSnowLegend(),
        SnowView.relative => const RelativeSnowLegend(),
        SnowView.zones => const SkiLegend(),
        SnowView.depth => const WeatherLegend(field: WeatherField.snowDepth),
      },
    );
  }

  /// Dates des images satellite : texte, faut-il zoomer, échec.
  (String, bool, bool) _satelliteText() {
    final zoom = host.zoom, failed = satelliteStatus.failed;
    if (zoom.round() < satelliteMinZoom) {
      return ('Zoomez pour afficher la vue satellite.', true, failed);
    }
    final dates = satelliteStatus.datesIn(camera.visibleBounds, zoom);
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
    final relative = _view == SnowView.relative;
    final r = relative
        ? _maps.slfRelative
        : _view == SnowView.zones
        ? _maps.alps
        : _maps.slfDepth ?? _maps.alps;
    if (r == null) {
      final text = _maps.loading
          ? 'Lecture de la carte…'
          : relative
          ? 'Pas de carte de hauteur relative pour l\'instant.'
          : 'Pas de carte pour l\'instant.';
      return (text, false, _maps.failed);
    }
    final at = DateFormat('EEE d MMM à HH:mm', 'fr_FR').format(r.validAt);
    if (_view == SnowView.zones) {
      return (
        r.ski.isEmpty
            ? 'Pas de skiabilité pour l\'instant.'
            : 'Note de 0 à 5 selon l\'épaisseur de neige. $at. Touchez une '
                  'zone pour les hauteurs par altitude.',
        false,
        _maps.failed,
      );
    }
    return (
      relative
          ? 'Suisse, $at. 100 % = moyenne 1991-2020 du même jour.'
          : _maps.slfDepth == null
          ? 'Alpes, $at : estimation du modèle'
                '${r.bulletins.isEmpty ? '' : ', corrigée en France par les bulletins'}.'
          : 'Suisse, $at. Ailleurs, estimation du modèle.',
      false,
      _maps.failed,
    );
  }

  @override
  List<Widget> surfaces() => [
    if (_satelliteOn)
      Opacity(
        opacity: host.opacity.of(WeatherField.snowDepth.name),
        child: TileLayer(
          key: ValueKey('satellite_$satelliteGeneration'),
          tileProvider: _satelliteTiles,
          urlTemplate: 'copernicus://{z}/{x}/{y}',
          minZoom: satelliteMinZoom - 0.5,
          minNativeZoom: satelliteMinZoom,
          maxNativeZoom: satelliteMaxNativeZoom,
          // Une carte gardée remplacée par une plus récente ne
          // disparaît pas entre les deux.
          tileDisplay: const TileDisplay.fadeIn(reloadStartOpacity: 1),
          // Tuiles lourdes : seulement la zone à l'écran, et
          // une fois la carte arrêtée.
          panBuffer: 0,
          tileUpdateTransformer: _afterMove,
          userAgentPackageName: appUserAgent,
        ),
      ),
    if (!_satelliteOn)
      ListenableBuilder(
        listenable: _maps,
        builder: (_, _) {
          if (_view == SnowView.zones) {
            final zones = _maps.zones, a = _maps.alps;
            return zones == null || a == null
                ? const SizedBox.shrink()
                : SnowZonesLayer(
                    zones: zones,
                    ski: a.ski,
                    opacity: host.opacity.of(WeatherField.snowDepth.name),
                  );
          }
          final kind = _view == SnowView.relative
              ? SnowMapKind.relative
              : SnowMapKind.depth;
          if (!_maps.ready(kind)) {
            return const SizedBox.shrink();
          }
          return Opacity(
            opacity: host.opacity.of(WeatherField.snowDepth.name),
            child: TileLayer(
              key: ValueKey('neige_${kind.name}_${_maps.generation}'),
              tileProvider: _tiles[kind],
              urlTemplate: 'neige://{z}/{x}/{y}',
              maxNativeZoom: 13,
              userAgentPackageName: appUserAgent,
            ),
          );
        },
      ),
  ];

  /// Stations de mesure, au-dessus des noms de la carte.
  @override
  List<Widget> points() => [
    if (_slfOn)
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
                        color: d.snowHeight >= 120
                            ? Colors.white
                            : Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
  ];

  @override
  List<String> get credits => [
    if (_slfOn) slfAttribution,
    if (_satelliteOn)
      satelliteSnowAttribution
    else
      switch (_maps.alps) {
        // La carte en couleur n'utilise pas les stations du SLF.
        final a? when _view == SnowView.zones =>
          'Hauteur de neige : ${a.credits}',
        final a? =>
          '$snowMapsAttribution'
              '${_maps.slfAllowed ? ', SLF' : ''}'
              '${a.bulletins.isEmpty ? '' : ', Météo-France'}',
        null => snowMapsAttribution,
      },
  ];
}
