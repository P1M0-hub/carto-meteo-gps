import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show ZLibDecoder, ZLibEncoder;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import 'satellite_store.dart';

/// Enneigement vu par satellite : images Sentinel-2 du programme Copernicus
/// (20 m), gratuites et sans clé dans le dépôt public « sentinel-cogs »
/// (Element 84 / AWS).
///
/// Le service de cartes de neige tout prêt de Copernicus
/// (cryo.land.copernicus.eu) ne répond plus, et son remplaçant demande un
/// compte et un quota. On part donc des images elles-mêmes, tuile par tuile :
/// 1. classement officiel de l'image (SCL) : neige, sol nu, nuage, ombre… ;
/// 2. dans les ombres (faces nord en hiver), que ce classement ne tranche
///    pas, indice de neige NDSI = (vert - infrarouge) / (vert + infrarouge) ;
/// 3. sous les nuages, passage précédent du satellite, jusqu'à 30 jours.
///
/// De loin (zooms 7 à 9), seul le classement officiel est lu, en version
/// réduite ; les ombres sont alors estimées d'après leurs voisines.
///
/// Une zone nouvelle se charge en 10 à 25 s et pèse 5 à 15 Mo. La carte
/// calculée (quelques Ko) est donc gardée sur l'appareil : ensuite, seuls les
/// nouveaux passages du satellite sont lus, selon l'âge des données (voir
/// [SnowAge]).

const satelliteSnowAttribution =
    'Contient des données Copernicus Sentinel modifiées';

/// Zooms des tuiles : au-delà de 12, l'image (20 m) est agrandie. En deçà de
/// [satelliteDetailZoom], carte simplifiée (voir [_composeWide]) ; en deçà de
/// 7, il faudrait lire trop de passages.
const satelliteMinZoom = 7;
const satelliteDetailZoom = 10;
const satelliteMaxNativeZoom = 12;

const satelliteSnowColor = Color(0xFF1E88E5);
const satelliteBareColor = Color(0xFFC9A66B);

/// Âge maximal d'une image.
const _maxAgeDays = 30;

const _bucket = 'https://sentinel-cogs.s3.us-west-2.amazonaws.com';

// ---------------------------------------------------------------------------
// Découpage des images Sentinel-2 : carrés MGRS de 100 km en UTM.

/// Coordonnées UTM (WGS84, hémisphère nord) dans la zone donnée.
(double, double) toUtm(double lat, double lon, int zone) {
  const a = 6378137.0, e2 = 0.00669437999014, k0 = 0.9996;
  const ep2 = e2 / (1 - e2);
  final phi = lat * math.pi / 180;
  final dl = (lon - (zone * 6 - 183)) * math.pi / 180;
  final s = math.sin(phi), c = math.cos(phi), t = s / c;
  final n = a / math.sqrt(1 - e2 * s * s);
  final t2 = t * t, c2 = ep2 * c * c, p = dl * c;
  final m =
      a *
      ((1 - e2 / 4 - 3 * e2 * e2 / 64 - 5 * e2 * e2 * e2 / 256) * phi -
          (3 * e2 / 8 + 3 * e2 * e2 / 32 + 45 * e2 * e2 * e2 / 1024) *
              math.sin(2 * phi) +
          (15 * e2 * e2 / 256 + 45 * e2 * e2 * e2 / 1024) * math.sin(4 * phi) -
          (35 * e2 * e2 * e2 / 3072) * math.sin(6 * phi));
  final east =
      500000 +
      k0 *
          n *
          (p +
              (1 - t2 + c2) * math.pow(p, 3) / 6 +
              (5 - 18 * t2 + t2 * t2 + 72 * c2 - 58 * ep2) *
                  math.pow(p, 5) /
                  120);
  final north =
      k0 *
      (m +
          n *
              t *
              (p * p / 2 +
                  (5 - t2 + 9 * c2 + 4 * c2 * c2) * math.pow(p, 4) / 24 +
                  (61 - 58 * t2 + t2 * t2 + 600 * c2 - 330 * ep2) *
                      math.pow(p, 6) /
                      720));
  return (east, north);
}

/// Carré MGRS de 100 km : zone UTM, colonne et ligne en centaines de km.
@immutable
class MgrsSquare {
  const MgrsSquare(this.zone, this.col, this.row);
  final int zone, col, row;

  /// Chemin dans le dépôt, par exemple « 32/T/LR ».
  String get path {
    const cols = ['ABCDEFGH', 'JKLMNPQR', 'STUVWXYZ'];
    const rows = 'ABCDEFGHJKLMNPQRSTUV';
    const bands = 'CDEFGHJKLMNPQRSTUVWX';
    // Latitude du centre, à mieux que 0,1° près : suffit pour la bande de 8°.
    final lat = (row + 0.5) * 100000 / 0.9996 / 111132.95 + 0.14;
    return '$zone/${bands[((lat + 80) / 8).floor().clamp(0, 19)]}/'
        '${cols[(zone - 1) % 3][col - 1]}'
        '${rows[(row + (zone.isEven ? 5 : 0)) % 20]}';
  }

  @override
  bool operator ==(Object other) =>
      other is MgrsSquare &&
      other.zone == zone &&
      other.col == col &&
      other.row == row;
  @override
  int get hashCode => Object.hash(zone, col, row);
}

/// Carrés qui peuvent couvrir un point : sa zone UTM et, près d'une limite de
/// zone, la zone voisine (certains carrés de bord n'existent que d'un côté).
Iterable<MgrsSquare> squaresAt(double lat, double lon) sync* {
  final zone = ((lon + 180) / 6).floor() + 1;
  final inZone = lon + 180 - (zone - 1) * 6;
  for (final z in [
    zone,
    if (inZone < 0.6) zone - 1,
    if (inZone > 5.4) zone + 1,
  ]) {
    final (e, n) = toUtm(lat, lon, z);
    final col = (e / 100000).floor();
    if (col >= 1 && col <= 8) yield MgrsSquare(z, col, (n / 100000).floor());
  }
}

// ---------------------------------------------------------------------------
// Lecture partielle des images (GeoTIFF « cloud optimized »).

final _client = http.Client();

/// Limite le nombre de requêtes simultanées. Les dernières demandées passent
/// d'abord : ce sont celles de la zone à l'écran.
class _Gate {
  _Gate(this.free);
  int free;
  final _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() f) async {
    if (free > 0) {
      free--;
    } else {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future;
    }
    try {
      return await f();
    } finally {
      if (_waiting.isEmpty) {
        free++;
      } else {
        _waiting.removeLast().complete();
      }
    }
  }
}

final _gate = _Gate(24);

/// Image annoncée dans la liste mais absente du dépôt.
class _Missing implements Exception {}

