import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../avalanche_bulletin.dart';
import '../huts.dart';
import '../kept_files.dart';
import '../map_download.dart' show maxQuickTiles;
import '../offline.dart';
import '../om_cache.dart' show omSaveNow;
import '../snow.dart';
import '../snow_day.dart';
import '../weather.dart';

/// « Préparer sa sortie » : télécharge une zone pour s'en servir sans réseau.

/// Nom d'une zone dont le lieu n'est pas connu.
const tripDefaultName = 'Ma zone';

/// Ce qu'une sortie préparée peut contenir.
enum TripPart {
  carte('Carte'),
  pente('Pentes > 30°'),
  meteo('Météo'),
  avalanche('Bulletin avalanche'),
  refuges('Refuges');

  const TripPart(this.label);
  final String label;
}

/// Niveaux de détail de la carte : zoom maximum téléchargé.
const tripLevels = [(14, 'Randonnée'), (16, 'Détaillé'), (18, 'Maximum')];

/// Premier zoom téléchargé : la vallée entière, pour se repérer.
const tripMinZoom = 11;

/// Poids d'une donnée sans images dans la barre d'avancement, en images.
const _partWeight = 15;

/// Au plus tant de fiches de refuges par zone, pour ménager les serveurs.
const _maxHutDetails = 60;

final _swiss = LatLngBounds(
  const LatLng(45.8, 5.95),
  const LatLng(47.85, 10.5),
);
final _france = LatLngBounds(const LatLng(41.3, -5.2), const LatLng(51.1, 9.6));

/// Cartes des pentes utiles dans [b] : IGN en France, swisstopo en Suisse.
List<OfflineSource> tripSlopes(LatLngBounds b) => [
  for (final s in offlineSlopeSources)
    if ((s.id == 'slopes_ch' ? _swiss : _france).isOverlapping(b)) s,
];

int tripCount(LatLngBounds b, int maxZoom, List<OfflineSource> sources) =>
    sources.fold(
      0,
      (n, s) => n + countTiles(b, tripMinZoom, math.min(maxZoom, s.maxZoom)),
    );

/// Zone trop grande, même avec le niveau le plus simple.
bool tripTooBig(LatLngBounds b) =>
    countTiles(b, tripMinZoom, tripLevels.first.$1) > maxQuickTiles;

/// Largeur et hauteur de la zone, comme « 7,8 × 8,0 km ».
String tripSize(LatLngBounds b) {
  const d = Distance();
  String km(LatLng to) {
    final v = d.as(LengthUnit.Meter, b.northWest, to) / 1000;
    return v < 9.95
        ? v.toStringAsFixed(1).replaceAll('.', ',')
        : '${v.round()}';
  }

  return '${km(b.northEast)} × ${km(b.southWest)} km';
}

/// Comme « moins d'une minute » ou « environ 3 min ».
String tripDuration(int tiles) {
  final min = (tiles * tileInterval.inMilliseconds / 60000).ceil();
  return min <= 1 ? 'moins d\'une minute' : 'environ $min min';
}

/// Images de la zone : fond de carte et pentes.
List<OfflineSource> tripSources(OfflineZone z) => [
  for (final s in [...offlineBaseSources, ...offlineSlopeSources])
    if (z.sources.contains(s.id)) s,
];

/// Refuges des sorties préparées qui touchent [b], pour la carte sans réseau.
Future<List<Hut>> keptHuts(LatLngBounds b) async {
  final out = <(int?, int?), Hut>{};
  for (final z in await loadZones()) {
    if (!z.content.contains(TripPart.refuges.name)) continue;
    if (!z.bounds.isOverlapping(b)) continue;
    final bytes = await readKept(Kept.huts, hutsKeyOf(z));
    if (bytes == null) continue;
    try {
      for (final j in jsonDecode(utf8.decode(bytes)) as List) {
        final h = Hut.fromJson((j as Map).cast<String, dynamic>());
        out[(h.riId, h.c2cId)] = h;
      }
    } catch (_) {}
  }
  return out.values.toList();
}

/// Préparation en cours et sorties prêtes. Une seule préparation à la fois ;
/// elle continue quand ses fenêtres sont fermées.
class TripPrep extends ChangeNotifier {
  TripPrep({
    this.weather = _fetchWeather,
    this.avalanche = _fetchAvalanche,
    this.huts = _fetchHuts,
    TileDownloader? tiles,
  }) : _tiles = tiles ?? TileDownloader() {
    _tiles.addListener(notifyListeners);
  }

  /// Chargements de chaque donnée, remplacés dans les tests. Ils lèvent une
  /// erreur quand la donnée manque ou n'a pas pu être mise à jour.

  /// Rend l'heure de la prévision, qui peut dater d'avant.
  final Future<DateTime?> Function(LatLng p) weather;
  final Future<void> Function(LatLngBounds b, LatLng p) avalanche;
  final Future<void> Function(OfflineZone z, bool Function() stop) huts;
  final TileDownloader _tiles;

  List<OfflineZone> zones = [];

  /// Zone en préparation, puis son résultat jusqu'à la suivante.
  OfflineZone? current;
  bool running = false;
  bool cancelled = false;
  int _partsDone = 0, _parts = 0, _tileTotal = 0;
  bool _onTiles = false;

  int get _total => _tileTotal + _parts * _partWeight;
  int get _done => _partsDone * _partWeight + (_onTiles ? _tiles.done : 0);

  /// Avancement, de 0 à 100.
  int get percent => _total == 0 ? 0 : (_done * 100 / _total).floor();
  String get remaining => tripDuration(_total - _done);

