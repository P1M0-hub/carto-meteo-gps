import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kept_files.dart';
import 'layers.dart';
import 'om_cache.dart';

/// Cartes hors ligne : les tuiles téléchargées sont rangées dans le dossier
/// de l'app (`tiles/couche/z/x/y`) et lues avant le réseau.

const offlineUserAgent = 'ch.francois.carto_meteo_gps';

Directory? _tilesDir;

Future<void> initOffline() async {
  if (kIsWeb) return;
  try {
    final base = await getApplicationSupportDirectory();
    _tilesDir = Directory('${base.path}/tiles');
    await initKept(base);
  } catch (_) {}
}

File? _tileFile(String layerId, int z, int x, int y) {
  final d = _tilesDir;
  return d == null ? null : File('${d.path}/$layerId/$z/$x/$y');
}

/// Connexion aux serveurs de cartes, commune à toutes les couches et gardée
/// ouverte : la carte recrée ses couches à chaque affichage, et rouvrir une
/// connexion à chaque fois ralentirait l'arrivée des tuiles.
final tileClient = RetryClient(http.Client());

/// Lit d'abord la tuile téléchargée, sinon la demande au serveur.
class OfflineTileProvider extends NetworkTileProvider {
  OfflineTileProvider(this.layerId) : super(httpClient: tileClient);
  final String layerId;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final f = _tileFile(layerId, coordinates.z, coordinates.x, coordinates.y);
    if (f != null && f.existsSync()) return FileImage(f);
    return super.getImageWithCancelLoadingSupport(
      coordinates,
      options,
      cancelLoading,
    );
  }
}

/// Couche téléchargeable : identifiant, modèle d'URL, zoom maximum.
class OfflineSource {
  const OfflineSource(this.id, this.name, this.urlTemplate, this.maxZoom);
  final String id;
  final String name;
  final String urlTemplate;
  final int maxZoom;
}

/// OpenTopoMap interdit le téléchargement en masse : il n'est pas proposé.
List<OfflineSource> get offlineBaseSources => [
  for (final l in allBaseLayers)
    // basemap.at : conditions du téléchargement en masse non vérifiées, on
    // ne le propose pas par prudence.
    if (l.id != 'opentopomap' && !l.id.startsWith('basemap_at'))
      OfflineSource(l.id, l.name, l.urlTemplate, l.maxNativeZoom),
];

final offlineSlopeSources = [
  OfflineSource('slopes_ign', 'Pentes IGN', ignSlopesOverlay, 16),
  OfflineSource('slopes_ch', 'Pentes swisstopo', swissSlopesOverlay, 17),
];

int _lonToX(double lon, int z) =>
    ((lon + 180) / 360 * (1 << z)).floor().clamp(0, (1 << z) - 1);
int _latToY(double lat, int z) {
  final r = lat * math.pi / 180;
  final n = 1 << z;
  return ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n)
      .floor()
      .clamp(0, n - 1);
}

/// Tuiles (z, x, y) couvrant la zone, du zoom [minZ] au zoom [maxZ].
Iterable<(int, int, int)> tilesFor(LatLngBounds b, int minZ, int maxZ) sync* {
  for (var z = minZ; z <= maxZ; z++) {
    final x0 = _lonToX(b.west, z), x1 = _lonToX(b.east, z);
    final y0 = _latToY(b.north, z), y1 = _latToY(b.south, z);
    for (var x = x0; x <= x1; x++) {
      for (var y = y0; y <= y1; y++) {
        yield (z, x, y);
      }
    }
  }
}

int countTiles(LatLngBounds b, int minZ, int maxZ) {
  var n = 0;
  for (var z = minZ; z <= maxZ; z++) {
    final dx = _lonToX(b.east, z) - _lonToX(b.west, z) + 1;
    final dy = _latToY(b.south, z) - _latToY(b.north, z) + 1;
    n += dx * dy;
  }
  return n;
}

/// Zone téléchargée, gardée dans les préférences.
class OfflineZone {
  OfflineZone({
    required this.name,
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
    required this.sources,
    required this.date,
    this.point,
    this.content = const [],
    this.missing = const [],
    this.updated,
    this.complete = true,
  });

  /// « Préparer sa sortie » : lieu de la météo, contenu demandé, ce qui n'a
  /// pas pu être chargé, et heure des données (voir trip/trip_prep.dart).
  final LatLng? point;
  final List<String> content;
  final List<String> missing;
  final DateTime? updated;

  /// Faux tant que le téléchargement n'est pas allé au bout.
  final bool complete;

  bool get isTrip => content.isNotEmpty;

  final String name;
  final LatLngBounds bounds;
  final int minZoom;
  final int maxZoom;
  final List<String> sources;
  final DateTime date;