Future<Uint8List> _get(String path, {int? from, int? length}) =>
    _gate.run(() async {
      Future<http.Response> ask() => _client
          .get(
            Uri.parse('$_bucket/$path'),
            headers: from == null
                ? null
                : {'Range': 'bytes=$from-${from + length! - 1}'},
          )
          .timeout(const Duration(seconds: 30));
      http.Response res;
      try {
        res = await ask();
      } on http.ClientException {
        // Une tuile demande des dizaines de lectures : une seule coupure ne
        // doit pas la faire échouer.
        res = await ask();
      }
      if (res.statusCode == 404) throw _Missing();
      if (res.statusCode != 200 && res.statusCode != 206) {
        throw Exception('Images satellite : erreur ${res.statusCode}');
      }
      return res.bodyBytes;
    });

/// Garde les dernières valeurs lues, dans la limite d'une taille totale.
/// Un échec n'est pas gardé : la lecture suivante réessaie.
class _Lru<T> {
  _Lru(this.maxSize, this.sizeOf);
  final int maxSize;
  final int Function(T) sizeOf;
  final _items = <String, Future<T>>{};
  final _sizes = <String, int>{};
  var _total = 0;

  Future<T> get(String key, Future<T> Function() load) {
    final known = _items.remove(key);
    if (known != null) return _items[key] = known;
    final f = load();
    _items[key] = f;
    f.then(
      (v) {
        if (!identical(_items[key], f)) return;
        _total += _sizes[key] = sizeOf(v);
        while (_total > maxSize && _items.length > 1) {
          final old = _items.keys.first;
          _items.remove(old);
          _total -= _sizes.remove(old) ?? 0;
        }
      },
      onError: (_) {
        if (identical(_items[key], f)) _items.remove(key);
      },
    );
    return f;
  }

  bool has(String key) => _items.containsKey(key);
}

/// Un niveau de détail de l'image.
class CogLevel {
  CogLevel(this.width, this.height, this.tile, this.offsets, this.counts);
  final int width, height, tile;
  final List<int> offsets, counts;
  int get across => (width + tile - 1) ~/ tile;
}

/// En-tête d'un GeoTIFF en tuiles, compressé en deflate.
class Cog {
  Cog(this.levels, this.left, this.top, this.span, this.bytes, this.predictor);
  final List<CogLevel> levels;

  /// Coin nord-ouest (UTM) et largeur de l'image en mètres.
  final double left, top, span;

  /// Octets par pixel (1 ou 2).
  final int bytes;
  final bool predictor;

  static Cog? parse(Uint8List b) {
    if (b.length < 8 || b[0] != 0x49 || b[1] != 0x49) return null;
    final d = ByteData.sublistView(b);
    const e = Endian.little;
    final levels = <CogLevel>[];
    double? left, top, span;
    var bytes = 1, predictor = false;
    for (var ifd = d.getUint32(4, e); ifd != 0;) {
      final n = d.getUint16(ifd, e);
      final tags = <int, List<num>>{};
      for (var i = 0; i < n; i++) {
        final p = ifd + 2 + i * 12;
        final type = d.getUint16(p + 2, e), count = d.getUint32(p + 4, e);
        final size = switch (type) {
          3 => 2,
          4 => 4,
          12 => 8,
          _ => 0,
        };
        if (size == 0) continue;
        final at = count * size <= 4 ? p + 8 : d.getUint32(p + 8, e);
        if (at + count * size > b.length) return null;
        tags[d.getUint16(p, e)] = [
          for (var k = 0; k < count; k++)
            switch (type) {
              3 => d.getUint16(at + k * 2, e),
              4 => d.getUint32(at + k * 4, e),
              _ => d.getFloat64(at + k * 8, e),
            },
        ];
      }
      final width = tags[256]?.first.toInt(), height = tags[257]?.first.toInt();
      final tile = tags[322]?.first.toInt();
      final offsets = tags[324], counts = tags[325];
      if (width == null ||
          height == null ||
          tile == null ||
          offsets == null ||
          counts == null ||
          tags[259]?.first != 8) {
        return null;
      }
      if (levels.isEmpty) {
        final scale = tags[33550], tie = tags[33922];
        if (scale == null || tie == null || tie.length < 5) return null;
        left = tie[3].toDouble();
        top = tie[4].toDouble();
        span = width * scale.first.toDouble();
        bytes = (tags[258]?.first ?? 8) ~/ 8;
        predictor = tags[317]?.first == 2;
      }
      levels.add(
        CogLevel(width, height, tile, offsets.cast<int>(), counts.cast<int>()),
      );
      ifd = d.getUint32(ifd + 2 + n * 12, e);
    }
    if (levels.isEmpty) return null;
    return Cog(levels, left!, top!, span!, bytes, predictor);
  }

  /// Niveau de [width] pixels de large (les images ont les mêmes réductions).
  CogLevel? levelOf(int width) {
    for (final l in levels) {
      if (l.width == width) return l;
    }
    return null;
  }
}

/// Décompresse une tuile interne en valeurs de pixels.
Uint16List decodeCogTile(Uint8List data, int tile, int bytes, bool predictor) {
  final raw = const ZLibDecoder().decodeBytes(data);
  final out = Uint16List(tile * tile);
  final mask = bytes == 2 ? 0xFFFF : 0xFF;
  for (var y = 0, k = 0; y < tile; y++) {
    var prev = 0;
    for (var x = 0; x < tile; x++, k++) {
      var v = bytes == 2 ? raw[k * 2] | raw[k * 2 + 1] << 8 : raw[k];
      if (predictor) v = prev = (v + prev) & mask;
      out[k] = v;
    }
  }
  return out;
}

/// Début de fichier à lire pour connaître la place des tuiles internes.
const _headerSize = 16384, _sclHeaderSize = 4096;
final _headers = _Lru<Cog>(1500, (_) => 1);
final _tiles = _Lru<Uint16List>(64 << 20, (t) => t.lengthInBytes);

Future<Cog> _header(String file) => _headers.get(file, () async {
  final b = await _get(
    file,
    from: 0,
    length: file.endsWith('SCL.tif') ? _sclHeaderSize : _headerSize,
  );
  final c = Cog.parse(b);
  if (c == null) throw Exception('Image satellite illisible');
  return c;
});