  Future<void> load() async {
    zones = [
      for (final z in await loadZones())
        if (z.isTrip) z,
    ];
    notifyListeners();
  }

  void cancel() {
    if (!running) return;
    cancelled = true;
    _tiles.cancel();
    notifyListeners();
  }

  Future<void> delete(OfflineZone z) async {
    await deleteZone(z);
    if (identical(current, z)) current = null;
    await load();
  }

  Future<void> _store(OfflineZone z) async {
    final all = await loadZones();
    final i = all.indexWhere((o) => o.isTrip && o.date == z.date);
    i < 0 ? all.add(z) : all[i] = z;
    await saveZones(all);
    current = z;
    zones = [
      for (final o in all)
        if (o.isTrip) o,
    ];
  }

  /// Prépare [z], ou la met à jour : les images déjà là ne sont pas
  /// redemandées, les autres données sont rechargées.
  Future<void> run(OfflineZone z) async {
    if (running) return;
    running = true;
    cancelled = _onTiles = false;
    _partsDone = 0;
    final wanted = {
      for (final p in TripPart.values)
        if (z.content.contains(p.name)) p,
    };
    final sources = tripSources(z);
    _tileTotal = tripCount(z.bounds, z.maxZoom, sources);
    _parts = wanted
        .where((p) => p != TripPart.carte && p != TripPart.pente)
        .length;
    current = z;
    notifyListeners();
    final point = z.point ?? z.bounds.center;
    final missing = <String>[];
    OfflineZone copy({required bool complete, DateTime? updated}) =>
        OfflineZone(
          name: z.name,
          bounds: z.bounds,
          minZoom: z.minZoom,
          maxZoom: z.maxZoom,
          sources: z.sources,
          date: z.date,
          point: point,
          content: z.content,
          missing: [...missing],
          updated: updated ?? z.updated,
          complete: complete,
        );
    try {
      // Gardée dès le début : si Spot est fermé en route, la zone reste dans
      // la liste, à reprendre ou à supprimer.
      await _store(copy(complete: false));
      await keepTripWeather(zones);
      Future<void> part(TripPart p, Future<void> Function() get) async {
        if (!wanted.contains(p) || cancelled) return;
        try {
          await get();
        } catch (_) {
          missing.add(p.name);
        }
        _partsDone++;
        notifyListeners();
      }

      // Le plus léger et le plus utile d'abord, la carte ensuite.
      DateTime? forecast;
      await part(TripPart.meteo, () async => forecast = await weather(point));
      await part(TripPart.avalanche, () => avalanche(z.bounds, point));
      await part(TripPart.refuges, () => huts(z, () => cancelled));
      final updated = forecast ?? DateTime.now();
      if (!cancelled && sources.isNotEmpty) {
        _onTiles = true;
        await _tiles.run(z, sources, save: false);
        if (_tiles.failed > 0 || _tiles.error != null) {
          missing.insert(0, TripPart.carte.name);
        }
      }
      await _store(copy(complete: !cancelled, updated: updated));
    } catch (_) {
      // Écriture impossible (mémoire pleine) : rien de plus à garder.
      missing.add(TripPart.carte.name);
      current = copy(complete: false);
    } finally {
      running = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _tiles.cancel();
    _tiles.removeListener(notifyListeners);
    super.dispose();
  }
}

Future<DateTime?> _fetchWeather(LatLng p) async {
  final w = await fetchWeather(p);
  if (w.hours.isEmpty) throw Exception('Aucune prévision ici');
  // Données de la fiche : type et densité de la neige. Sans elles, la fiche
  // affiche « — », la météo reste utile.
  try {
    await Future.wait([fetchSnowForecast(p), fetchSnowDensity(p)]);
  } catch (_) {}
  await omSaveNow();
  return weatherFetchedAt(p);
}

Future<void> _fetchAvalanche(LatLngBounds b, LatLng p) async {
  final before = keptReads;
  final data = await fetchAvalanche();
  final regions = {
    for (final q in [
      p,
      b.center,
      b.northWest,
      b.northEast,
      b.southWest,
      b.southEast,
    ])
      ?data.regionAt(q)?.id,
  };
  var found = false;
  for (final id in regions) {
    for (final d in data.days) {
      if (await fetchAvalancheBulletin(id, d.date) != null) found = true;
    }
  }
  if (!found) throw Exception('Aucun bulletin ici');
  if (keptReads > before) throw Exception('Bulletin pas mis à jour');
}

Future<void> _fetchHuts(OfflineZone z, bool Function() stop) async {
  final r = await fetchHuts(
    southWest: z.bounds.southWest,
    northEast: z.bounds.northEast,
    water: true,
  );
  await writeKept(
    Kept.huts,
    hutsKeyOf(z),
    utf8.encode(jsonEncode([for (final h in r.huts) h.toJson()])),
  );
  final list = [
    for (final h in r.huts)
      if (h.kind != HutKind.water) h,
  ].take(_maxHutDetails).toList();
  var next = 0, failed = 0;
  Future<void> worker() async {
    while (next < list.length && !stop()) {
      final h = list[next++];
      try {
        await fetchHutDetails(h);
      } catch (_) {
        failed++;
      }
    }
  }

  await Future.wait([for (var i = 0; i < 4; i++) worker()]);
  if (r.missing != null || failed > 0) throw Exception('Refuges incomplets');
}

/// La préparation de l'appli.
final tripPrep = TripPrep();