  bool sameArea(OfflineZone o) =>
      o.bounds == bounds &&
      o.minZoom == minZoom &&
      o.maxZoom == maxZoom &&
      listEquals(o.sources, sources);

  OfflineZone incomplete() => OfflineZone(
    name: '$name (incomplète)',
    bounds: bounds,
    minZoom: minZoom,
    maxZoom: maxZoom,
    sources: sources,
    date: date,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'n': bounds.north,
    's': bounds.south,
    'e': bounds.east,
    'w': bounds.west,
    'minZoom': minZoom,
    'maxZoom': maxZoom,
    'sources': sources,
    'date': date.toIso8601String(),
    if (isTrip) ...{
      'lat': point?.latitude,
      'lon': point?.longitude,
      'content': content,
      'missing': missing,
      'updated': updated?.toIso8601String(),
      'complete': complete,
    },
  };

  static OfflineZone fromJson(Map<String, dynamic> j) => OfflineZone(
    name: '${j['name']}',
    bounds: LatLngBounds(
      LatLng((j['s'] as num).toDouble(), (j['w'] as num).toDouble()),
      LatLng((j['n'] as num).toDouble(), (j['e'] as num).toDouble()),
    ),
    minZoom: (j['minZoom'] as num).toInt(),
    maxZoom: (j['maxZoom'] as num).toInt(),
    sources: (j['sources'] as List).cast<String>(),
    date: DateTime.tryParse('${j['date']}') ?? DateTime.now(),
    point: j['lat'] is num && j['lon'] is num
        ? LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble())
        : null,
    content: (j['content'] as List? ?? const []).cast<String>(),
    missing: (j['missing'] as List? ?? const []).cast<String>(),
    updated: DateTime.tryParse('${j['updated']}'),
    complete: j['complete'] as bool? ?? true,
  );
}

Future<List<OfflineZone>> loadZones() async {
  final p = await SharedPreferences.getInstance();
  final raw = p.getString('offlineZones');
  if (raw == null) return [];
  try {
    return [
      for (final z in jsonDecode(raw) as List)
        OfflineZone.fromJson((z as Map).cast<String, dynamic>()),
    ];
  } catch (_) {
    return [];
  }
}

Future<void> saveZones(List<OfflineZone> zones) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(
    'offlineZones',
    jsonEncode([for (final z in zones) z.toJson()]),
  );
}

/// Taille totale des tuiles téléchargées, en octets.
Future<int> offlineSize() async {
  final d = _tilesDir;
  if (d == null || !await d.exists()) return 0;
  var total = 0;
  await for (final e in d.list(recursive: true, followLinks: false)) {
    if (e is File) total += await e.length();
  }
  return total;
}

/// Prévisions gardées : celles des sorties encore préparées.
Future<void> keepTripWeather(List<OfflineZone> zones) => omKeepPoints([
  for (final z in zones)
    if (z.content.contains('meteo')) ?z.point,
]);

