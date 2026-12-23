import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'radar_motion.dart';
import 'weather.dart';

/// Radar de précipitations : composite européen OPERA (EUMETNET), CC BY 4.0,
/// sans clé. Un GeoTIFF « cloud optimized » de l'intensité au sol (mm/h, 2 km)
/// est publié tous les quarts d'heure et gardé 24 h : on n'en lit que les
/// morceaux qui couvrent la carte. L'Italie ne participe pas à OPERA.

const radarAttribution = 'Radar : EUMETNET OPERA (CC BY 4.0)';

const radarModel = WeatherModel('radar_opera', 'Radar OPERA', 'EUMETNET, 2 km');

/// Adresse principale (depuis le 08/12/2026), puis celle de secours.
const radarBuckets = [
  'https://s3.r1.cloud.eumetsat.int/openradar-24h',
  'https://object-store.os-api.cci1.ecmwf.int/openradar-24h-backup',
];

const radarStep = Duration(minutes: 15);

/// Durée de radar proposée avant l'heure actuelle.
const radarPast = Duration(hours: 3);

/// Heures (UTC) des images radar des trois dernières heures.
List<DateTime> radarSlots(DateTime now) {
  final step = radarStep.inMilliseconds;
  final last = now.millisecondsSinceEpoch ~/ step;
  final n = radarPast.inMilliseconds ~/ step;
  return [
    for (var k = last - n; k <= last; k++)
      DateTime.fromMillisecondsSinceEpoch(k * step, isUtc: true),
  ];
}

/// Chemin de l'image de l'heure [t] (UTC).
String radarKey(DateTime t) {
  String p(int v) => '$v'.padLeft(2, '0');
  final d = '${t.year}${p(t.month)}${p(t.day)}';
  return '${t.year}/${p(t.month)}/${p(t.day)}/OPERA/COMP/'
      'OPERA@${d}T${p(t.hour)}${p(t.minute)}@0@RATE.tiff';
}

// ------------------------------------------------------------- Projection

const _a = 6378137.0;
const _f = 1 / 298.257223563;
final double _e2 = _f * (2 - _f);
final double _e = math.sqrt(_e2);

double _q(double sinPhi) =>
    (1 - _e2) *
    (sinPhi / (1 - _e2 * sinPhi * sinPhi) -
        math.log((1 - _e * sinPhi) / (1 + _e * sinPhi)) / (2 * _e));

final double _qp = _q(1);
final double _phi0 = 55 * math.pi / 180;
final double _beta0 = math.asin(_q(math.sin(_phi0)) / _qp);
final double _rq = _a * math.sqrt(_qp / 2);
final double _dd =
    _a *
    math.cos(_phi0) /
    math.sqrt(1 - _e2 * math.pow(math.sin(_phi0), 2)) /
    (_rq * math.cos(_beta0));

/// Coordonnées (m) dans la projection du composite : Lambert azimutale
/// équivalente centrée sur 55° N, 10° E (WGS 84).
(double, double) operaProject(LatLng p) {
  final lam = (p.longitude - 10) * math.pi / 180;
  final beta = math.asin(
    (_q(math.sin(p.latitude * math.pi / 180)) / _qp).clamp(-1.0, 1.0),
  );
  final b =
      _rq *
      math.sqrt(
        2 /
            (1 +
                math.sin(_beta0) * math.sin(beta) +
                math.cos(_beta0) * math.cos(beta) * math.cos(lam)),
      );
  return (
    1950000 + b * _dd * math.cos(beta) * math.sin(lam),
    -2100000 +
        b /
            _dd *
            (math.cos(_beta0) * math.sin(beta) -
                math.sin(_beta0) * math.cos(beta) * math.cos(lam)),
  );
}

// ---------------------------------------------------------------- GeoTIFF

/// Une image (pleine taille ou réduite) d'un GeoTIFF découpé en tuiles.
class CogLevel {
  CogLevel._(this._tags, this._ascii);
  final Map<int, List<num>> _tags;
  final Map<int, String> _ascii;

  int _i(int tag, [int def = 0]) => _tags[tag]?.first.toInt() ?? def;
  int get width => _i(256);
  int get height => _i(257);
  int get tileW => _i(322);
  int get tileH => _i(323);
  int get compression => _i(259, 1);
  int get bands => _i(277, 1);
  bool get separate => _i(284, 1) == 2;
  int get predictor => _i(317, 1);
  bool get isMask => _i(254) & 4 != 0;
  double get noData =>
      double.tryParse(_ascii[42113]?.trim() ?? '') ?? double.nan;

