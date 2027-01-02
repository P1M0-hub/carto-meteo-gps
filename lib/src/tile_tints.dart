import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'offline.dart';
import 'settings.dart';
import 'tile_buffer.dart';
import 'tile_names.dart';

/// OpenTopoMap aux couleurs du mode : d'hiver pour Spot Neige (terrain du
/// blanc au bleu, forêts pâles, routes en couleur, noms renforcés), adouci pour Spot Vent (terre pâle, mer
/// gardée, les flèches de vent s'y lisent mieux).
///
/// Sur Android, une tuile déjà vue est gardée dans ses couleurs et se
/// réaffiche sans attendre ([KeptTileImage]) ; dans le navigateur, la couleur
/// est refaite à l'affichage ([TintedImage]).
enum TileTint {
  winter('couleurs d\'hiver', 'hiver1', 'hiver2'),
  soft('adouci', 'doux1', 'doux1');

  const TileTint(this.label, this.stored, this.storedFar);
  final String label;

  /// Nom des tuiles gardées, de près et de loin ([farZoom]). Changer le numéro
  /// quand les couleurs changent.
  final String stored, storedFar;
}

/// Couleurs du fond [base] en mode [mode] ; null : celles d'origine.
TileTint? tintOf(BaseLayer base, SpotMode mode) => base.id != 'opentopomap'
    ? null
    : switch (mode) {
        SpotMode.neige => TileTint.winter,
        SpotMode.vent => TileTint.soft,
        SpotMode.simple => null,
      };

/// Nom du fond [base] dans les choix du mode [mode].
String baseName(BaseLayer base, SpotMode mode) => switch (tintOf(base, mode)) {
  final t? => '${base.name}, ${t.label}',
  null => base.name,
};

/// La licence d'OpenTopoMap (CC-BY-SA) demande de signaler la modification.
const tintCredit = 'couleurs modifiées';

typedef _Ramp = List<(double, double, double, double)>;

const _Ramp _ground = [
  (0, 0, 0, 0),
  (.25, 40, 58, 75),
  (.45, 98, 145, 180),
  (.62, 150, 195, 224),
  (.8, 203, 228, 243),
  (.93, 248, 252, 254),
  (1, 255, 255, 255),
];
const _Ramp _forest = [
  (0, 0, 0, 0),
  (.25, 35, 65, 65),
  (.5, 120, 172, 165),
  (.75, 180, 217, 206),
  (1, 225, 241, 235),
];
const _Ramp _contours = [
  (0, 60, 80, 100),
  (.6, 120, 145, 165),
  (1, 225, 235, 242),
];

(double, double, double) _at(_Ramp ramp, double l) {
  var i = 1;
  while (i < ramp.length - 1 && l > ramp[i].$1) {
    i++;
  }
  final a = ramp[i - 1], b = ramp[i];
  final t = ((l - a.$1) / (b.$1 - a.$1)).clamp(0.0, 1.0);
  return (
    a.$2 + (b.$2 - a.$2) * t,
    a.$3 + (b.$3 - a.$3) * t,
    a.$4 + (b.$4 - a.$4) * t,
  );
}

/// Jusqu'à ce zoom, OpenTopoMap teinte le terrain selon l'altitude : plus
/// c'est haut, plus c'est brun foncé.
const farZoom = 10;

/// 1 sur le jaune et l'orange des routes d'OpenTopoMap, reconnus à leurs
/// proportions vert/rouge et bleu/rouge ; 0 ailleurs. Ils changent de loin.
double _road(int r, int g, int b, bool far) {
  final v = g / math.max(r, 1), u = b / math.max(r, 1);
  double off(double v0, double u0) =>
      math.sqrt((v - v0) * (v - v0) + (u - u0) * (u - u0));
  final d = far
      ? math.min(off(.995, .317), off(.71, .31))
      : math.min(off(.94, .40), off(.62, .17));
  return ((.09 - d) / .045).clamp(0.0, 1.0) *
      (far ? (r - 210) / 25 : (r - 160) / 35).clamp(0.0, 1.0);
}