/// Tuiles internes [indexes] d'un niveau. Celles qui se suivent dans le
/// fichier se lisent en une seule requête.
Future<Map<int, Uint16List>> _cogTiles(
  String file,
  Cog cog,
  CogLevel l,
  Iterable<int> indexes,
) async {
  final wanted = [
    for (final i in indexes)
      if (i < l.offsets.length && l.counts[i] > 0) i,
  ]..sort((a, b) => l.offsets[a].compareTo(l.offsets[b]));
  String key(int i) => '$file#${l.width}#$i';
  int end(int i) => l.offsets[i] + l.counts[i];

  final groups = <List<int>>[];
  for (final i in wanted) {
    if (_tiles.has(key(i))) continue;
    if (groups.isNotEmpty && l.offsets[i] - end(groups.last.last) < 16384) {
      groups.last.add(i);
    } else {
      groups.add([i]);
    }
  }
  final loading = {
    for (final i in wanted)
      if (_tiles.has(key(i)))
        i: _tiles.get(key(i), () => throw StateError(file)),
  };
  for (final g in groups) {
    final from = l.offsets[g.first];
    final data = _get(file, from: from, length: end(g.last) - from);
    for (final i in g) {
      loading[i] = _tiles.get(key(i), () async {
        final start = l.offsets[i] - from;
        return decodeCogTile(
          Uint8List.sublistView(await data, start, start + l.counts[i]),
          l.tile,
          cog.bytes,
          cog.predictor,
        );
      });
    }
  }
  return Map.fromIterables(loading.keys, await Future.wait(loading.values));
}

// ---------------------------------------------------------------------------
// Passages du satellite.

/// Un passage du satellite sur un carré.
class SatelliteScene {
  const SatelliteScene(this.path, this.day);
  final String path;
  final DateTime day;
}

/// Passages d'une réponse de liste S3.
List<SatelliteScene> parseScenes(String xml) => [
  for (final m in RegExp(
    r'<Prefix>([^<]*_(\d{4})(\d{2})(\d{2})_\d+_L2A/)</Prefix>',
  ).allMatches(xml))
    SatelliteScene(
      m[1]!,
      DateTime(int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!)),
    ),
];

final _sceneLists = <MgrsSquare, (DateTime, Future<List<SatelliteScene>>)>{};

/// Passages des 30 derniers jours, le plus récent d'abord (liste relue
/// toutes les heures).
Future<List<SatelliteScene>> _scenes(MgrsSquare s) {
  final now = DateTime.now();
  final known = _sceneLists[s];
  if (known != null && now.difference(known.$1).inMinutes < 60) return known.$2;
  Future<List<SatelliteScene>> load() async {
    final oldest = DateTime(now.year, now.month, now.day - _maxAgeDays);
    final months = {
      for (var d = oldest; !d.isAfter(now); d = DateTime(d.year, d.month + 1))
        '${d.year}/${d.month}',
    };
    final lists = await Future.wait([
      for (final m in months)
        _get(
          '?list-type=2&delimiter=/&prefix=sentinel-s2-l2a-cogs/${s.path}/$m/',
        ),
    ]);
    final all = [
      for (final l in lists)
        for (final p in parseScenes(utf8.decode(l)))
          if (!p.day.isBefore(oldest)) p,
    ]..sort((a, b) => b.day.compareTo(a.day));
    return all;
  }

  final f = load();
  _sceneLists[s] = (now, f);
  f.then<void>(
    (_) {},
    onError: (_) {
      if (_sceneLists[s]?.$2 == f) _sceneLists.remove(s);
    },
  );
  return f;
}

// ---------------------------------------------------------------------------
// Neige ou non.

/// État d'un pixel. [unknown] : nuage ou hors image, à chercher dans un
/// passage plus ancien.
enum SnowPixel { unknown, snow, bare, water }

/// Classes SCL que seul l'indice de neige peut trancher : ombre du relief,
/// ombre de nuage, eau (souvent de la neige à l'ombre), non classé.
bool sclNeedsNdsi(int scl) => scl == 2 || scl == 3 || scl == 6 || scl == 7;

/// État d'un pixel d'après sa classe SCL.
SnowPixel sclPixel(int scl) => switch (scl) {
  11 => SnowPixel.snow,
  4 || 5 => SnowPixel.bare,
  _ => SnowPixel.unknown,
};

/// Pixel à l'ombre : réflectances (x 10 000) dans le vert (B03) et
/// l'infrarouge moyen (B11). La neige reste claire dans le vert et sombre
/// dans l'infrarouge ; l'eau est sombre dans les deux.
SnowPixel ndsiPixel(int scl, int green, int swir) {
  if (green + swir < 100) return SnowPixel.unknown;
  final ndsi = (green - swir) / (green + swir);
  if (ndsi > 0.25) {
    if (green >= (scl == 6 ? 1000 : 300)) return SnowPixel.snow;
    return scl == 6 ? SnowPixel.water : SnowPixel.unknown;
  }
  return SnowPixel.bare;
}

/// Jours depuis le début de 2015 (avant le premier Sentinel-2).
int _dayNumber(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2015)).inDays;

DateTime _dayOf(int n) => DateTime(2015, 1, 1 + n);

/// Tuile calculée : état de chaque pixel, date de l'image qui le montre (0 :
/// aucune) et passages déjà pris en compte.
class SatelliteTile {
  SatelliteTile(this.pixels, this.days, this.seen, {this.checked}) {
    var first = 0, last = 0;
    for (final d in days) {
      if (d == 0) continue;
      if (first == 0 || d < first) first = d;
      if (d > last) last = d;
    }
    if (last > 0) {
      oldest = _dayOf(first);
      newest = _dayOf(last);
    }
  }

  final Uint8List pixels;
  final Uint16List days;

  /// Chemins des passages.
  final Set<String> seen;

  /// Dernière fois que Spot a cherché de nouveaux passages.
  final DateTime? checked;
  DateTime? oldest, newest;

  SatelliteTile checkedAt(DateTime t) =>
      SatelliteTile(pixels, days, seen, checked: t);

  // La version 1 ne gardait pas l'heure de la vérification.
  static const _version = 2;

  Uint8List encode() {
    final head = utf8.encode(
      [checked?.millisecondsSinceEpoch ?? 0, ...seen].join('\n'),
    );
    final n = pixels.length;
    final raw = Uint8List(5 + head.length + n * 3);
    final d = ByteData.sublistView(raw)
      ..setUint8(0, _version)
      ..setUint32(1, head.length, Endian.little);
    raw
      ..setAll(5, head)
      ..setAll(5 + head.length, pixels);
    for (var k = 0, at = 5 + head.length + n; k < n; k++, at += 2) {
      d.setUint16(at, days[k], Endian.little);
    }
    return const ZLibEncoder().encodeBytes(raw);
  }