/// Supprime une zone et ses tuiles, sauf celles d'une autre zone.
Future<void> deleteZone(OfflineZone zone) async {
  final zones = await loadZones();
  zones.removeWhere((z) => z.name == zone.name && z.date == zone.date);
  await saveZones(zones);
  if (zone.isTrip) {
    await keepTripWeather(zones);
    await deleteKept(Kept.huts, hutsKeyOf(zone));
  }
  for (final id in zone.sources) {
    final used = {
      for (final o in zones)
        if (o.sources.contains(id) && o.bounds.isOverlapping(zone.bounds))
          ...tilesFor(o.bounds, o.minZoom, o.maxZoom),
    };
    for (final (z, x, y) in tilesFor(zone.bounds, zone.minZoom, zone.maxZoom)) {
      if (used.contains((z, x, y))) continue;
      final f = _tileFile(id, z, x, y);
      if (f != null && f.existsSync()) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }
}

/// Liste des refuges d'une zone, parmi les données gardées.
String hutsKeyOf(OfflineZone z) => 'zone ${z.date.toIso8601String()}';

/// Écart minimum entre deux demandes, tous téléchargements confondus : reste
/// sous les 600 demandes par minute de swisstopo (wmts.geo.admin.ch).
const tileInterval = Duration(milliseconds: 110);
DateTime _nextSlot = DateTime.fromMillisecondsSinceEpoch(0);

Future<void> _waitSlot() {
  final now = DateTime.now();
  final slot = _nextSlot.isAfter(now) ? _nextSlot : now;
  _nextSlot = slot.add(tileInterval);
  return Future.delayed(slot.difference(now));
}

/// Téléchargement en cours (4 tuiles à la fois, pour ménager les serveurs).
class TileDownloader extends ChangeNotifier {
  int done = 0;
  int total = 0;
  int failed = 0;
  bool running = false;
  bool _cancel = false;
  bool get cancelled => _cancel;
  String? error;

  void cancel() => _cancel = true;

  /// [save] : ajoute la zone à la liste à la fin.
  Future<void> run(
    OfflineZone zone,
    List<OfflineSource> sources, {
    bool save = true,
  }) async {
    if (_tilesDir == null) {
      error = 'Téléchargement impossible sur cet appareil.';
      notifyListeners();
      return;
    }
    running = true;
    _cancel = false;
    done = failed = 0;
    error = null;
    final jobs = <(OfflineSource, int, int, int)>[
      for (final s in sources)
        for (final (z, x, y) in tilesFor(
          zone.bounds,
          zone.minZoom,
          math.min(zone.maxZoom, s.maxZoom),
        ))
          (s, z, x, y),
    ];
    total = jobs.length;
    notifyListeners();
    final client = http.Client();
    var next = 0;
    Future<void> worker() async {
      while (!_cancel && next < jobs.length) {
        final (s, z, x, y) = jobs[next++];
        final f = _tileFile(s.id, z, x, y)!;
        if (!f.existsSync()) {
          final url = s.urlTemplate
              .replaceAll('{z}', '$z')
              .replaceAll('{x}', '$x')
              .replaceAll('{y}', '$y');
          try {
            await _waitSlot();
            if (_cancel) return;
            final res = await client
                .get(Uri.parse(url), headers: {'User-Agent': offlineUserAgent})
                .timeout(const Duration(seconds: 30));
            if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
              await f.parent.create(recursive: true);
              await f.writeAsBytes(res.bodyBytes);
            } else if (res.statusCode != 404) {
              failed++;
            }
          } catch (_) {
            failed++;
          }
        }
        done++;
        if (done % 10 == 0 || done == total) notifyListeners();
      }
    }

    try {
      await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    } finally {
      client.close();
    }
    // Arrêté en route : la zone est gardée, marquée incomplète, pour que ses
    // tuiles restent supprimables. Relancée, elle remplace l'ancienne.
    if (save && done > 0) {
      final zones = await loadZones();
      zones.removeWhere(zone.sameArea);
      zones.add(_cancel ? zone.incomplete() : zone);
      await saveZones(zones);
    }
    running = false;
    notifyListeners();
  }
}

String formatBytes(num b) {
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} Ko';
  if (b < 1024 * 1024 * 1024) {
    return '${(b / 1024 / 1024).toStringAsFixed(1)} Mo';
  }
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} Go';
}

/// Taille moyenne d'une tuile (Ko), mesurée en montagne aux zooms 14 et 16.
int _tileKb(String id) => switch (id) {
  'ign_plan' => 60,
  'ign_ortho' => 18,
  'slopes_ign' => 40,
  'slopes_ch' => 5,
  _ when id.startsWith('ch_') => 10,
  _ => 28,
};

/// Taille estimée du téléchargement, en octets.
int estimateBytes(
  LatLngBounds b,
  int minZoom,
  int maxZoom,
  List<OfflineSource> sources,
) => sources.fold(
  0,
  (n, s) =>
      n +
      countTiles(b, minZoom, math.min(maxZoom, s.maxZoom)) *
          _tileKb(s.id) *
          1024,
);

const maxTilesPerDownload = 30000;

/// Écran « Télécharger les cartes » pour la zone visible de la carte.
class DownloadScreen extends StatefulWidget {
  const DownloadScreen({
    super.key,
    required this.bounds,
    required this.zoom,
    required this.baseLayerId,
  });
  final LatLngBounds bounds;
  final double zoom;
  final String baseLayerId;

  @override
  State<DownloadScreen> createState() => _DownloadScreenState();
}

class _DownloadScreenState extends State<DownloadScreen> {
  final _dl = TileDownloader();
  late String _base = offlineBaseSources.any((s) => s.id == widget.baseLayerId)
      ? widget.baseLayerId
      : offlineBaseSources.first.id;
  bool _slopes = true;
  late int _minZoom = widget.zoom.floor().clamp(5, 15);
  late int _maxZoom = math.max(_minZoom, math.min(16, _minZoom + 4));
  List<OfflineZone> _zones = [];
  int _size = 0;

  @override
  void initState() {
    super.initState();
    _dl.addListener(_onDl);
    _refresh();
  }

  @override
  void dispose() {
    _dl.cancel();
    _dl.removeListener(_onDl);
    super.dispose();
  }

  void _onDl() {
    if (!mounted) return;
    setState(() {});
    if (!_dl.running) _refresh();
  }

  Future<void> _refresh() async {
    final z = await loadZones();
    final s = await offlineSize();
    if (mounted) {
      setState(() {
        _zones = z;
        _size = s;
      });
    }
  }