/// Couleur d'hiver d'un pixel (0 à 255 par canal). [far] : vue de loin
/// ([farZoom]), où le brun des montagnes devient de la neige. Les routes
/// gardent leur couleur.
(int, int, int) winterColor(int r, int g, int b, {bool far = false}) {
  double c(double v) => v.clamp(0.0, 1.0);
  var l = (.3 * r + .59 * g + .11 * b) / 255;
  // De loin, le rouge du brun ne dit que l'ombre et la lumière, sans
  // l'altitude.
  final brown = far ? c((r - b - 30) / 60) : 0.0;
  l += (math.min(1, r / 255 * 1.15) - l) * brown;
  // Ombres plus claires, pour suivre la carte d'ensemble (alps_overview.dart).
  // Reconnaît aussi le brun très foncé, mais pas le noir des noms.
  if (far) l += (1 - l) * .45 * c(((r - b) / math.max(r, 30) - .12) / .2);
  // Nature du pixel, avec des passages progressifs. Le 45 : sans lui, les
  // forêts au soleil (jaune-beige) deviendraient grises.
  final green = c(math.min(g - r + 45, g - b - 25) / 30) * (1 - brown);
  final orange = far ? 0.0 : c((r - b - 45) / 40) * (1 - green);
  final water = c((b - r - 25) / 40);
  final violet = far ? 0.0 : c((math.min(r, b) - g - 35) / 30);
  final ground = _at(_ground, l), forest = _at(_forest, l);
  final contour = _at(_contours, l);
  final road = _road(r, g, b, far);
  int mix(int from, double ground, double forest, double contour) {
    var o = ground * (1 - green) + forest * green;
    o = o * (1 - orange) + contour * orange;
    o = o * (1 - water) + from * water;
    o = o * (1 - violet) + from * violet;
    o = o * (1 - road) + from * road;
    return o.clamp(0.0, 255.0).floor();
  }

  return (
    mix(r, ground.$1, forest.$1, contour.$1),
    mix(g, ground.$2, forest.$2, contour.$2),
    mix(b, ground.$3, forest.$3, contour.$3),
  );
}

/// Couleur adoucie d'un pixel : terre pâlie, eau gardée, noms et routes
/// foncés. [far] : voir [winterColor].
(int, int, int) softColor(int r, int g, int b, {bool far = false}) {
  final l = .3 * r + .59 * g + .11 * b;
  // De loin, le brun des montagnes devient un gris clair.
  final brown = far ? ((r - b - 30) / 60).clamp(0.0, 1.0) : 0.0;
  final light = l + (math.min(255, r * 1.15) - l) * brown;
  final water = ((b - r - 25) / 40).clamp(0.0, 1.0);
  int mix(int from) {
    final own = from + (light - from) * brown;
    var land = (own * .45 + light * .55) * .55 + 248 * .45;
    if (light < 90) land *= .6;
    final o = land * (1 - water) + (from * .9 + 22) * water;
    return o.clamp(0.0, 255.0).floor();
  }

  return (mix(r), mix(g), mix(b));
}

// Couleurs déjà calculées : une tuile n'en a pas plus de 256, et elles se
// retrouvent d'une tuile à l'autre.
const _slots = 1 << 14;
typedef _Colors = ({Uint32List from, Uint32List to}); // 0 = case libre
final _known = <(TileTint, bool), _Colors>{};

/// Recolore sur place les pixels RVBA d'une tuile large de [width].
void recolor(
  Uint8List rgba,
  TileTint tint, {
  required int width,
  bool far = false,
}) {
  // Les noms se cherchent sur les couleurs d'origine.
  final names = tint == TileTint.winter ? TileNames.find(rgba, width) : null;
  final known = _known.putIfAbsent((
    tint,
    far,
  ), () => (from: Uint32List(_slots), to: Uint32List(_slots)));
  final color = switch (tint) {
    TileTint.winter => winterColor,
    TileTint.soft => softColor,
  };
  final px = Uint32List.sublistView(rgba);
  for (var i = 0; i < px.length; i++) {
    final v = px[i];
    if (v >> 24 == 0) continue; // transparent
    final slot = (v ^ (v >> 9) ^ (v >> 17)) & (_slots - 1);
    if (known.from[slot] != v) {
      final (r, g, b) = color(v & 255, v >> 8 & 255, v >> 16 & 255, far: far);
      known.from[slot] = v;
      known.to[slot] = (v & 0xFF000000) | b << 16 | g << 8 | r;
    }
    px[i] = known.to[slot];
  }
  names?.paint(rgba);
}