  /// Relit une tuile gardée, sans les pixels de plus de 30 jours ; null si
  /// elle est illisible ou entièrement périmée.
  static SatelliteTile? decode(Uint8List data, {DateTime? now}) {
    try {
      final raw = const ZLibDecoder().decodeBytes(data);
      final d = ByteData.sublistView(raw);
      final version = d.getUint8(0);
      if (version < 1 || version > _version) return null;
      final head = d.getUint32(1, Endian.little), at = 5 + head;
      const n = _size * _size;
      if (raw.length != at + n * 3) return null;
      final seen = utf8.decode(Uint8List.sublistView(raw, 5, at)).split('\n');
      final checked = version == 1 ? 0 : int.parse(seen.removeAt(0));
      final pixels = raw.sublist(at, at + n), days = Uint16List(n);
      final limit = _dayNumber(now ?? DateTime.now()) - _maxAgeDays;
      for (var k = 0; k < n; k++) {
        if (pixels[k] >= SnowPixel.values.length) return null;
        final day = d.getUint16(at + n + k * 2, Endian.little);
        if (day < limit) {
          pixels[k] = 0;
        } else {
          days[k] = day;
        }
      }
      final tile = SatelliteTile(
        pixels,
        days,
        seen.toSet(),
        checked: checked == 0
            ? null
            : DateTime.fromMillisecondsSinceEpoch(checked),
      );
      return tile.newest == null ? null : tile;
    } catch (_) {
      return null;
    }
  }
}

/// Âge des données gardées, depuis la dernière recherche de nouveaux passages
/// (règle de François) :
/// - [fresh], moins de 24 h : affichées sans rien télécharger ;
/// - [ask], de 24 h à 4 jours : affichées, et Spot demande s'il faut les
///   actualiser ;
/// - [old], au-delà : affichées pendant une mise à jour automatique.
enum SnowAge {
  fresh,
  ask,
  old;

  static SnowAge of(DateTime? checked, {DateTime? now}) {
    if (checked == null) return old;
    final age = (now ?? DateTime.now()).difference(checked);
    // Horloge du téléphone reculée : l'âge n'a plus de sens.
    if (age.isNegative || age > const Duration(days: 4)) return old;
    return age < const Duration(hours: 24) ? fresh : ask;
  }
}

/// Dernière réponse à « Charger des données plus récentes ? ». Elle vaut
/// quelque temps, pour ne pas redemander à chaque déplacement de la carte.
(DateTime, bool)? _answer;
const _answerLasts = Duration(hours: 4);

bool? get _recentAnswer {
  final a = _answer;
  if (a == null || DateTime.now().difference(a.$1) > _answerLasts) return null;
  return a.$2;
}

/// Pour les tests : oublie la réponse et les tuiles déjà vues.
@visibleForTesting
void satelliteReset() {
  _answer = null;
  _sceneLists.clear();
  _forced.clear();
  satelliteStatus
    ..failed = false
    .._dates.clear()
    .._checked.clear()
    .._tried.clear();
}

/// Faut-il chercher de nouveaux passages sans rien demander ?
bool _autoUpdate(DateTime? checked) => switch (SnowAge.of(checked)) {
  SnowAge.fresh => false,
  SnowAge.ask => _recentAnswer ?? false,
  SnowAge.old => true,
};

/// Montre l'heure des données et demande s'il faut les actualiser.
Future<bool> askSatelliteUpdate(BuildContext context, DateTime checked) async {
  final yes = await askUpdate(context, 'Enneigement Copernicus', checked);
  _answer = (DateTime.now(), yes);
  return yes;
}

/// La même question pour d'autres données gardées sur l'appareil.
Future<bool> askUpdate(
  BuildContext context,
  String title,
  DateTime checked,
) async {
  final day = DateFormat('EEEE d MMMM', 'fr_FR').format(checked);
  final hour = DateFormat('HH:mm', 'fr_FR').format(checked);
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(
            'Ces données ont été chargées le $day à $hour.\n\n'
            'Voulez-vous charger des données plus récentes ?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Garder celles-ci'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Actualiser'),
            ),
          ],
        ),
      ) ??
      false;
}

/// Passages à lire pour mettre à jour une tuile qui a déjà pris en compte
/// [seen]. Une image publiée en retard, plus ancienne que celles déjà vues
/// sur le même carré, n'apporterait rien.
List<SatelliteScene> newScenes(List<SatelliteScene> scenes, Set<String> seen) {
  DateTime? last;
  for (final s in scenes) {
    if (!seen.contains(s.path)) continue;
    if (last == null || s.day.isAfter(last)) last = s.day;
  }
  return [
    for (final s in scenes)
      if (!seen.contains(s.path) && (last == null || !s.day.isBefore(last))) s,
  ];
}

const _size = 256;

/// Passages dont les images B03 et B11 ont été demandées.
final _darkScenes = <String>{};

/// Passages lus en même temps, par carré de 100 km.
const _batchPerSquare = 4;

/// Un passage du satellite vu depuis une tuile de carte.
class _SceneView {
  _SceneView(this.scene, this._level, this._at, this._scl);
  final SatelliteScene scene;
  final CogLevel _level;

  /// Position de chaque pixel de la tuile dans l'image, -1 hors de l'image.
  final Int32List _at;
  final int Function(int) _scl;
  int Function(int)? _green, _swir;

  /// Pixels à l'ombre déjà traités, ou trop peu nombreux.
  bool darkDone = false;

  /// Ouvre l'image pour les pixels encore inconnus de [out] ; null si elle
  /// n'en couvre aucun.
  static Future<_SceneView?> open(
    SatelliteScene scene,
    (Float64List, Float64List) utm,
    double metersPerPixel,
    Uint8List out,
  ) async {
    final cog = await _header(_file(scene, 'SCL'));
    // Niveau le plus réduit qui garde le détail de la carte.
    final level = cog.levels.lastWhere(
      (l) => cog.span / l.width <= metersPerPixel * 1.5,
      orElse: () => cog.levels.first,
    );
    final res = cog.span / level.width;
    final at = Int32List(out.length)..fillRange(0, out.length, -1);
    final positions = <int>[];
    for (var k = 0; k < out.length; k++) {
      if (out[k] != 0) continue;
      final cx = ((utm.$1[k] - cog.left) / res).floor();
      final cy = ((cog.top - utm.$2[k]) / res).floor();
      if (cx < 0 || cy < 0 || cx >= level.width || cy >= level.height) continue;
      positions.add(at[k] = cy * level.width + cx);
    }
    if (positions.isEmpty) return null;
    final scl = await _read(scene, 'SCL', level.width, positions);
    return _SceneView(scene, level, at, scl);
  }

  static String _file(SatelliteScene s, String band) => '${s.path}$band.tif';

