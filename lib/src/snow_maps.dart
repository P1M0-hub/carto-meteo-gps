import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show GZipDecoder;
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'satellite_snow.dart' show SnowAge;
import 'satellite_store.dart';
import 'weather.dart' show WeatherField;
import 'weather_layers.dart' show LegendBar, legendNumber, scaleFor;

/// Cartes de hauteur de neige du jour, en couleur comme sur White Risk :
///
/// - toutes les Alpes : modèle ICON-CH1 de MétéoSuisse (1 km, CC BY 4.0).
///   Un seul fichier d'environ 100 Ko, préparé chaque matin par la tâche
///   « Carte de hauteur de neige » du dépôt spot-versions ;
/// - Suisse : cartes du SLF, hauteur (250 m) et hauteur relative à la moyenne
///   1991-2020 (1 km). Elles ne servent que si le fichier des Alpes le permet
///   ([SnowRaster.slfAllowed], réglé dans neige/reglages.json) : on peut donc
///   les couper ou les rétablir sans nouvelle version de l'appli.
///
/// Les cartes restent sur l'appareil, avec la même règle d'âge que
/// l'enneigement Copernicus ([SnowAge]).

const alpsSnowUrl =
    'https://raw.githubusercontent.com/P1M0-hub/spot-versions/neige/alpes.bin.gz';
const _slfDepthUrl =
    'https://snow-maps-hs.slf.ch/public/hs/map/HS1D-v2/current/encoded';
const _slfRelativeUrl =
    'https://snow-maps-hsrel.slf.ch/public/hsrel/map/HSREL/current/encoded';

const snowMapsAttribution = 'Hauteur de neige : MétéoSuisse';

/// Paliers de la hauteur relative (%), couleurs de White Risk.
const relativeSnowScale = <(double, Color)>[
  (0, Color(0xFFAC2720)),
  (30, Color(0xFFFB6723)),
  (60, Color(0xFFFDD35D)),
  (90, Color(0xFFFFFF99)),
  (110, Color(0xFFBCE5F0)),
  (140, Color(0xFF65A5CD)),
  (170, Color(0xFF386094)),
];

/// Une carte en Web Mercator, ligne par ligne du nord au sud.
class SnowRaster {
  SnowRaster({
    required this.width,
    required this.height,
    required this.extent,
    required this.validAt,
    required this.values,
    required this.mask,
    this.coverage,
    this.slfAllowed = false,
  });

  final int width, height;

  /// Ouest, sud, est, nord en mètres (EPSG:3857).
  final List<double> extent;

  /// Heure pour laquelle la carte est valable.
  final DateTime validAt;

  /// Centimètres, ou % pour la hauteur relative.
  final Float32List values;

  /// Alpes : 255 en Suisse. SLF : 255 là où la carte a une valeur.
  final Uint8List mask;

  /// SLF : part du sol enneigée (0 à 255).
  final Uint8List? coverage;

  /// Les cartes du SLF peuvent être affichées (fichier des Alpes seulement).
  final bool slfAllowed;
}

/// Lit le fichier des Alpes (voir neige/preparer.py dans spot-versions).
SnowRaster parseAlpsSnow(Uint8List data) {
  final raw = const GZipDecoder().decodeBytes(data);
  final end = raw.indexOf(10);
  final head = jsonDecode(utf8.decode(raw.sublist(0, end))) as Map;
  final w = head['largeur'] as int, h = head['hauteur'] as int, n = w * h;
  final at = end + 1;
  if (head['version'] != 1 || raw.length != at + 3 * n) {
    throw const FormatException('Carte de neige illisible');
  }
  final values = Float32List(n), mask = Uint8List(n);
  for (var k = 0; k < n; k++) {
    values[k] = (raw[at + k] << 8 | raw[at + n + k]).toDouble();
    mask[k] = raw[at + 2 * n + k] == 0 ? 0 : 255;
  }
  return SnowRaster(
    width: w,
    height: h,
    extent: [for (final v in head['etendue'] as List) (v as num).toDouble()],
    validAt: DateTime.parse(head['valable'] as String).toLocal(),
    values: values,
    mask: mask,
    slfAllowed: head['cartes_slf'] == true,
  );
}