/// Travaux sur les tuiles, hors du fil de l'affichage (dans le navigateur,
/// entre deux images). La tuile demandée en dernier passe d'abord : c'est celle
/// qu'on regarde. Une tuile qui n'est plus utile est sautée.
class _Turns {
  _Turns(this.atOnce, {this.longest});
  final int atOnce;

  /// Au-delà, les plus anciens travaux en attente sont abandonnés.
  final int? longest;
  int _running = 0;
  final _waiting = <Completer<bool>>[];

  Future<T?> run<T>(Future<T> Function() job, [bool Function()? gone]) async {
    if (_running >= atOnce) {
      final turn = Completer<bool>();
      _waiting.add(turn);
      if (longest case final n? when _waiting.length > n) {
        _waiting.removeAt(0).complete(false);
      }
      if (!await turn.future) return null;
    } else {
      _running++;
    }
    try {
      return gone?.call() ?? false ? null : await job();
    } finally {
      // La place passe directement au suivant.
      if (_waiting.isNotEmpty) {
        _waiting.removeLast().complete(true);
      } else {
        _running--;
      }
    }
  }
}

final _colouring = _Turns(kIsWeb ? 2 : 3);
final _saving = _Turns(1, longest: 80);

typedef _Job = ({Uint8List rgba, TileTint tint, int width, bool far});

Uint8List _recolorJob(_Job j) {
  recolor(j.rgba, j.tint, width: j.width, far: j.far);
  return j.rgba;
}

typedef _Pixels = ({Uint8List rgba, int width, int height});

_Pixels _paintJob(({Uint8List png, TileTint tint, bool far}) j) {
  final tile = img
      .decodePng(j.png)!
      .convert(format: img.Format.uint8, numChannels: 4);
  final rgba = tile.getBytes(order: img.ChannelOrder.rgba);
  recolor(rgba, j.tint, width: tile.width, far: j.far);
  return (rgba: rgba, width: tile.width, height: tile.height);
}

Uint8List _pngJob(_Pixels p) => img.encodePng(
  img.Image.fromBytes(
    width: p.width,
    height: p.height,
    bytes: p.rgba.buffer,
    bytesOffset: p.rgba.offsetInBytes,
    numChannels: 4,
  ).convert(numChannels: 3),
  level: 4,
);

Future<ui.Image> _imageOf(Uint8List rgba, int width, int height) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    rgba,
    width,
    height,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

/// Tuiles du fond [base], aux couleurs [tint]. OpenTopoMap passe par la
/// mémoire tampon de l'appareil.
TileProvider baseTiles(BaseLayer base, TileTint? tint) =>
    base.id == 'opentopomap'
    ? _TopoTileProvider(base.id, tint)
    : OfflineTileProvider(base.id);

class _TopoTileProvider extends OfflineTileProvider {
  _TopoTileProvider(super.layerId, this.tint);
  final TileTint? tint;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final c = coordinates, tint = this.tint;
    if (!kIsWeb) {
      return KeptTileImage(
        name:
            '${(c.z <= farZoom ? tint?.storedFar : tint?.stored) ?? 'origine'}'
            '_${c.z}_${c.x}_${c.y}',
        tint: tint,
        far: c.z <= farZoom,
        cancelled: cancelLoading,
        download: () => topoTile(
          getTileUrl(c, options),
          client: tileClient,
          headers: headers,
          cancelled: cancelLoading,
          keep: tint != null,
        ),
      );
    }
    final original = super.getImageWithCancelLoadingSupport(
      coordinates,
      options,
      cancelLoading,
    );
    return tint == null
        ? original
        : TintedImage(
            original,
            tint: tint,
            far: c.z <= farZoom,
            cancelled: cancelLoading,
          );
  }
}

