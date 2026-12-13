import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// Pentes > 30° en Italie, calculées à partir du MNT TINITALY 1.1 (INGV,
/// 10 m, CC BY 4.0).
///
/// Le service WMTS de l'INGV n'existe pas en Web Mercator et ses images
/// grises ne donnent pas les degrés exacts. On demande donc au service WCS
/// les valeurs de pente brutes (degrés, float32) pour chaque tuile, en
/// EPSG:3857, puis on les colore avec les paliers de l'IGN et de swisstopo.
/// Hors d'Italie, le service renvoie « pas de donnée » : rien n'est dessiné.

const tinitalyAttribution = '© INGV – TINITALY 1.1 (CC BY 4.0)';

/// Emprise de TINITALY (le service ne couvre que l'Italie).
const italyBounds = (west: 6.52, east: 19.73, south: 35.17, north: 47.16);

const _wcs = 'https://tinitaly.pi.ingv.it/TINItaly_1_1/wcs';

/// Couleurs des paliers (identiques à la légende des pentes).
const slopeClassColors = <(double, int)>[
  (45, 0xFFC889BB),
  (40, 0xFFE4003A),
  (35, 0xFFF39419),
  (30, 0xFFF2E50A),
];

/// Couleur RGBA d'une pente en degrés (null sous 30° ou sans donnée).
int? slopeColor(double deg) {
  if (deg.isNaN || deg < 30 || deg > 90) return null;
  for (final (min, c) in slopeClassColors) {
    if (deg >= min) return c;
  }
  return null;
}

/// Lit un TIFF float32 non compressé (une ou plusieurs bandes de lignes),
/// tel que le renvoie le WCS de GeoServer. Renvoie null si le format
/// n'est pas celui attendu.
Float32List? parseFloatTiff(Uint8List b) {
  if (b.length < 8) return null;
  final Endian e;
  if (b[0] == 0x4D && b[1] == 0x4D) {
    e = Endian.big;
  } else if (b[0] == 0x49 && b[1] == 0x49) {
    e = Endian.little;
  } else {
    return null;
  }
  final d = ByteData.sublistView(b);
  if (d.getUint16(2, e) != 42) return null;
  final ifd = d.getUint32(4, e);
  final n = d.getUint16(ifd, e);
  var width = 0, height = 0, bps = 0, compression = 1, format = 1;
  var tileW = 0, tileH = 0;
  var offsets = <int>[], counts = <int>[];
  var tileOffsets = <int>[], tileCounts = <int>[];
  List<int> values(int type, int count, int at) {
    final size = type == 3 ? 2 : 4;
    final p = count * size <= 4 ? at : d.getUint32(at, e);
    return [
      for (var i = 0; i < count; i++)
        type == 3 ? d.getUint16(p + i * 2, e) : d.getUint32(p + i * 4, e),
    ];
  }

  for (var i = 0; i < n; i++) {
    final p = ifd + 2 + i * 12;
    final tag = d.getUint16(p, e);
    final type = d.getUint16(p + 2, e);
    final count = d.getUint32(p + 4, e);
    if (type != 3 && type != 4) continue;
    final v = values(type, count, p + 8);
    switch (tag) {
      case 256:
        width = v.first;
      case 257:
        height = v.first;
      case 258:
        bps = v.first;
      case 259:
        compression = v.first;
      case 273:
        offsets = v;
      case 279:
        counts = v;
      case 339:
        format = v.first;
      case 322:
        tileW = v.first;
      case 323:
        tileH = v.first;
      case 324:
        tileOffsets = v;
      case 325:
        tileCounts = v;
    }
  }
  if (bps != 32 || compression != 1 || format != 3 || width == 0) return null;
  final out = Float32List(width * height);
  // TIFF en tuiles (cas du WCS de GeoServer).
  if (tileOffsets.isNotEmpty && tileW > 0 && tileH > 0) {
    final across = (width + tileW - 1) ~/ tileW;
    for (var t = 0; t < tileOffsets.length; t++) {
      final x0 = (t % across) * tileW, y0 = (t ~/ across) * tileH;
      final end = tileOffsets[t] + (t < tileCounts.length ? tileCounts[t] : 0);
      for (var j = 0; j < tileH; j++) {
        for (var i = 0; i < tileW; i++) {
          final p = tileOffsets[t] + (j * tileW + i) * 4;
          final x = x0 + i, y = y0 + j;
          if (p + 4 > end || x >= width || y >= height) continue;
          out[y * width + x] = d.getFloat32(p, e);
        }
      }
    }
    return out;
  }
  var k = 0;
  for (var s = 0; s < offsets.length && k < out.length; s++) {
    final end = offsets[s] + (s < counts.length ? counts[s] : 0);
    for (var p = offsets[s]; p + 4 <= end && k < out.length; p += 4) {
      out[k++] = d.getFloat32(p, e);
    }
  }
  return out;
}