  /// Valeurs d'une image aux positions demandées (0 ailleurs), données dans
  /// le niveau large de [width] pixels. [light] lit un niveau plus
  /// réduit, bien plus léger.
  static Future<int Function(int)> _read(
    SatelliteScene scene,
    String band,
    int width,
    List<int> positions, {
    bool light = false,
  }) async {
    final file = _file(scene, band);
    final cog = await _header(file);
    // Quatre fois plus réduit (80 m au mieux), ou au plus près.
    final l = light
        ? cog.levels.lastWhere(
            (l) => l.width * 4 >= width,
            orElse: () => cog.levels.last,
          )
        : cog.levelOf(width);
    if (l == null) return (_) => 0;
    // Colonne et ligne de la position dans le niveau lu.
    int col(int p) => p % width * l.width ~/ width;
    int row(int p) => p ~/ width * l.width ~/ width;
    int tileOf(int p) => row(p) ~/ l.tile * l.across + col(p) ~/ l.tile;
    final data = await _cogTiles(file, cog, l, {
      for (final p in positions) tileOf(p),
    });
    return (p) {
      final t = data[tileOf(p)];
      return t == null ? 0 : t[row(p) % l.tile * l.tile + col(p) % l.tile];
    };
  }

  int sclAt(int k) => _at[k] < 0 ? 0 : _scl(_at[k]);

  /// Le bord des nuages est souvent pris pour de la neige.
  bool nearCloud(int k) {
    final w = _level.width, cx = _at[k] % w, cy = _at[k] ~/ w;
    for (final (dx, dy) in const [(-2, 0), (2, 0), (0, -2), (0, 2)]) {
      final nx = cx + dx, ny = cy + dy;
      if (nx < 0 || ny < 0 || nx >= w || ny >= _level.height) continue;
      final c = _scl(ny * w + nx);
      if (c == 8 || c == 9) return true;
    }
    return false;
  }

  Future<void> loadDark(List<int> pixels) async {
    final positions = [
      for (final k in pixels)
        if (sclNeedsNdsi(sclAt(k))) _at[k],
    ];
    final [green, swir] = await Future.wait([
      _read(scene, 'B03', _level.width, positions, light: true),
      _read(scene, 'B11', _level.width, positions, light: true),
    ]);
    _green = green;
    _swir = swir;
  }

  SnowPixel darkState(int k) {
    final green = _green, swir = _swir;
    if (green == null || swir == null || !sclNeedsNdsi(sclAt(k))) {
      return SnowPixel.unknown;
    }
    return ndsiPixel(sclAt(k), green(_at[k]), swir(_at[k]));
  }
}

/// Carrés à lire pour une tuile de carte (Web Mercator), coordonnées UTM de
/// ses pixels dans chaque zone, et taille d'un pixel.
({
  Set<MgrsSquare> squares,
  Map<int, (Float64List, Float64List)> utm,
  double metersPerPixel,
})
_tileGrid(int z, int x, int y) {
  final world = _size * math.pow(2, z);
  double lonAt(double px) => (x * _size + px) / world * 360 - 180;
  double latAt(double py) {
    final m = math.pi * (1 - 2 * (y * _size + py) / world);
    return math.atan((math.exp(m) - math.exp(-m)) / 2) * 180 / math.pi;
  }

  // Coordonnées UTM exactes tous les 16 pixels, interpolées entre deux.
  const step = 16, knots = _size ~/ step + 1;
  final squares = <MgrsSquare>{};
  for (var j = 0; j < knots; j++) {
    for (var i = 0; i < knots; i++) {
      squares.addAll(
        squaresAt(latAt(j * step.toDouble()), lonAt(i * step.toDouble())),
      );
    }
  }
  final utm = <int, (Float64List, Float64List)>{};
  for (final zone in {for (final s in squares) s.zone}) {
    final ke = Float64List(knots * knots), kn = Float64List(knots * knots);
    for (var j = 0; j < knots; j++) {
      for (var i = 0; i < knots; i++) {
        final (e, n) = toUtm(
          latAt(j * step + 0.5),
          lonAt(i * step + 0.5),
          zone,
        );
        ke[j * knots + i] = e;
        kn[j * knots + i] = n;
      }
    }
    final es = Float64List(_size * _size), ns = Float64List(_size * _size);
    for (var py = 0, k = 0; py < _size; py++) {
      final j = py ~/ step, fy = (py % step) / step;
      for (var px = 0; px < _size; px++, k++) {
        final a = j * knots + px ~/ step, fx = (px % step) / step;
        double mix(Float64List v) =>
            (v[a] * (1 - fx) + v[a + 1] * fx) * (1 - fy) +
            (v[a + knots] * (1 - fx) + v[a + knots + 1] * fx) * fy;
        es[k] = mix(ke);
        ns[k] = mix(kn);
      }
    }
    utm[zone] = (es, ns);
  }
  return (
    squares: squares,
    utm: utm,
    metersPerPixel:
        40075016.7 / world * math.cos(latAt(_size / 2) * math.pi / 180),
  );
}

/// Là où les nouveaux passages ne montrent rien, l'ancienne carte reste.
void _keepBase(Uint8List out, Uint16List days, SatelliteTile? base) {
  if (base == null) return;
  for (var k = 0; k < out.length; k++) {
    if (out[k] != 0) continue;
    out[k] = base.pixels[k];
    days[k] = base.days[k];
  }
}

// ---------------------------------------------------------------------------
// Carte simplifiée, vue de loin.

/// Une tuile couvre jusqu'à une vingtaine de carrés : peu à la fois, pour la
/// mémoire du téléphone.
final _wideGate = _Gate(3);

/// Un carré de 100 km vu depuis une tuile de carte.
class _WideSquare {
  _WideSquare(this.zone, this.scenes);
  final int zone;

  /// Passages, du plus récent au plus ancien.
  final List<SatelliteScene> scenes;
  var next = 0;

  /// Pixels de la tuile dans ce carré, et leur position dans l'image (la
  /// même pour tous les passages d'un carré).
  List<int>? pixels;
  final at = <int>[];
}

/// Début d'une image SCL : l'en-tête, puis les versions les plus réduites,
/// que [_composeWide] lit ainsi le plus souvent en une seule requête.
Future<Cog> _wideHeader(String file, double metersPerPixel) =>
    _headers.get(file, () async {
      final b = await _get(
        file,
        from: 0,
        length: metersPerPixel * 1.5 >= 320 ? 14336 : 40960,
      );
      final cog = Cog.parse(b);
      if (cog == null) throw Exception('Image satellite illisible');
      for (final l in cog.levels) {
        for (var i = 0; i < l.offsets.length; i++) {
          final from = l.offsets[i], to = from + l.counts[i];
          if (from == to || to > b.length) continue;
          await _tiles.get(
            '$file#${l.width}#$i',
            () async => decodeCogTile(
              Uint8List.sublistView(b, from, to),
              l.tile,
              cog.bytes,
              cog.predictor,
            ),
          );
        }
      }
      return cog;
    });