/// Lit une carte du SLF : rouge = valeur, du premier au dernier palier de la
/// légende ; vert = part enneigée ; bleu = présence d'une valeur.
SnowRaster parseSlfSnow(
  Uint8List webp, {
  required List<double> extent,
  required DateTime validAt,
  required bool relative,
}) {
  final im = img.decodeWebP(webp);
  if (im == null || extent.length != 4) {
    throw const FormatException('Carte du SLF illisible');
  }
  final rgb = im.getBytes(order: img.ChannelOrder.rgb);
  final n = im.width * im.height;
  final (lo, hi) = relative ? (0.0, 170.0) : (1.0, 400.0);
  final values = Float32List(n), mask = Uint8List(n), coverage = Uint8List(n);
  for (var k = 0; k < n; k++) {
    values[k] = lo + rgb[k * 3] / 255 * (hi - lo);
    coverage[k] = rgb[k * 3 + 1];
    mask[k] = rgb[k * 3 + 2];
  }
  return SnowRaster(
    width: im.width,
    height: im.height,
    extent: extent,
    validAt: validAt,
    values: values,
    mask: mask,
    coverage: relative ? null : coverage,
  );
}

// ---------------------------------------------------------------------------
// Dessin.

const _size = 256;
const _halfWorld = math.pi * 6378137.0;

/// Position d'une rangée de pixels dans une carte : première des deux cases
/// voisines (-1 : hors de la carte) et poids de la seconde.
(Int32List, Float64List) _axis(
  double from,
  double step,
  double origin,
  double cell,
  int count,
) {
  final first = Int32List(_size), weight = Float64List(_size);
  for (var p = 0; p < _size; p++) {
    final v = (from + (p + 0.5) * step - origin) / cell;
    if (v < 0 || v >= count) {
      first[p] = -1;
      continue;
    }
    final c = (v - 0.5).clamp(0.0, count - 1.0);
    first[p] = math.min(c.floor(), math.max(0, count - 2));
    weight[p] = c - first[p];
  }
  return (first, weight);
}

/// Une carte vue depuis une tuile, valeurs interpolées entre les cases.
class _View {
  _View(this.r, int z, int x, int y) {
    final span = 2 * _halfWorld / math.pow(2, z), px = span / _size;
    final (cols, wx) = _axis(
      -_halfWorld + x * span,
      px,
      r.extent[0],
      (r.extent[2] - r.extent[0]) / r.width,
      r.width,
    );
    // Vers le sud : on compte depuis le bord nord.
    final (rows, wy) = _axis(
      -(_halfWorld - y * span),
      px,
      -r.extent[3],
      (r.extent[3] - r.extent[1]) / r.height,
      r.height,
    );
    _cols = cols;
    _wx = wx;
    _rows = rows;
    _wy = wy;
  }

  final SnowRaster r;
  late final Int32List _cols, _rows;
  late final Float64List _wx, _wy;

  bool covers(int px, int py) => _cols[px] >= 0 && _rows[py] >= 0;

  double at(List<num> v, int px, int py) {
    final k = _rows[py] * r.width + _cols[px];
    final a = _wx[px], b = _wy[py], w = r.width;
    return (v[k] * (1 - a) + v[k + 1] * a) * (1 - b) +
        (v[k + w] * (1 - a) + v[k + w + 1] * a) * b;
  }
}

/// Tuile RVBA de la hauteur de neige : [slf] en Suisse si elle est fournie,
/// [alps] ailleurs.
Uint8List paintSnowDepth(
  int z,
  int x,
  int y,
  SnowRaster alps,
  SnowRaster? slf,
) {
  final out = Uint8List(_size * _size * 4);
  final a = _View(alps, z, x, y);
  final s = slf == null ? null : _View(slf, z, x, y);
  final scale = scaleFor(WeatherField.snowDepth);
  for (var py = 0; py < _size; py++) {
    for (var px = 0; px < _size; px++) {
      if (s != null && s.covers(px, py) && s.at(slf!.mask, px, py) >= 127.5) {
        final v = s.at(slf.values, px, py);
        final cover = slf.coverage;
        final part = cover == null ? 1.0 : s.at(cover, px, py) / 255;
        // Neige partielle : points gris, en zoomant, comme sur White Risk.
        final dots = z >= 9 && part > 0.1 && part < 0.5 && v > 2.6;
        _put(out, py * _size + px, scale, v, dot: dots && _isDot(px, py));
        continue;
      }
      if (!a.covers(px, py)) continue;
      // En Suisse, le SLF ne voit pas de neige ici.
      if (s != null && a.at(alps.mask, px, py) >= 127.5) continue;
      _put(out, py * _size + px, scale, a.at(alps.values, px, py));
    }
  }
  return out;
}