/// Emprise Web Mercator (mètres) d'une tuile.
(double, double, double, double) tileBbox3857(int z, int x, int y) {
  const r = 20037508.342789244;
  final size = 2 * r / (1 << z);
  final minx = -r + x * size;
  final maxy = r - y * size;
  return (minx, maxy - size, minx + size, maxy);
}

bool _tileInItaly(int z, int x, int y) {
  final n = 1 << z;
  double lon(int x) => x / n * 360 - 180;
  double lat(int y) {
    final t = math.pi * (1 - 2 * y / n);
    return math.atan((math.exp(t) - math.exp(-t)) / 2) * 180 / math.pi;
  }

  const b = italyBounds;
  return lon(x + 1) > b.west &&
      lon(x) < b.east &&
      lat(y) > b.south &&
      lat(y + 1) < b.north;
}

/// Fournisseur de tuiles : pente TINITALY colorée.
class ItalySlopeTileProvider extends TileProvider {
  ItalySlopeTileProvider({http.Client? client})
    : _client = client ?? http.Client();
  final http.Client _client;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _ItalySlopeImage(coordinates.z, coordinates.x, coordinates.y, _client);
}

const _transparentPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

@immutable
class _ItalySlopeImage extends ImageProvider<_ItalySlopeImage> {
  const _ItalySlopeImage(this.z, this.x, this.y, this.client);
  final int z, x, y;
  final http.Client client;
  static const size = 256;

  @override
  Future<_ItalySlopeImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _ItalySlopeImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    Future<ImageInfo> empty() async {
      final buf = await ui.ImmutableBuffer.fromUint8List(
        Uint8List.fromList(_transparentPng),
      );
      final codec = await decode(buf);
      return ImageInfo(image: (await codec.getNextFrame()).image);
    }

    if (!_tileInItaly(z, x, y)) return empty();
    final (minx, miny, maxx, maxy) = tileBbox3857(z, x, y);
    final uri = Uri.parse(_wcs).replace(
      queryParameters: {
        'service': 'WCS',
        'version': '1.0.0',
        'request': 'GetCoverage',
        'coverage': 'TINItaly_1_1:tinitaly_slope',
        'crs': 'EPSG:3857',
        'response_crs': 'EPSG:3857',
        'bbox': '$minx,$miny,$maxx,$maxy',
        'width': '$size',
        'height': '$size',
        'format': 'GeoTIFF',
      },
    );
    final res = await client.get(uri).timeout(const Duration(seconds: 40));
    final v = res.statusCode == 200 ? parseFloatTiff(res.bodyBytes) : null;
    if (v == null || v.length < size * size) return empty();
    final px = Uint8List(size * size * 4);
    for (var i = 0; i < size * size; i++) {
      final c = slopeColor(v[i]);
      if (c == null) continue;
      px[i * 4] = (c >> 16) & 0xFF;
      px[i * 4 + 1] = (c >> 8) & 0xFF;
      px[i * 4 + 2] = c & 0xFF;
      px[i * 4 + 3] = 0xFF;
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      px,
      size,
      size,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return ImageInfo(image: await done.future);
  }

  @override
  bool operator ==(Object other) =>
      other is _ItalySlopeImage && other.z == z && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(z, x, y);
}
