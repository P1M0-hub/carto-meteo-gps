import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'offline.dart';
import 'spot_brand.dart';

/// Téléchargement rapide de la carte affichée (icône à côté du menu « Fond
/// de carte »). Il continue quand la fenêtre est masquée.
final mapDownload = TileDownloader();

/// Au-delà, le niveau est grisé : environ 18 minutes de téléchargement.
const maxQuickTiles = 10000;

/// Niveau de détail proposé : zoom maximum téléchargé.
class DetailLevel {
  const DetailLevel(this.zoom, this.name, this.detail);
  final int zoom;
  final String name;
  final String detail;
}

const _levels = [
  DetailLevel(12, 'Vue d\'ensemble', 'Vallées, villages et grands sommets'),
  DetailLevel(14, 'Randonnée', 'Sentiers et courbes de niveau'),
  DetailLevel(16, 'Détaillé', 'Tous les détails du terrain'),
  DetailLevel(18, 'Maximum', 'Le zoom le plus fort de la carte'),
];

/// Niveaux plus détaillés que la vue [zoom], limités à ceux du fond.
List<DetailLevel> detailLevels(double zoom, int maxZoom) {
  final view = zoom.floor();
  final l = [
    for (final d in _levels)
      if (d.zoom > view && d.zoom <= maxZoom) d,
  ];
  return l.isNotEmpty
      ? l
      : [DetailLevel(maxZoom, _levels.last.name, _levels.last.detail)];
}

/// Premier zoom téléchargé : un peu plus large que la vue, pour se repérer.
int firstZoom(double zoom, int maxZoom) =>
    math.min(maxZoom, (zoom.floor() - 2).clamp(5, 16));

int countDownload(
  LatLngBounds b,
  int minZoom,
  int maxZoom,
  List<OfflineSource> sources,
) => sources.fold(
  0,
  (n, s) => n + countTiles(b, minZoom, math.min(maxZoom, s.maxZoom)),
);

/// Fond proposé quand celui affiché n'est pas téléchargeable.
String fallbackBase(LatLng c) =>
    c.latitude > 45.8 &&
        c.latitude < 47.85 &&
        c.longitude > 5.95 &&
        c.longitude < 10.5
    ? 'swisstopo'
    : 'ign_plan';

String _duration(int tiles) {
  final min = (tiles * tileInterval.inMilliseconds / 60000).ceil();
  return min <= 1 ? 'moins d\'une minute' : '$min min';
}

/// Fenêtre de téléchargement : niveau de détail, puis progression.
Future<void> showMapDownload(
  BuildContext context, {
  required LatLngBounds bounds,
  required double zoom,
  required BaseLayer base,
  List<MapOverlay> overlays = const [],
  bool slopes = false,
}) => showDialog<void>(
  context: context,
  builder: (_) => _MapDownloadDialog(
    bounds: bounds,
    zoom: zoom,
    base: base,
    overlays: overlays,
    slopes: slopes,
  ),
);

class _MapDownloadDialog extends StatefulWidget {
  const _MapDownloadDialog({
    required this.bounds,
    required this.zoom,
    required this.base,
    required this.overlays,
    required this.slopes,
  });
  final LatLngBounds bounds;
  final double zoom;
  final BaseLayer base;
  final List<MapOverlay> overlays;
  final bool slopes;

  @override
  State<_MapDownloadDialog> createState() => _MapDownloadDialogState();
}

class _MapDownloadDialogState extends State<_MapDownloadDialog> {
  late final bool _allowed = offlineBaseSources.any(
    (s) => s.id == widget.base.id,
  );
  late String _base = _allowed
      ? widget.base.id
      : fallbackBase(widget.bounds.center);
  int? _chosen;

  OfflineSource get _source =>
      offlineBaseSources.firstWhere((s) => s.id == _base);

  List<OfflineSource> get _sources => [
    _source,
    // Surcouches du fond affiché : seulement si c'est lui qu'on télécharge.
    if (_allowed)
      for (final o in widget.overlays)
        OfflineSource(o.id, o.name, o.urlTemplate, o.maxNativeZoom),
    if (widget.slopes) ...offlineSlopeSources,
  ];