/// La tuile d'origine : celle déjà reçue, sinon demandée au serveur. [keep] :
/// la garder aussi dans le cache commun des cartes, où un autre mode la
/// retrouve.
Future<Uint8List> topoTile(
  String url, {
  required http.Client client,
  required Map<String, String> headers,
  Future<void>? cancelled,
  bool keep = true,
}) async {
  final cache = BuiltInMapCachingProvider.getOrCreateInstance();
  Uint8List? old;
  try {
    final kept = await cache.getTile(url);
    if (kept != null && !kept.metadata.isStale) return kept.bytes;
    old = kept?.bytes;
  } catch (_) {} // tuile abîmée : redemandée
  final request = http.AbortableRequest(
    'GET',
    Uri.parse(url),
    abortTrigger: cancelled,
  )..headers.addAll(headers);
  final http.Response r;
  try {
    r = await http.Response.fromStream(await client.send(request));
  } on http.ClientException {
    if (old != null) return old; // hors réseau : mieux qu'un trou
    rethrow;
  }
  if (r.statusCode != 200) {
    throw NetworkImageLoadException(statusCode: r.statusCode, uri: request.url);
  }
  if (keep) {
    try {
      await cache.putTile(
        url: url,
        metadata: CachedMapTileMetadata.fromHttpHeaders(r.headers),
        bytes: r.bodyBytes,
      );
    } catch (_) {}
  }
  return r.bodyBytes;
}

/// Une tuile de la mémoire tampon, affichée aussitôt ; sinon reçue, colorée,
/// affichée, puis gardée sous [name].
@immutable
class KeptTileImage extends ImageProvider<KeptTileImage> {
  const KeptTileImage({
    required this.name,
    required this.tint,
    required this.download,
    this.far = false,
    this.cancelled,
  });
  final String name;
  final TileTint? tint;
  final bool far;
  final Future<Uint8List> Function() download;

  /// Se termine si la tuile n'est plus utile.
  final Future<void>? cancelled;