/// Tuile RVBA de la hauteur relative (Suisse).
Uint8List paintRelativeSnow(int z, int x, int y, SnowRaster slf) {
  final out = Uint8List(_size * _size * 4);
  final s = _View(slf, z, x, y);
  for (var py = 0; py < _size; py++) {
    for (var px = 0; px < _size; px++) {
      if (!s.covers(px, py) || s.at(slf.mask, px, py) < 127.5) continue;
      _put(out, py * _size + px, relativeSnowScale, s.at(slf.values, px, py));
    }
  }
  return out;
}

bool _isDot(int px, int py) {
  final dx = px % 8 - 3.5, dy = py % 8 - 3.5;
  return dx * dx + dy * dy < 4.5;
}

void _put(
  Uint8List out,
  int k,
  List<(double, Color)> scale,
  double v, {
  bool dot = false,
}) {
  var i = scale.length - 1;
  while (i >= 0 && v < scale[i].$1) {
    i--;
  }
  if (i < 0) return;
  final c = scale[i].$2.toARGB32(), f = dot ? 0.6 : 1.0;
  out[k * 4] = ((c >> 16 & 0xFF) * f).round();
  out[k * 4 + 1] = ((c >> 8 & 0xFF) * f).round();
  out[k * 4 + 2] = ((c & 0xFF) * f).round();
  out[k * 4 + 3] = 0xFF;
}

// ---------------------------------------------------------------------------
// Chargement et mémoire.

enum SnowMapKind { depth, relative }

/// Carte gardée : raster et heure de la dernière lecture du serveur.
class _Kept {
  _Kept(this.raster, this.checked);
  final SnowRaster raster;
  final DateTime checked;
}

SnowRaster _decode((String, String, Uint8List) job) {
  final (name, head, body) = job;
  if (name == 'alpes') return parseAlpsSnow(body);
  final h = jsonDecode(head) as Map;
  return parseSlfSnow(
    body,
    extent: [for (final v in h['extent'] as List) (v as num).toDouble()],
    validAt: DateTime.parse(h['valid'] as String).toLocal(),
    relative: name == 'slf_relative',
  );
}