  bool get readable =>
      width > 0 &&
      height > 0 &&
      tileW > 0 &&
      tileH > 0 &&
      _i(258) == 32 &&
      _i(339, 1) == 3 &&
      (compression == 1 || compression == 8 || compression == 32946) &&
      (predictor == 1 || predictor == 3) &&
      _tags[324] != null &&
      _tags[325] != null;

  int get _cols => (width + tileW - 1) ~/ tileW;

  /// (position, taille) dans le fichier de la tuile de la première bande.
  (int, int) tile(int tx, int ty) {
    final i = ty * _cols + tx;
    return (_tags[324]![i].toInt(), _tags[325]![i].toInt());
  }

  /// Valeurs de la première bande (l'intensité) d'une tuile.
  Float32List decode(Uint8List raw) {
    final b = compression == 1 ? raw : ZLibDecoder().decodeBytes(raw);
    final spp = separate ? 1 : bands;
    final row = tileW * spp;
    if (b.length < row * tileH * 4) {
      throw const FormatException('Tuile radar incomplète');
    }
    final out = Float32List(tileW * tileH);
    final data = ByteData.sublistView(Uint8List.fromList(b));
    if (predictor == 1) {
      for (var i = 0; i < out.length; i++) {
        out[i] = data.getFloat32(i * spp * 4, Endian.little);
      }
      return out;
    }
    // Prédicteur « flottant » : octets de même rang regroupés, en différences.
    final n = row * 4;
    final line = Uint8List(n);
    final one = ByteData(4);
    for (var y = 0; y < tileH; y++) {
      for (var i = 0; i < n; i++) {
        final v = data.getUint8(y * n + i);
        line[i] = i < spp ? v : v + line[i - spp];
      }
      for (var x = 0; x < tileW; x++) {
        for (var k = 0; k < 4; k++) {
          one.setUint8(k, line[k * row + x * spp]);
        }
        out[y * tileW + x] = one.getFloat32(0);
      }
    }
    return out;
  }
}

/// En-tête d'un GeoTIFF : origine, taille du pixel, images du fichier.
class CogHeader {
  CogHeader._(this.levels, this.x0, this.y0, this.pixel);

  /// La première est en pleine taille, les suivantes réduites.
  final List<CogLevel> levels;
  final double x0, y0, pixel;

  double pixelOf(CogLevel l) => pixel * levels.first.width / l.width;

  /// L'image la plus réduite dont le pixel ne dépasse pas [meters].
  CogLevel levelFor(double meters) {
    var best = levels.first;
    for (final l in levels) {
      if (pixelOf(l) <= meters && l.width < best.width) best = l;
    }
    return best;
  }

  /// Lit l'en-tête dans les premiers octets [b] du fichier.
  static CogHeader parse(Uint8List b) {
    final d = ByteData.sublistView(b);
    const e = Endian.little;
    if (b.length < 16 || b[0] != 0x49 || b[1] != 0x49) {
      throw const FormatException('Image radar illisible');
    }
    final big = d.getUint16(2, e) == 43;
    int u64(int o) => d.getUint32(o, e) + d.getUint32(o + 4, e) * 4294967296;
    int ptr(int o) => big ? u64(o) : d.getUint32(o, e);
    const sizes = {1: 1, 2: 1, 3: 2, 4: 4, 11: 4, 12: 8, 16: 8};
    final levels = <CogLevel>[];
    var ifd = ptr(big ? 8 : 4);
    while (ifd != 0) {
      final n = big ? u64(ifd) : d.getUint16(ifd, e);
      final first = ifd + (big ? 8 : 2), len = big ? 20 : 12;
      final tags = <int, List<num>>{};
      final ascii = <int, String>{};
      for (var k = 0; k < n; k++) {
        final o = first + k * len;
        final tag = d.getUint16(o, e), type = d.getUint16(o + 2, e);
        final size = sizes[type];
        if (size == null) continue;
        final count = ptr(o + 4);
        final slot = o + (big ? 12 : 8);
        final at = size * count <= (big ? 8 : 4) ? slot : ptr(slot);
        if (type == 2) {
          ascii[tag] = latin1
              .decode(b.sublist(at, at + count))
              .replaceAll('\x00', '');
          continue;
        }
        tags[tag] = [
          for (var i = 0; i < count; i++)
            switch (type) {
              1 => d.getUint8(at + i),
              3 => d.getUint16(at + i * 2, e),
              4 => d.getUint32(at + i * 4, e),
              11 => d.getFloat32(at + i * 4, e),
              12 => d.getFloat64(at + i * 8, e),
              _ => u64(at + i * 8),
            },
        ];
      }
      final l = CogLevel._(tags, ascii);
      if (!l.isMask) {
        if (!l.readable) {
          throw const FormatException('Format d\'image radar inconnu');
        }
        levels.add(l);
      }
      ifd = ptr(first + n * len);
    }
    if (levels.isEmpty) throw const FormatException('Image radar vide');
    final scale = levels.first._tags[33550], tie = levels.first._tags[33922];
    if (scale == null || tie == null || tie.length < 6) {
      throw const FormatException('Image radar sans position');
    }
    final px = scale[0].toDouble();
    return CogHeader._(levels, tie[3] - tie[0] * px, tie[4] + tie[1] * px, px);
  }
}