/// Compose une tuile vue de loin avec le seul classement SCL réduit (160 à
/// 320 m), quelques dizaines de Ko par passage. Les images qui tranchent les
/// ombres seraient vingt fois plus lourdes : on les estime (voir
/// [fillShade]).
Future<SatelliteTile?> _composeWide(
  List<List<(MgrsSquare, SatelliteScene)>> lists,
  Map<int, (Float64List, Float64List)> utm,
  double metersPerPixel, {
  SatelliteTile? base,
  bool Function()? cancelled,
}) => _wideGate.run(() async {
  final out = Uint8List(_size * _size), days = Uint16List(out.length);
  // Jour où un pixel a été vu à l'ombre, et nombre de fois où il a été
  // classé en eau ou en ombre.
  final shadeDay = Uint16List(out.length);
  final water = Uint8List(out.length), shade = Uint8List(out.length);
  final seen = {
    ...?base?.seen,
    for (final l in lists)
      for (final p in l) p.$2.path,
  };
  final squares = [
    for (final l in lists)
      if (l.isNotEmpty)
        _WideSquare(l.first.$1.zone, [for (final (_, p) in l) p]),
  ];

  Future<(_WideSquare, SatelliteScene, int Function(int))?> open(
    _WideSquare s,
    SatelliteScene scene,
  ) async {
    final Cog cog;
    try {
      cog = await _wideHeader(_SceneView._file(scene, 'SCL'), metersPerPixel);
      final level = cog.levels.lastWhere(
        (l) => cog.span / l.width <= metersPerPixel * 1.5,
        orElse: () => cog.levels.first,
      );
      final w = level.width;
      if (s.pixels == null) {
        final (es, ns) = utm[s.zone]!;
        final res = cog.span / w;
        final pixels = s.pixels = <int>[];
        for (var k = 0; k < out.length; k++) {
          final cx = ((es[k] - cog.left) / res).floor();
          final cy = ((cog.top - ns[k]) / res).floor();
          if (cx < 0 || cy < 0 || cx >= w || cy >= level.height) continue;
          pixels.add(k);
          s.at.add(cy * w + cx);
        }
      }
      if (s.pixels!.isEmpty) return null;
      return (s, scene, await _SceneView._read(scene, 'SCL', w, s.at));
    } on _Missing {
      // Image en cours de publication : à relire la prochaine fois.
      if (DateTime.now().difference(scene.day).inDays < 3) {
        seen.remove(scene.path);
      }
      return null;
    }
  }

  while (true) {
    if (cancelled?.call() ?? false) return null;
    final batch = <Future<(_WideSquare, SatelliteScene, int Function(int))?>>[];
    for (final s in squares) {
      // Carré assez rempli : inutile de remonter plus loin dans le temps. Les
      // pixels à l'ombre le restent d'un passage à l'autre.
      final pixels = s.pixels;
      if (pixels != null) {
        final left = pixels.where((k) => out[k] == 0 && shade[k] < 2).length;
        if (left <= pixels.length * 0.08) continue;
      }
      for (var n = 0; n < _batchPerSquare && s.next < s.scenes.length; n++) {
        batch.add(open(s, s.scenes[s.next++]));
      }
    }
    if (batch.isEmpty) break;
    final views = (await Future.wait(batch)).nonNulls.toList()
      ..sort((a, b) => b.$2.day.compareTo(a.$2.day));
    for (final (s, scene, scl) in views) {
      final pixels = s.pixels!, day = _dayNumber(scene.day);
      for (var i = 0; i < pixels.length; i++) {
        final k = pixels[i];
        if (out[k] != 0) continue;
        final c = scl(s.at[i]);
        final state = sclPixel(c);
        if (state != SnowPixel.unknown) {
          out[k] = state.index;
          days[k] = day;
        } else if (sclNeedsNdsi(c)) {
          if (shade[k] < 255) shade[k]++;
          if (c == 6 && water[k] < 255) water[k]++;
          if (shadeDay[k] == 0) shadeDay[k] = day;
        }
      }
    }
  }

  _keepBase(out, days, base);
  for (var k = 0; k < out.length; k++) {
    // Un lac est classé en eau presque à chaque passage ; une pente à
    // l'ombre, tantôt en eau, tantôt en ombre.
    if (out[k] == 0 && water[k] >= 2 && water[k] >= shade[k] * 0.8) {
      out[k] = SnowPixel.water.index;
      days[k] = shadeDay[k];
    }
  }
  fillShade(out, days, shadeDay);
  return SatelliteTile(out, days, seen, checked: DateTime.now());
});

/// Donne aux pixels encore inconnus de [out], vus à l'ombre le jour
/// [shadeDay] (0 : jamais), l'état le plus fréquent autour d'eux. Les nuages
/// restent sans couleur, et une grande zone d'ombre aussi en son milieu.
void fillShade(Uint8List out, Uint16List days, Uint16List shadeDay) {
  var todo = [
    for (var k = 0; k < out.length; k++)
      if (out[k] == 0 && shadeDay[k] != 0) k,
  ];
  for (var pass = 0; pass < 12 && todo.isNotEmpty; pass++) {
    final found = <(int, int)>[], rest = <int>[];
    for (final k in todo) {
      final x = k % _size, y = k ~/ _size;
      var snow = 0, bare = 0;
      for (
        var ny = math.max(0, y - 1);
        ny <= math.min(_size - 1, y + 1);
        ny++
      ) {
        for (
          var nx = math.max(0, x - 1);
          nx <= math.min(_size - 1, x + 1);
          nx++
        ) {
          final v = out[ny * _size + nx];
          if (v == SnowPixel.snow.index) snow++;
          if (v == SnowPixel.bare.index) bare++;
        }
      }
      if (snow + bare == 0) {
        rest.add(k);
      } else {
        found.add((k, (snow >= bare ? SnowPixel.snow : SnowPixel.bare).index));
      }
    }
    if (found.isEmpty) break;
    for (final (k, v) in found) {
      out[k] = v;
      days[k] = shadeDay[k];
    }
    todo = rest;
  }
}