  int get _min => firstZoom(widget.zoom, _source.maxZoom);

  int _count(DetailLevel l) =>
      countDownload(widget.bounds, _min, l.zoom, _sources);

  void _start(DetailLevel l) {
    mapDownload.run(
      OfflineZone(
        name: _source.name,
        bounds: widget.bounds,
        minZoom: _min,
        maxZoom: l.zoom,
        sources: [for (final s in _sources) s.id],
        date: DateTime.now(),
      ),
      _sources,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: mapDownload,
    builder: (context, _) =>
        mapDownload.running ? _progress(context) : _choice(context),
  );

  Widget _progress(BuildContext context) {
    final d = mapDownload;
    return AlertDialog(
      title: const Text('Téléchargement de la carte'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinearProgressIndicator(
            value: d.total == 0 ? null : d.done / d.total,
            color: spotYellow,
          ),
          const SizedBox(height: 10),
          Text(
            '${d.done} / ${d.total} images'
            '${d.failed > 0 ? ' · ${d.failed} échecs' : ''}',
          ),
          const SizedBox(height: 6),
          Text(
            'Encore ${_duration(d.total - d.done)} environ. Gardez Spot '
            'ouvert jusqu\'à la fin.',
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: d.cancel, child: const Text('Arrêter')),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Masquer'),
        ),
      ],
    );
  }

  Widget _choice(BuildContext context) {
    final levels = detailLevels(widget.zoom, _source.maxZoom);
    final ok = [
      for (final l in levels)
        if (_count(l) <= maxQuickTiles) l,
    ];
    // Par défaut : « Randonnée » si possible, sinon le plus détaillé permis.
    final level =
        ok.where((l) => l.zoom == _chosen).firstOrNull ??
        ok.where((l) => l.zoom == 14).firstOrNull ??
        ok.lastOrNull;
    final b = widget.bounds;
    const dist = Distance();
    String km(LatLng to) {
      final v = dist.as(LengthUnit.Meter, b.northWest, to) / 1000;
      return v < 10
          ? v.toStringAsFixed(1).replaceAll('.', ',')
          : '${v.round()}';
    }

    final extras = [
      if (_allowed)
        for (final o in widget.overlays) o.name.toLowerCase(),
      if (widget.slopes) 'les pentes > 30°',
    ];
    return AlertDialog(
      scrollable: true,
      title: const Text('Télécharger la carte affichée'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_allowed)
            Text(
              '${_source.name}'
              '${extras.isEmpty ? '' : ', avec ${extras.join(', ')}'}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            )
          else ...[
            Text(
              '« ${widget.base.name} » ne peut pas être téléchargé : '
              '${widget.base.id == 'opentopomap' ? 'son serveur n\'autorise pas le téléchargement en masse' : 'ses conditions de téléchargement ne sont pas confirmées'}. '
              'Choisissez une autre carte pour la même zone.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _base,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Carte à télécharger',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final s in offlineBaseSources)
                  DropdownMenuItem(
                    value: s.id,
                    child: Text(s.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _base = v ?? _base),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Zone à l\'écran : ${km(b.northEast)} × ${km(b.southWest)} km',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 14),
          const Text('Niveau de détail'),
          for (final l in levels) _tile(l, l.zoom == level?.zoom),
          if (mapDownload.error != null)
            Text(
              mapDownload.error!,
              style: const TextStyle(color: Colors.redAccent),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton.icon(
          onPressed: level == null ? null : () => _start(level),
          icon: const Icon(Icons.download),
          label: const Text('Télécharger'),
        ),
      ],
    );
  }

  Widget _tile(DetailLevel l, bool selected) {
    final n = _count(l);
    final tooMany = n > maxQuickTiles;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      horizontalTitleGap: 10,
      enabled: !tooMany,
      selected: selected,
      selectedColor: spotYellow,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(l.name),
      subtitle: Text(
        tooMany
            ? 'Zone trop grande : zoomez d\'abord sur la carte'
            : '${l.detail}\nEnviron '
                  '${formatBytes(estimateBytes(widget.bounds, _min, l.zoom, _sources))} · ${_duration(n)}',
      ),
      onTap: () => setState(() => _chosen = l.zoom),
    );
  }
}