// ------------------------------------------------------------ Chargement

/// Tuiles déjà lues (adresse, position) : une image radar ne change plus.
final _tiles = <(String, int), Float32List>{};
final _headers = <String, CogHeader>{};

/// Adresse qui a répondu en dernier.
String _radarBase = radarBuckets.first;

Future<Uint8List?> _range(http.Client c, String url, int from, int size) async {
  final res = await c
      .get(Uri.parse(url), headers: {'Range': 'bytes=$from-${from + size - 1}'})
      .timeout(const Duration(seconds: 15));
  if (res.statusCode == 206) return res.bodyBytes;
  // Serveur sans lecture partielle : le fichier entier.
  if (res.statusCode == 200) {
    final b = res.bodyBytes;
    return b.sublist(math.min(from, b.length), math.min(from + size, b.length));
  }
  return null;
}

/// Points d'une grille radar : maille d'environ un centième de la zone, au
/// moins 0,01°.
({List<LatLng> centers, double dLat, double dLon}) radarLattice(
  LatLngBounds b,
) {
  final dLat = math.max(0.01, (b.north - b.south) / 100);
  final dLon = math.max(0.015, (b.east - b.west) / 100);
  final rows = ((b.north - b.south) / dLat).ceil();
  final cols = ((b.east - b.west) / dLon).ceil();
  return (
    centers: [
      for (var i = 0; i < rows; i++)
        for (var j = 0; j < cols; j++)
          LatLng(b.south + (i + 0.5) * dLat, b.west + (j + 0.5) * dLon),
    ],
    dLat: dLat,
    dLon: dLon,
  );
}

Future<CogHeader?> _header(http.Client c, String url) async {
  final known = _headers[url];
  if (known != null) return known;
  final b = await _range(c, url, 0, 32768);
  return b == null ? null : _headers[url] = CogHeader.parse(b);
}

/// Lit les tuiles [need] et renvoie l'intensité (mm/h) au pixel (colonne,
/// ligne) : NaN hors de portée des radars ou de l'image, 0 par temps sec.
Future<double Function(int, int)> _readTiles(
  http.Client client,
  String url,
  CogLevel level,
  Set<(int, int)> need,
) async {
  final tiles = <(int, int), Float32List>{};
  await Future.wait([
    for (final t in need)
      () async {
        final (at, size) = level.tile(t.$1, t.$2);
        // Tuile absente du fichier : aucune donnée.
        if (size == 0) return;
        final key = (url, at);
        var v = _tiles[key];
        if (v == null) {
          final raw = await _range(client, url, at, size);
          if (raw == null) throw http.ClientException('Radar indisponible');
          v = _tiles[key] = level.decode(raw);
        }
        tiles[t] = v;
      }(),
  ]);
  final none = level.noData;
  double value(int c, int r) {
    if (c < 0 || r < 0 || c >= level.width || r >= level.height) {
      return double.nan;
    }
    final t = tiles[(c ~/ level.tileW, r ~/ level.tileH)];
    if (t == null) return double.nan;
    final v = t[(r % level.tileH) * level.tileW + c % level.tileW];
    // OPERA : NaN = radar sans écho (temps sec), « nodata » = hors de portée.
    if (v == none || v <= -9000000) return double.nan;
    if (v.isNaN) return 0;
    return math.max(0, v.toDouble());
  }

  return value;
}