/// Compose une tuile de carte (Web Mercator). [cancelled] arrête le travail
/// si la tuile n'est plus à l'écran (renvoie alors null). Avec [base], tuile
/// déjà calculée, seuls les nouveaux passages sont lus ; s'il n'y en a pas,
/// renvoie [base].
Future<SatelliteTile?> composeSatelliteTile(
  int z,
  int x,
  int y, {
  SatelliteTile? base,
  bool Function()? cancelled,
}) async {
  final (:squares, :utm, :metersPerPixel) = _tileGrid(z, x, y);

  final lists = await Future.wait([
    for (final s in squares)
      _scenes(s).then(
        (l) => [
          for (final p in base == null ? l : newScenes(l, base.seen)) (s, p),
        ],
      ),
  ]);
  if (base != null && lists.every((l) => l.isEmpty)) return base;
  if (z < satelliteDetailZoom) {
    return _composeWide(
      [for (final l in lists) l.toList()],
      utm,
      metersPerPixel,
      base: base,
      cancelled: cancelled,
    );
  }
  final scenes = [for (final l in lists) ...l]
    ..sort((a, b) => b.$2.day.compareTo(a.$2.day));

  final out = Uint8List(_size * _size);
  var left = out.length;
  final days = Uint16List(out.length);
  final seen = {
    ...?base?.seen,
    for (final l in lists)
      for (final p in l) p.$2.path,
  };

  // Par lots, du plus récent au plus ancien : les images d'un lot se lisent
  // en même temps, et on s'arrête dès que la tuile est remplie.
  final batch =
      _batchPerSquare *
      math.max<int>(1, lists.where((l) => l.isNotEmpty).length);
  for (var first = 0; first < scenes.length; first += batch) {
    if (left < out.length * 0.03) break;
    final views = [
      for (final v in await Future.wait([
        for (final (square, scene) in scenes.skip(first).take(batch))
          _SceneView.open(
            scene,
            utm[square.zone]!,
            metersPerPixel,
            out,
          ).onError<_Missing>((_, _) {
            // Image en cours de publication : à relire la prochaine fois.
            if (DateTime.now().difference(scene.day).inDays < 3) {
              seen.remove(scene.path);
            }
            return null;
          }),
      ]))
        ?v,
    ];
    if (cancelled?.call() ?? false) return null;

    while (true) {
      final dark = <int>[];
      for (var k = 0; k < out.length; k++) {
        if (out[k] != 0) continue;
        for (final v in views) {
          final scl = v.sclAt(k);
          if (sclNeedsNdsi(scl) && !v.darkDone) {
            dark.add(k);
            break;
          }
          final state = sclPixel(scl);
          if (state == SnowPixel.unknown ||
              (state == SnowPixel.snow && v.nearCloud(k))) {
            continue;
          }
          out[k] = state.index;
          days[k] = _dayNumber(v.scene.day);
          left--;
          break;
        }
      }
      // Pixels à l'ombre : l'indice de neige demande deux images de plus par
      // passage, bien plus lourdes. On prend le passage le plus récent parmi
      // ceux qui en montrent beaucoup, plutôt que tous.
      if (dark.isEmpty) break;
      final seen = [
        for (final v in views)
          v.darkDone ? 0 : dark.where((k) => sclNeedsNdsi(v.sclAt(k))).length,
      ];
      final most = seen.reduce(math.max);
      // De préférence un passage déjà lu pour une tuile voisine.
      var pick = [
        for (var i = 0; i < views.length; i++)
          seen[i] >= most * 0.4 && _darkScenes.contains(views[i].scene.path),
      ].indexOf(true);
      if (pick < 0) pick = seen.indexWhere((n) => n >= most * 0.6);
      final view = views[pick];
      view.darkDone = true;
      // Quelques pixels isolés ne valent pas ces images.
      if (most < 1300) {
        for (final v in views) {
          v.darkDone = true;
        }
        continue;
      }
      _darkScenes.add(view.scene.path);
      try {
        await view.loadDark(dark);
      } on _Missing {
        continue;
      }
      if (cancelled?.call() ?? false) return null;
      for (final k in dark) {
        final state = view.darkState(k);
        if (state == SnowPixel.unknown) continue;
        out[k] = state.index;
        days[k] = _dayNumber(view.scene.day);
        left--;
      }
    }
  }
  _keepBase(out, days, base);
  return SatelliteTile(out, days, seen, checked: DateTime.now());
}

// ---------------------------------------------------------------------------
// Affichage.

/// Avancement et dates des images affichées, pour le bandeau.
class SatelliteStatus extends ChangeNotifier {
  int _loading = 0;
  bool failed = false;
  final _dates = <(int, int, int), (DateTime, DateTime)>{};

  /// Dernière vérification des tuiles affichées, et dernier essai de mise à
  /// jour, réussi ou non.
  final _checked = <(int, int, int), DateTime?>{};
  final _tried = <(int, int, int), DateTime>{};

  bool get loading => _loading > 0;

  void _start() {
    _loading++;
    _notify();
  }

  void _end() {
    _loading--;
    _notify();
  }

  // Une tuile peut démarrer pendant la construction de l'écran.
  void _notify() => scheduleMicrotask(notifyListeners);

  /// Tuiles de la zone affichée.
  Iterable<(int, int, int)> tilesIn(LatLngBounds b, double zoom) sync* {
    final z = zoom.round().clamp(satelliteMinZoom, satelliteMaxNativeZoom);
    final n = 1 << z;
    int tx(double lon) => ((lon + 180) / 360 * n).floor();
    int ty(double lat) {
      final r = lat * math.pi / 180;
      return ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n)
          .floor();
    }

    for (var x = tx(b.west); x <= tx(b.east); x++) {
      for (var y = ty(b.north); y <= ty(b.south); y++) {
        yield (z, x, y);
      }
    }
  }

  /// Dates de la plus ancienne et de la plus récente image dans la zone.
  (DateTime, DateTime)? datesIn(LatLngBounds b, double zoom) {
    DateTime? oldest, newest;
    for (final t in tilesIn(b, zoom)) {
      final d = _dates[t];
      if (d == null) continue;
      if (oldest == null || d.$1.isBefore(oldest)) oldest = d.$1;
      if (newest == null || d.$2.isAfter(newest)) newest = d.$2;
    }
    return oldest == null ? null : (oldest, newest!);
  }

  /// Ce qu'il faut faire pour la zone affichée : tuiles à mettre à jour
  /// d'office ([update]), ou heure des données les plus anciennes à signaler
  /// ([ask]), une seule question pour toute la zone.
  ({List<(int, int, int)> update, DateTime? ask}) review(
    LatLngBounds b,
    double zoom,
  ) {
    final now = DateTime.now();
    final update = <(int, int, int)>[];
    DateTime? ask;
    for (final t in tilesIn(b, zoom)) {
      if (!_checked.containsKey(t)) continue;
      final checked = _checked[t];
      if (_autoUpdate(checked)) {
        // Sans réseau, on ne réessaie pas en boucle.
        final tried = _tried[t];
        if (tried == null || now.difference(tried).inMinutes >= 60) {
          update.add(t);
        }
      } else if (SnowAge.of(checked) == SnowAge.ask && _recentAnswer == null) {
        if (ask == null || checked!.isBefore(ask)) ask = checked;
      }
    }
    return (update: update, ask: ask);
  }
}

final satelliteStatus = SatelliteStatus();

/// Tuiles à mettre à jour quel que soit leur âge, à leur prochain affichage.
final _forced = <(int, int, int)>{};