class SnowMaps extends ChangeNotifier {
  SnowMaps({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final _kept = <String, _Kept>{};
  final _tried = <String, DateTime>{};
  int _loading = 0;
  bool failed = false;

  /// Change avec les cartes : sert de clé aux tuiles.
  int generation = 0;

  bool get loading => _loading > 0;

  SnowRaster? get alps => _kept['alpes']?.raster;

  /// Cartes du SLF permises, et lisibles : son serveur refuse les autres
  /// sites web.
  bool get slfAllowed => !kIsWeb && (alps?.slfAllowed ?? false);

  SnowRaster? get slfDepth => _slf('slf_hauteur');
  SnowRaster? get slfRelative => _slf('slf_relative');

  /// Hors saison, le SLF ne publie plus : une vieille carte ne sert pas.
  SnowRaster? _slf(String name) {
    final r = slfAllowed ? _kept[name]?.raster : null;
    if (r == null) return null;
    final late = alps!.validAt.difference(r.validAt);
    return late > const Duration(days: 4) ? null : r;
  }

  bool ready(SnowMapKind kind) =>
      kind == SnowMapKind.depth ? alps != null : slfRelative != null;

  List<String> _names(SnowMapKind kind) => [
    'alpes',
    if (slfAllowed) kind == SnowMapKind.depth ? 'slf_hauteur' : 'slf_relative',
  ];

  /// Prépare une carte : celle de l'appareil d'abord, puis le réseau si elle
  /// manque, si elle a plus de 4 jours ou si [force]. Renvoie l'heure des
  /// données quand il faut demander avant de les actualiser (24 h à 4 jours).
  /// [alpsOnly] laisse de côté les cartes du SLF.
  Future<DateTime?> load(
    SnowMapKind kind, {
    bool force = false,
    bool alpsOnly = false,
  }) async {
    _loading++;
    if (force) failed = false;
    _notify();
    DateTime? ask;
    try {
      // La carte des Alpes d'abord : elle dit si celles du SLF sont permises.
      final done = <String>{};
      for (var pass = 0; pass < 2; pass++) {
        for (final name in _names(kind)) {
          if (alpsOnly && name != 'alpes' || !done.add(name)) continue;
          final checked = await _one(name, force);
          if (checked != null && (ask == null || checked.isBefore(ask))) {
            ask = checked;
          }
        }
      }
    } finally {
      _loading--;
      _notify();
    }
    return ask;
  }

  Future<DateTime?> _one(String name, bool force) async {
    if (!_kept.containsKey(name)) await _read(name);
    final checked = _kept[name]?.checked;
    final age = SnowAge.of(checked);
    if (!force) {
      if (age == SnowAge.fresh) return null;
      if (age == SnowAge.ask) return checked;
      // Sans réseau, on ne réessaie pas à chaque déplacement.
      final tried = _tried[name];
      if (tried != null &&
          DateTime.now().difference(tried) < const Duration(minutes: 10)) {
        return null;
      }
    }
    _tried[name] = DateTime.now();
    try {
      await _fetch(name);
      failed = false;
    } catch (_) {
      // La carte des Alpes suffit si le SLF ne répond pas.
      if (name != 'slf_hauteur') failed = true;
    }
    return null;
  }

  Future<void> _read(String name) async {
    final data = await readSatelliteTile('carte_$name');
    if (data == null) return;
    try {
      final end = data.indexOf(10);
      final head = utf8.decode(data.sublist(0, end));
      final checked = DateTime.fromMillisecondsSinceEpoch(
        (jsonDecode(head) as Map)['checked'] as int,
      );
      final body = Uint8List.sublistView(data, end + 1);
      _keep(name, await compute(_decode, (name, head, body)), checked);
    } catch (_) {
      // Fichier abîmé : on le retélécharge.
    }
  }

  Future<void> _fetch(String name) async {
    final res = await _client
        .get(
          Uri.parse(switch (name) {
            'alpes' => alpsSnowUrl,
            'slf_hauteur' => _slfDepthUrl,
            _ => _slfRelativeUrl,
          }),
        )
        .timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) {
      throw Exception('Carte de neige : erreur ${res.statusCode}');
    }
    final checked = DateTime.now();
    final head = jsonEncode({
      'checked': checked.millisecondsSinceEpoch,
      if (name != 'alpes') ...{
        'extent': jsonDecode(res.headers['ch.slf.snow-maps.extent']!),
        'valid': res.headers['ch.slf.snow-maps.valid-at']!,
      },
    });
    _keep(name, await compute(_decode, (name, head, res.bodyBytes)), checked);
    await writeSatelliteTile(
      'carte_$name',
      Uint8List.fromList([...utf8.encode('$head\n'), ...res.bodyBytes]),
    );
  }

  void _keep(String name, SnowRaster raster, DateTime checked) {
    _kept[name] = _Kept(raster, checked);
    generation++;
    _notify();
  }

  bool _disposed = false;

  // Un chargement peut finir après la fermeture de la carte.
  void _notify() => scheduleMicrotask(() {
    if (!_disposed) notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Uint8List? paint(SnowMapKind kind, int z, int x, int y) {
    final a = alps, r = slfRelative;
    return switch (kind) {
      SnowMapKind.depth =>
        a == null ? null : paintSnowDepth(z, x, y, a, slfDepth),
      SnowMapKind.relative => r == null ? null : paintRelativeSnow(z, x, y, r),
    };
  }
}

class SnowMapTileProvider extends TileProvider {
  SnowMapTileProvider(this.maps, this.kind);
  final SnowMaps maps;
  final SnowMapKind kind;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _SnowMapImage(
        maps,
        kind,
        coordinates.z,
        coordinates.x,
        coordinates.y,
        maps.generation,
      );
}

@immutable
class _SnowMapImage extends ImageProvider<_SnowMapImage> {
  const _SnowMapImage(
    this.maps,
    this.kind,
    this.z,
    this.x,
    this.y,
    this.generation,
  );
  final SnowMaps maps;
  final SnowMapKind kind;
  final int z, x, y, generation;

  @override
  Future<_SnowMapImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _SnowMapImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load());

  Future<ImageInfo> _load() {
    final done = Completer<ImageInfo>();
    ui.decodeImageFromPixels(
      maps.paint(kind, z, x, y) ?? Uint8List(_size * _size * 4),
      _size,
      _size,
      ui.PixelFormat.rgba8888,
      (image) => done.complete(ImageInfo(image: image)),
    );
    return done.future;
  }

  @override
  bool operator ==(Object other) =>
      other is _SnowMapImage &&
      other.maps == maps &&
      other.kind == kind &&
      other.z == z &&
      other.x == x &&
      other.y == y &&
      other.generation == generation;

  @override
  int get hashCode => Object.hash(maps, kind, z, x, y, generation);
}

/// Légende de la hauteur relative.
class RelativeSnowLegend extends StatelessWidget {
  const RelativeSnowLegend({super.key});

  @override
  Widget build(BuildContext context) => LegendBar(
    colors: [for (final (_, c) in relativeSnowScale) c],
    labels: [for (final (v, _) in relativeSnowScale) legendNumber(v)],
    unit: '% de la moyenne',
  );
}