/// Champ radar de l'heure [t] sur la zone élargie de [margin] mètres, dans
/// la projection d'OPERA, avec au plus [maxSide] pixels de côté.
Future<RadarField?> fetchRadarField(
  DateTime t,
  LatLngBounds bounds, {
  required double margin,
  required int maxSide,
  required http.Client client,
}) async {
  final url = '$_radarBase/${radarKey(t)}';
  final head = await _header(client, url);
  if (head == null) return null;
  // Emprise de la zone dans la projection (ses bords y sont courbes).
  var w = double.infinity, s = w, e = -w, n = -w;
  for (var i = 0; i <= 8; i++) {
    for (var j = 0; j <= 8; j++) {
      final (x, y) = operaProject(
        LatLng(
          bounds.south + (bounds.north - bounds.south) * i / 8,
          bounds.west + (bounds.east - bounds.west) * j / 8,
        ),
      );
      w = math.min(w, x);
      e = math.max(e, x);
      s = math.min(s, y);
      n = math.max(n, y);
    }
  }
  final side = math.max(e - w, n - s) + 2 * margin;
  var level = head.levels.first;
  for (final l in head.levels) {
    if (side / head.pixelOf(level) <= maxSide) break;
    if (l.width < level.width) level = l;
  }
  final px = head.pixelOf(level);
  final c0 = math.max(0, ((w - margin - head.x0) / px).floor());
  final r0 = math.max(0, ((head.y0 - n - margin) / px).floor());
  final c1 = math.min(level.width, ((e + margin - head.x0) / px).ceil());
  final r1 = math.min(level.height, ((head.y0 - s + margin) / px).ceil());
  if (c1 <= c0 || r1 <= r0) return null;
  final at = await _readTiles(client, url, level, {
    for (var ty = r0 ~/ level.tileH; ty <= (r1 - 1) ~/ level.tileH; ty++)
      for (var tx = c0 ~/ level.tileW; tx <= (c1 - 1) ~/ level.tileW; tx++)
        (tx, ty),
  });
  final width = c1 - c0, height = r1 - r0;
  final mm = Float32List(width * height);
  for (var r = 0; r < height; r++) {
    for (var c = 0; c < width; c++) {
      mm[r * width + c] = at(c0 + c, r0 + r);
    }
  }
  return RadarField(
    width,
    height,
    head.x0 + c0 * px,
    head.y0 - r0 * px,
    px,
    mm,
  );
}

/// Image radar à l'adresse [url], ramenée sur la zone [bounds]. NaN hors de
/// portée des radars. Null si l'image n'est pas (encore) publiée.
Future<WeatherGrid?> fetchRadarFrame(
  String url,
  DateTime time,
  LatLngBounds bounds, {
  required double Function(LatLng) snowShare,
  required http.Client client,
}) async {
  final head = await _header(client, url);
  if (head == null) return null;
  final lat = radarLattice(bounds);
  final level = head.levelFor(lat.dLat * 111000);
  final px = head.pixelOf(level);
  final where = <(int, int)>[];
  final need = <(int, int)>{};
  for (final p in lat.centers) {
    final (x, y) = operaProject(p);
    final c = ((x - head.x0) / px).floor(), r = ((head.y0 - y) / px).floor();
    where.add((c, r));
    if (c < 0 || r < 0 || c >= level.width || r >= level.height) continue;
    need.add((c ~/ level.tileW, r ~/ level.tileH));
  }
  final at = await _readTiles(client, url, level, need);

  return WeatherGrid(
    field: WeatherField.precipitation,
    model: radarModel,
    times: [time.toLocal()],
    cells: [
      for (var i = 0; i < lat.centers.length; i++)
        GridCell(
          lat.centers[i],
          [at(where[i].$1, where[i].$2)],
          const [],
          layers: [
            [snowShare(lat.centers[i])],
          ],
        ),
    ],
    dLat: lat.dLat,
    dLon: lat.dLon,
  );
}