  List<OfflineSource> get _sources => [
    offlineBaseSources.firstWhere((s) => s.id == _base),
    if (_slopes) ...offlineSlopeSources,
  ];

  int get _count => _sources.fold(
    0,
    (n, s) =>
        n + countTiles(widget.bounds, _minZoom, math.min(_maxZoom, s.maxZoom)),
  );

  Future<void> _start() async {
    final name = offlineBaseSources.firstWhere((s) => s.id == _base).name;
    await _dl.run(
      OfflineZone(
        name: name,
        bounds: widget.bounds,
        minZoom: _minZoom,
        maxZoom: _maxZoom,
        sources: [for (final s in _sources) s.id],
        date: DateTime.now(),
      ),
      _sources,
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _count;
    final tooMany = count > maxTilesPerDownload;
    final b = widget.bounds;
    final km = const Distance();
    final wKm = km.as(LengthUnit.Kilometer, b.northWest, b.northEast);
    final hKm = km.as(LengthUnit.Kilometer, b.northWest, b.southWest);
    return Scaffold(
      appBar: AppBar(title: const Text('Télécharger les cartes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Zone : la partie de carte affichée (environ '
            '${wKm.round()} × ${hKm.round()} km).',
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _base,
            decoration: const InputDecoration(
              labelText: 'Fond de carte',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final s in offlineBaseSources)
                DropdownMenuItem(value: s.id, child: Text(s.name)),
            ],
            onChanged: _dl.running
                ? null
                : (v) => setState(() => _base = v ?? _base),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Inclure les pentes > 30°'),
            value: _slopes,
            onChanged: _dl.running
                ? null
                : (v) => setState(() => _slopes = v ?? false),
          ),
          Text('Niveau de détail : zoom $_minZoom à $_maxZoom'),
          RangeSlider(
            values: RangeValues(_minZoom.toDouble(), _maxZoom.toDouble()),
            min: 5,
            max: 17,
            divisions: 12,
            labels: RangeLabels('$_minZoom', '$_maxZoom'),
            onChanged: _dl.running
                ? null
                : (v) => setState(() {
                    _minZoom = v.start.round();
                    _maxZoom = v.end.round();
                  }),
          ),
          Text(
            '$count tuiles · environ '
            '${formatBytes(estimateBytes(b, _minZoom, _maxZoom, _sources))}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: tooMany ? Colors.red : null,
            ),
          ),
          if (tooMany)
            const Text(
              'Trop de tuiles : réduisez le zoom maximum ou zoomez sur une '
              'zone plus petite.',
              style: TextStyle(color: Colors.red),
            ),
          const SizedBox(height: 12),
          if (_dl.running) ...[
            LinearProgressIndicator(
              value: _dl.total == 0 ? null : _dl.done / _dl.total,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_dl.done} / ${_dl.total}'
                    '${_dl.failed > 0 ? ' · ${_dl.failed} échecs' : ''}',
                  ),
                ),
                TextButton(onPressed: _dl.cancel, child: const Text('Annuler')),
              ],
            ),
          ] else
            FilledButton.icon(
              onPressed: tooMany || count == 0 ? null : _start,
              icon: const Icon(Icons.download),
              label: const Text('Télécharger'),
            ),
          if (_dl.error != null)
            Text(_dl.error!, style: const TextStyle(color: Colors.red)),
          if (!_dl.running && _dl.total > 0 && _dl.failed > 0)
            Text(
              '${_dl.failed} tuiles n\'ont pas pu être téléchargées : '
              'relancez pour les reprendre.',
            ),
          const SizedBox(height: 8),
          const Text(
            'Les cartes téléchargées s\'affichent sans réseau. OpenTopoMap '
            'n\'autorise pas le téléchargement en masse et n\'est pas proposé.',
            style: TextStyle(fontSize: 12),
          ),
          const Divider(height: 32),
          Text(
            'Zones téléchargées · ${formatBytes(_size)} utilisés',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (_zones.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Aucune pour l\'instant.'),
            ),
          for (final z in _zones)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.map_outlined),
              title: Text(z.name),
              subtitle: Text(
                'Zoom ${z.minZoom}–${z.maxZoom} · '
                '${z.date.day}/${z.date.month}/${z.date.year}'
                '${z.sources.any((s) => s.startsWith('slopes')) ? ' · pentes' : ''}',
              ),
              trailing: IconButton(
                tooltip: 'Supprimer',
                icon: const Icon(Icons.delete_outline),
                onPressed: _dl.running
                    ? null
                    : () async {
                        await deleteZone(z);
                        _refresh();
                      },
              ),
            ),
        ],
      ),
    );
  }
}