/// Cherche tout de suite de nouveaux passages pour ces tuiles.
void refreshSatelliteSnow(Iterable<(int, int, int)> tiles) {
  // Compté comme un essai même si la carte ne recharge pas la tuile : sinon
  // [SatelliteStatus.review] la redemanderait sans fin.
  final now = DateTime.now();
  for (final t in tiles.toList()) {
    _forced.add(t);
    satelliteStatus._tried[t] = now;
  }
  _sceneLists.clear();
  satelliteStatus
    ..failed = false
    .._notify();
  _generation++;
}

int _generation = 0;

/// Change à chaque actualisation : sert de clé à la couche de tuiles.
int get satelliteGeneration => _generation;

class SatelliteSnowTileProvider extends TileProvider {
  @override
  bool get supportsCancelLoading => true;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) => _SatelliteImage(
    coordinates.z,
    coordinates.x,
    coordinates.y,
    _generation,
    cancelLoading,
  );
}

@immutable
class _SatelliteImage extends ImageProvider<_SatelliteImage> {
  const _SatelliteImage(this.z, this.x, this.y, this.generation, this.cancel);
  final int z, x, y, generation;
  final Future<void> cancel;

  @override
  Future<_SatelliteImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _SatelliteImage key,
    ImageDecoderCallback decode,
  ) => _SatelliteImageCompleter(_load);

  /// Affiche d'abord la carte gardée sur l'appareil, puis la carte à jour si
  /// son âge le demande et qu'un nouveau passage la change.
  Future<void> _load(void Function(ui.Image) show) async {
    var cancelled = false;
    cancel.then((_) => cancelled = true);
    final at = (z, x, y);
    Future<void> display(SatelliteTile tile) async {
      if (tile case SatelliteTile(:final oldest?, :final newest?)) {
        satelliteStatus._dates[at] = (oldest, newest);
      }
      satelliteStatus._checked[at] = tile.checked;
      show(await _paint(tile.pixels));
    }

    satelliteStatus._start();
    final forced = _forced.contains(at);
    SatelliteTile? tile, kept;
    try {
      kept = await _readKept(z, x, y);
      if (kept != null) await display(kept);
      if (kept != null && !forced && !_autoUpdate(kept.checked)) {
        tile = kept;
      } else {
        satelliteStatus._tried[at] = DateTime.now();
        tile = await _updateTile(z, x, y, kept, cancelled: () => cancelled);
        if (tile != null) {
          _forced.remove(at);
          satelliteStatus.failed = false;
          satelliteStatus._checked[at] = tile.checked;
          if (!identical(tile.pixels, kept?.pixels)) await display(tile);
        }
      }
    } catch (_) {
      // Sans réseau, la carte gardée suffit, sauf si on vient de demander des
      // données plus récentes.
      _forced.remove(at);
      if (!cancelled && (kept == null || forced)) satelliteStatus.failed = true;
    } finally {
      satelliteStatus._end();
    }
    // Abandon ou échec : à refaire au prochain affichage.
    if (tile == null) {
      if (kept == null) show(await _paint(null));
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
    }
  }

  static Future<ui.Image> _paint(Uint8List? pixels) {
    final rgba = Uint8List(_size * _size * 4);
    if (pixels != null) {
      for (var k = 0; k < pixels.length; k++) {
        final c = switch (SnowPixel.values[pixels[k]]) {
          SnowPixel.snow => satelliteSnowColor,
          SnowPixel.bare => satelliteBareColor,
          _ => null,
        };
        if (c == null) continue;
        final v = c.toARGB32();
        rgba[k * 4] = v >> 16 & 0xFF;
        rgba[k * 4 + 1] = v >> 8 & 0xFF;
        rgba[k * 4 + 2] = v & 0xFF;
        rgba[k * 4 + 3] = 0xFF;
      }
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      _size,
      _size,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  bool operator ==(Object other) =>
      other is _SatelliteImage &&
      other.z == z &&
      other.x == x &&
      other.y == y &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(z, x, y, generation);
}

/// Image d'une tuile, qui peut être remplacée par une plus récente.
class _SatelliteImageCompleter extends ImageStreamCompleter {
  _SatelliteImageCompleter(
    Future<void> Function(void Function(ui.Image) show) load,
  ) {
    // Tuile sortie de l'écran avant la fin du calcul : Flutter fermerait le
    // flux, puis signalerait une erreur à l'arrivée de l'image. On le garde
    // ouvert jusque-là.
    final keep = keepAlive();
    load((image) => setImage(ImageInfo(image: image)))
        .whenComplete(keep.dispose);
  }
}

/// Légende de l'enneigement satellite.
class SatelliteSnowLegend extends StatelessWidget {
  const SatelliteSnowLegend({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (label, color, text) in const [
        ('Neige', satelliteSnowColor, Colors.white),
        ('Sans neige', satelliteBareColor, Colors.black),
      ])
        Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          color: color,
          child: Text(label, style: TextStyle(fontSize: 11, color: text)),
        ),
      const Text(
        'Sans couleur : eau ou nuages',
        style: TextStyle(fontSize: 11, color: Colors.white60),
      ),
    ],
  );
}

Future<SatelliteTile?> _readKept(int z, int x, int y) async {
  final data = await readSatelliteTile('${z}_${x}_$y');
  return data == null ? null : SatelliteTile.decode(data);
}

/// Complète [kept] avec les nouveaux passages et garde le résultat, avec
/// l'heure de la vérification même si rien n'a changé. Null si abandonné.
Future<SatelliteTile?> _updateTile(
  int z,
  int x,
  int y,
  SatelliteTile? kept, {
  bool Function()? cancelled,
}) async {
  var tile = await composeSatelliteTile(
    z,
    x,
    y,
    base: kept,
    cancelled: cancelled,
  );
  if (tile == null) return null;
  if (identical(tile, kept)) tile = tile.checkedAt(DateTime.now());
  await writeSatelliteTile('${z}_${x}_$y', tile.encode());
  return tile;
}

/// Enneigement d'une tuile pour la vue 3D, avec la même règle d'âge que la
/// carte. Une tuile gardée revient tout de suite ; `next` dit la suite :
/// 'update' (redemander avec [update], pour la mettre à jour), 'ask'
/// (demander d'abord à l'utilisateur) ou null.
Future<(SatelliteTile, String?)?> satelliteSnowTile(
  int z,
  int x,
  int y, {
  bool update = false,
}) async {
  final kept = await _readKept(z, x, y);
  if (kept != null && !update) {
    final next = _autoUpdate(kept.checked)
        ? 'update'
        : SnowAge.of(kept.checked) == SnowAge.ask && _recentAnswer == null
        ? 'ask'
        : null;
    return (kept, next);
  }
  final tile = await _updateTile(z, x, y, kept);
  return tile == null ? null : (tile, null);
}