/// Images radar des trois dernières heures sur la zone, de la plus ancienne
/// à la plus récente. Liste vide si le radar est injoignable ou ne couvre
/// pas la zone.
Future<List<WeatherGrid>> fetchRadar(
  LatLngBounds bounds, {
  required double Function(LatLng) snowShare,
  DateTime? now,
  http.Client? client,
}) async {
  final slots = radarSlots(now ?? DateTime.now());
  final c = client ?? http.Client();
  try {
    for (final base in radarBuckets) {
      final urls = [for (final t in slots) '$base/${radarKey(t)}'];
      final frames = await Future.wait([
        for (var i = 0; i < slots.length; i++)
          () async {
            try {
              return await fetchRadarFrame(
                urls[i],
                slots[i],
                bounds,
                snowShare: snowShare,
                client: c,
              );
            } catch (_) {
              return null; // image manquante : les autres restent utiles
            }
          }(),
      ]);
      final ok = [for (final f in frames) ?f];
      if (ok.isEmpty) continue;
      _radarBase = base;
      // Ne garde en mémoire que les images encore proposées.
      _headers.removeWhere((u, _) => !urls.contains(u));
      _tiles.removeWhere((k, _) => !urls.contains(k.$1));
      return [
        for (final f in ok)
          if (f.cells.any((c) => !c.values[0].isNaN)) f,
      ];
    }
    return const [];
  } finally {
    if (client == null) c.close();
  }
}

/// Vrai si une bonne partie de la zone est hors de portée des radars.
bool radarPartial(WeatherGrid g) =>
    g.cells.where((c) => c.values[0].isNaN).length > g.cells.length * 0.1;

/// Part de neige au point, d'après la prévision [precip] (et la température
/// [temp] là où elle ne prévoyait rien) à l'heure la plus proche de [t] :
/// le radar mesure l'intensité, pas le type.
double Function(LatLng) snowShareFrom(
  WeatherGrid precip,
  WeatherGrid? temp,
  DateTime t,
) {
  int nearest(WeatherGrid g) {
    var best = 0;
    for (var i = 1; i < g.times.length; i++) {
      if (g.times[i].difference(t).abs() < g.times[best].difference(t).abs()) {
        best = i;
      }
    }
    return best;
  }

  /// Moyenne au point [p] des cases de [g], pondérée par la distance.
  double mean(WeatherGrid g, LatLng p, double Function(GridCell) of) {
    var sum = 0.0, ws = 0.0;
    for (final c in g.cells) {
      final dy = (c.center.latitude - p.latitude) / g.dLat;
      final dx = (c.center.longitude - p.longitude) / g.dLon;
      final d2 = dx * dx + dy * dy;
      if (d2 > 4) continue;
      final v = of(c);
      if (v.isNaN) continue;
      final w = 1 / (d2 * d2 + 0.01);
      sum += v * w;
      ws += w;
    }
    return ws > 0 ? sum / ws : double.nan;
  }

  final hp = precip.times.isEmpty ? -1 : nearest(precip);
  final ht = temp == null || temp.times.isEmpty ? -1 : nearest(temp);
  return (p) {
    // Là où la prévision voit des précipitations, sa part de neige.
    final share = hp < 0
        ? double.nan
        : mean(
            precip,
            p,
            (c) => c.values[hp] >= 0.1 && c.layers.isNotEmpty
                ? c.layers[0][hp]
                : double.nan,
          );
    if (!share.isNaN) return share;
    final deg = ht < 0 ? double.nan : mean(temp!, p, (c) => c.values[ht]);
    return deg.isNaN ? 0 : ((2 - deg) / 2).clamp(0.0, 1.0);
  };
}

// ---------------------------------------------------------------- Curseur

/// Nature d'un cran : mesure du radar, radar prolongé, ou prévision.
enum PrecipSource { radar, estimate, forecast }

/// Un cran du curseur du temps : une image radar (mesurée ou prolongée), ou
/// une heure de prévision.
class PrecipStep {
  const PrecipStep(this.time, this.grid, this.hour, this.source);
  final DateTime time;
  final WeatherGrid grid;
  final int hour;
  final PrecipSource source;

  bool get radar => source == PrecipSource.radar;
  bool get estimate => source == PrecipSource.estimate;
  bool get forecast => source == PrecipSource.forecast;
}

/// Le radar d'abord, puis son prolongement, puis la prévision à partir de la
/// première heure qui suit.
List<PrecipStep> precipSteps(
  WeatherGrid forecast,
  List<WeatherGrid> radar, [
  List<WeatherGrid> estimate = const [],
]) {
  final last = [...radar, ...estimate].lastOrNull?.times[0];
  return [
    for (final r in radar) PrecipStep(r.times[0], r, 0, PrecipSource.radar),
    for (final r in estimate)
      PrecipStep(r.times[0], r, 0, PrecipSource.estimate),
    for (var h = 0; h < forecast.times.length; h++)
      if (last == null || forecast.times[h].isAfter(last))
        PrecipStep(forecast.times[h], forecast, h, PrecipSource.forecast),
  ];
}