  @override
  Future<KeptTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    KeptTileImage key,
    ImageDecoderCallback decode,
  ) {
    var loaded = false, gone = false;
    void forget() => PaintingBinding.instance.imageCache.evict(key);
    // Une tuile abandonnée en route ne doit pas rester, vide, en mémoire.
    cancelled?.then((_) {
      gone = true;
      if (!loaded) forget();
    });
    return _TileCompleter(() async {
      try {
        final image = await _load(decode, () => gone);
        if (image != null) {
          loaded = true;
          return image;
        }
      } catch (_) {
        if (!gone) {
          scheduleMicrotask(forget);
          rethrow;
        }
      }
      // Abandonnée : un point transparent.
      scheduleMicrotask(forget);
      return _decoded(TileProvider.transparentImage, decode);
    }());
  }

  static Future<ui.Image> _decoded(
    Uint8List bytes,
    ImageDecoderCallback decode,
  ) async {
    final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// null : plus utile.
  Future<ui.Image?> _load(
    ImageDecoderCallback decode,
    bool Function() gone,
  ) async {
    final buffer = TileBuffer.instance;
    final kept = await buffer.read(name);
    if (gone()) return null;
    if (kept != null) {
      try {
        final image = await _decoded(kept, decode);
        unawaited(_refresh());
        return image;
      } catch (_) {} // tuile abîmée : refaite
    }
    final png = await download();
    if (gone()) return null;
    final tint = this.tint;
    if (tint == null) {
      final image = await _decoded(png, decode);
      unawaited(buffer.write(name, png));
      return image;
    }
    final px = await _colouring.run(
      () => compute(_paintJob, (png: png, tint: tint, far: far)),
      gone,
    );
    if (px == null) return null;
    final image = await _imageOf(px.rgba, px.width, px.height);
    unawaited(_keep(px));
    return image;
  }

  /// Après l'affichage, une à la fois.
  Future<void> _keep(_Pixels px) async {
    try {
      final png = await _saving.run(() => compute(_pngJob, px));
      if (png != null) await TileBuffer.instance.write(name, png);
    } catch (_) {}
  }

  /// La tuile gardée a vieilli : la nouvelle servira la prochaine fois.
  Future<void> _refresh() async {
    try {
      final buffer = TileBuffer.instance;
      if (!await buffer.isOld(name)) return;
      final png = await download();
      final tint = this.tint;
      if (tint == null) return await buffer.write(name, png);
      await _keep(await compute(_paintJob, (png: png, tint: tint, far: far)));
    } catch (_) {} // hors réseau : l'ancienne reste
  }

  @override
  bool operator ==(Object other) =>
      other is KeptTileImage && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// L'image [source] aux couleurs [tint]. Seule l'image recolorée reste en
/// mémoire.
@immutable
class TintedImage extends ImageProvider<TintedImage> {
  const TintedImage(
    this.source, {
    required this.tint,
    this.far = false,
    this.cancelled,
  });
  final ImageProvider source;
  final TileTint tint;
  final bool far;

  /// Se termine si la tuile n'est plus utile.
  final Future<void>? cancelled;

  @override
  Future<TintedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(TintedImage key, ImageDecoderCallback decode) {
    var loaded = false, gone = false;
    void forget() => PaintingBinding.instance.imageCache.evict(key);
    // Une tuile abandonnée en route ne doit pas rester, vide, en mémoire.
    cancelled?.then((_) {
      gone = true;
      if (!loaded) forget();
    });
    return _TileCompleter(() async {
      try {
        final original = await _original(decode);
        // Tuile abandonnée ou en erreur : un point transparent.
        if (original.width <= 1) {
          scheduleMicrotask(forget);
          return original;
        }
        final image = await _recolored(original, () => gone);
        if (image == null) {
          scheduleMicrotask(forget);
          return await _imageOf(Uint8List(4), 1, 1);
        }
        loaded = true;
        return image;
      } catch (_) {
        scheduleMicrotask(forget);
        rethrow;
      }
    }());
  }

  Future<ui.Image> _original(ImageDecoderCallback decode) async {
    final key = await source.obtainKey(ImageConfiguration.empty);
    final stream = source.loadImage(key, decode);
    final done = Completer<ui.Image>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!done.isCompleted) done.complete(info.image.clone());
        info.dispose();
        stream.removeListener(listener);
      },
      onError: (e, s) {
        if (!done.isCompleted) done.completeError(e, s);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return done.future;
  }

  /// null : plus utile.
  Future<ui.Image?> _recolored(ui.Image original, bool Function() gone) async {
    final width = original.width, height = original.height;
    final ByteData data;
    try {
      data = (await original.toByteData())!;
    } finally {
      original.dispose();
    }
    final rgba = await _colouring.run(
      () => compute(_recolorJob, (
        rgba: Uint8List.sublistView(data),
        tint: tint,
        width: width,
        far: far,
      )),
      gone,
    );
    return rgba == null ? null : _imageOf(rgba, width, height);
  }

  @override
  bool operator ==(Object other) =>
      other is TintedImage &&
      other.source == source &&
      other.tint == tint &&
      other.far == far;

  @override
  int get hashCode => Object.hash(source, tint, far);
}

/// Donne l'image quand elle est prête, sauf si la tuile a quitté l'écran entre
/// temps.
class _TileCompleter extends ImageStreamCompleter {
  _TileCompleter(Future<ui.Image> image) {
    image.then(
      (i) => _gone ? i.dispose() : setImage(ImageInfo(image: i)),
      onError: (Object e, StackTrace s) {
        if (!_gone) reportError(exception: e, stack: s, silent: true);
      },
    );
  }

  bool _gone = false;

  @override
  void onDisposed() {
    _gone = true;
    super.onDisposed();
  }
}
