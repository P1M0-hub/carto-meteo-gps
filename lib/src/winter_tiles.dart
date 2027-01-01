import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'offline.dart';
import 'settings.dart';

/// OpenTopoMap en couleurs d'hiver, le fond de Spot Neige : terrain du blanc
/// au bleu, forêts pâles, eau et limites inchangées.
///
/// Les tuiles gardées sur l'appareil restent celles d'origine, communes aux
/// trois modes ; la couleur est changée à l'affichage.

/// Le fond [base] prend-il ses couleurs d'hiver en mode [mode] ?
bool winterBase(BaseLayer base, SpotMode mode) =>
    mode == SpotMode.neige && base.id == 'opentopomap';

/// La licence d'OpenTopoMap (CC-BY-SA) demande de signaler la modification.
const winterCredit = 'couleurs modifiées';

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

/// Couleur d'hiver d'un pixel (0 à 255 par canal). [far] : vue de loin
/// ([farZoom]), où le brun des montagnes devient de la neige.
(int, int, int) winterColor(int r, int g, int b, {bool far = false}) {
  double c(double v) => v.clamp(0.0, 1.0);
  var l = (.3 * r + .59 * g + .11 * b) / 255;
  // De loin, le rouge du brun ne dit que l'ombre et la lumière, sans
  // l'altitude.
  final brown = far ? c((r - b - 30) / 60) : 0.0;
  l += (math.min(1, r / 255 * 1.15) - l) * brown;
  // Nature du pixel, avec des passages progressifs. Le 45 : sans lui, les
  // forêts au soleil (jaune-beige) deviendraient grises.
  final green = c(math.min(g - r + 45, g - b - 25) / 30) * (1 - brown);
  final orange = far ? 0.0 : c((r - b - 45) / 40) * (1 - green);
  final water = c((b - r - 25) / 40);
  final violet = far ? 0.0 : c((math.min(r, b) - g - 35) / 30);
  final ground = _at(_ground, l), forest = _at(_forest, l);
  final contour = _at(_contours, l);
  int mix(int from, double ground, double forest, double contour) {
    var o = ground * (1 - green) + forest * green;
    o = o * (1 - orange) + contour * orange;
    o = o * (1 - water) + from * water;
    o = o * (1 - violet) + from * violet;
    return o.clamp(0.0, 255.0).floor();
  }

  return (
    mix(r, ground.$1, forest.$1, contour.$1),
    mix(g, ground.$2, forest.$2, contour.$2),
    mix(b, ground.$3, forest.$3, contour.$3),
  );
}

// Couleurs déjà calculées : une tuile n'en a pas plus de 256, et elles se
// retrouvent d'une tuile à l'autre.
const _slots = 1 << 14;
typedef _Colors = ({Uint32List from, Uint32List to}); // 0 = case libre
final _near = (from: Uint32List(_slots), to: Uint32List(_slots));
final _far = (from: Uint32List(_slots), to: Uint32List(_slots));

/// Recolore sur place les pixels RVBA.
void recolorWinter(Uint8List rgba, {bool far = false}) {
  final _Colors known = far ? _far : _near;
  final px = Uint32List.sublistView(rgba);
  for (var i = 0; i < px.length; i++) {
    final v = px[i];
    if (v >> 24 == 0) continue; // transparent
    final slot = (v ^ (v >> 9) ^ (v >> 17)) & (_slots - 1);
    if (known.from[slot] != v) {
      final (r, g, b) = winterColor(
        v & 255,
        v >> 8 & 255,
        v >> 16 & 255,
        far: far,
      );
      known.from[slot] = v;
      known.to[slot] = (v & 0xFF000000) | b << 16 | g << 8 | r;
    }
    px[i] = known.to[slot];
  }
}

/// Tuiles du fond [layerId], recolorées.
class WinterTileProvider extends OfflineTileProvider {
  WinterTileProvider(super.layerId);

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) => WinterImage(
    super.getImageWithCancelLoadingSupport(coordinates, options, cancelLoading),
    far: coordinates.z <= farZoom,
    cancelled: cancelLoading,
  );
}

/// L'image [source] en couleurs d'hiver. Seule l'image recolorée reste en
/// mémoire.
@immutable
class WinterImage extends ImageProvider<WinterImage> {
  const WinterImage(this.source, {this.far = false, this.cancelled});
  final ImageProvider source;
  final bool far;

  /// Se termine si la tuile n'est plus utile.
  final Future<void>? cancelled;

  @override
  Future<WinterImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(WinterImage key, ImageDecoderCallback decode) {
    var loaded = false;
    void forget() => PaintingBinding.instance.imageCache.evict(key);
    // Une tuile abandonnée en route ne doit pas rester, vide, en mémoire.
    cancelled?.then((_) {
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
        final image = await _recolored(original);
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

  Future<ui.Image> _recolored(ui.Image original) async {
    final width = original.width, height = original.height;
    final ByteData data;
    try {
      data = (await original.toByteData())!;
    } finally {
      original.dispose();
    }
    final rgba = Uint8List.sublistView(data);
    recolorWinter(rgba, far: far);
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

  @override
  bool operator ==(Object other) =>
      other is WinterImage && other.source == source && other.far == far;

  @override
  int get hashCode => Object.hash(WinterImage, source, far);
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
