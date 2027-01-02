import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'layers.dart';
import 'tile_tints.dart';

/// Carte d'ensemble des Alpes, livrée avec l'appli : de loin, elle remplace
/// OpenTopoMap aux couleurs d'hiver, trop chargé. Les images n'ont pas de
/// noms ; ils sont écrits par-dessus, toujours à la même taille.
///
/// Images et noms : données OpenStreetMap et relief Terrain Tiles, préparés par
/// les outils de apercus/carte-alpes (dossier du projet).

/// Zone couverte ; autour, OpenTopoMap.
final _zone = LatLngBounds(const LatLng(42.6, 2.3), const LatLng(48.8, 16.7));

/// Images livrées : pour chaque zoom, de x à x et de y à y.
const _grid = {
  5: (16, 17, 11, 11),
  6: (32, 34, 22, 23),
  7: (64, 69, 44, 47),
  8: (129, 139, 88, 94),
  9: (259, 279, 176, 188),
};

/// Entre ces deux zooms, OpenTopoMap apparaît par-dessus.
const _fadeFrom = 9.3, _fadeTo = 9.8;

/// Part d'OpenTopoMap au zoom [zoom] : 0 de loin, 1 de près.
double topoShare(double zoom) =>
    ((zoom - _fadeFrom) / (_fadeTo - _fadeFrom)).clamp(0.0, 1.0);

/// Fond de Spot Neige : carte d'ensemble de loin, puis OpenTopoMap [base] aux
/// couleurs d'hiver.
class WinterBase extends StatelessWidget {
  const WinterBase({super.key, required this.base, required this.userAgent});
  final BaseLayer base;
  final String userAgent;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final share = topoShare(camera.zoom);
    TileLayer topo(String key, {int from = 0}) => TileLayer(
      key: ValueKey(key),
      tileProvider: baseTiles(base, TileTint.winter),
      urlTemplate: base.urlTemplate,
      minNativeZoom: from,
      maxNativeZoom: base.maxNativeZoom,
      userAgentPackageName: userAgent,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        // De loin, rien à demander au serveur tant que la zone suffit.
        if (share < 1 && !_zone.containsBounds(camera.visibleBounds))
          topo('loin'),
        // Un peu plus longtemps que le fondu : pas de blanc si les tuiles
        // tardent.
        if (camera.zoom < 11.5)
          TileLayer(
            key: const ValueKey('alpes'),
            tileProvider: _OverviewTiles(),
            minNativeZoom: _grid.keys.first,
            maxNativeZoom: _grid.keys.last,
          ),
        // Directement les tuiles 10, sans passer par les 9.
        if (camera.zoom >= _fadeFrom)
          Opacity(
            key: const ValueKey('près'),
            opacity: share,
            child: topo('topo', from: 10),
          ),
      ],
    );
  }
}

class _OverviewTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates c, TileLayer options) {
    final (x0, x1, y0, y1) = _grid[c.z]!;
    return c.x < x0 || c.x > x1 || c.y < y0 || c.y > y1
        ? MemoryImage(TileProvider.transparentImage)
        : AssetImage('assets/carte-alpes/${c.z}_${c.x}_${c.y}.webp');
  }
}

/// Un nom de la carte d'ensemble.
class OverviewName {
  OverviewName.fromJson(Map<String, dynamic> j)
    : kind = j['k'] as String,
      name = j['n'] as String,
      point = LatLng(
        ((j['p'] as List)[1] as num).toDouble(),
        ((j['p'] as List)[0] as num).toDouble(),
      ),
      minZoom = (j['z'] as num).toDouble(),
      size = (j['t'] as num).toDouble(),
      altitude = (j['a'] as num?)?.round();

  /// ville, massif, lac ou sommet.
  final String kind;
  final String name;
  final LatLng point;
  final double minZoom;
  final double size;
  final int? altitude;

  /// Le nom est à côté d'un point dessiné ; sinon il est posé sur le lieu.
  bool get dotted => kind == 'ville' || kind == 'sommet';

  double sizeAt(double zoom) =>
      kind == 'ville' && size == 17 && zoom < 7.6 ? 15 : size;
}

/// Place un nom : [at], du lieu au coin haut gauche du texte.
typedef PlacedName = ({OverviewName name, Offset at, double size});

/// Choisit les noms à écrire au zoom [zoom] et leur place, sans qu'ils se
/// touchent ; les premiers de la liste sont les plus importants. Le choix vaut
/// pour toutes les Alpes : rien ne saute quand la carte se déplace.
List<PlacedName> placeNames(
  List<OverviewName> names,
  double zoom,
  Size Function(OverviewName name, double size) measure,
) {
  const crs = Epsg3857();
  final taken = <Rect>[], out = <PlacedName>[];
  bool free(Rect r) => !taken.any(r.overlaps);
  for (final n in names) {
    if (zoom < n.minZoom) continue;
    final p = crs.latLngToOffset(n.point, zoom);
    if (n.dotted && !free(Rect.fromCircle(center: p, radius: 4))) continue;
    final size = n.sizeAt(zoom), box = measure(n, size);
    final w = box.width, h = box.height;
    for (final at
        in n.dotted
            ? [
                Offset(6, -h / 2),
                Offset(-6 - w, -h / 2),
                Offset(-w / 2, -7 - h),
                Offset(-w / 2, 6),
              ]
            : [
                for (final dy in const [0, -9, 9]) Offset(-w / 2, dy - h / 2),
              ]) {
      final r = p + at & box;
      final wide = Rect.fromLTRB(
        r.left - 3,
        r.top - 1,
        r.right + 3,
        r.bottom + 1,
      );
      if (!free(wide)) continue;
      taken.add(wide);
      if (n.dotted) taken.add(Rect.fromCircle(center: p, radius: 6));
      out.add((name: n, at: at, size: size));
      break;
    }
  }
  return out;
}

Future<List<OverviewName>> loadOverviewNames() async => [
  for (final j in jsonDecode(
    await rootBundle.loadString('assets/carte-alpes/noms.json'),
  ) as List)
    OverviewName.fromJson((j as Map).cast()),
];

/// Les noms de la carte d'ensemble, au-dessus des couches colorées. Ils
/// s'effacent pendant le passage à OpenTopoMap, qui a les siens.
class OverviewNames extends StatefulWidget {
  const OverviewNames({super.key});

  @override
  State<OverviewNames> createState() => _OverviewNamesState();
}

class _OverviewNamesState extends State<OverviewNames> {
  static List<OverviewName>? _names;
  static final _placed = <int, List<PlacedName>>{};

  @override
  void initState() {
    super.initState();
    if (_names == null) {
      loadOverviewNames().then((n) {
        _names = n;
        if (mounted) setState(() {});
      }, onError: (_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context), names = _names;
    final share = topoShare(camera.zoom);
    if (names == null || share == 1) return const SizedBox.shrink();
    // Un choix tous les 0,2 zoom : calculé une fois, puis gardé.
    final step = (camera.zoom * 5 + 1e-6).floor();
    final placed = _placed[step] ??= placeNames(
      names,
      step / 5,
      (n, size) => _Label.of(n, size).size,
    );
    return IgnorePointer(
      child: Opacity(
        opacity: 1 - share,
        child: CustomPaint(
          size: Size.infinite,
          painter: _NamesPainter(camera, placed),
        ),
      ),
    );
  }
}

/// Texte prêt à dessiner : le halo blanc, puis les lettres.
class _Label {
  _Label._(OverviewName n, double size)
    : halo = _text(
        n,
        size,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = size * .28
          ..color = const Color(0xEBFFFFFF),
      ),
      fill = _text(n, size, Paint()..color = _colors[n.kind]!);

  static final _all = <(OverviewName, double), _Label>{};
  static _Label of(OverviewName n, double size) =>
      _all[(n, size)] ??= _Label._(n, size);

  final TextPainter halo, fill;
  Size get size => fill.size;

  static const _colors = {
    'ville': Color(0xFF101C28),
    'massif': Color(0xFF3A6A8C),
    'lac': Color(0xFF1F6FA3),
    'sommet': Color(0xFF6A3D1E),
  };

  static TextPainter _text(OverviewName n, double size, Paint paint) =>
      TextPainter(
        text: TextSpan(
          text: n.altitude == null ? n.name : '${n.name}\n${n.altitude} m',
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: size,
            height: 1.12,
            fontWeight: n.size == 17 ? FontWeight.w700 : FontWeight.w600,
            fontStyle: n.kind == 'lac' ? FontStyle.italic : null,
            letterSpacing: n.kind == 'massif' ? 1.6 : 0,
            foreground: paint,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
}

class _NamesPainter extends CustomPainter {
  _NamesPainter(this.camera, this.placed);
  final MapCamera camera;
  final List<PlacedName> placed;

  static const _ink = Color(0xFF101C28);

  @override
  void paint(Canvas c, Size size) {
    final view = Offset.zero & size;
    for (final (:name, :at, size: textSize) in placed) {
      // Position à l'écran, rotation comprise : les noms restent droits.
      final p = camera.latLngToScreenOffset(name.point);
      final label = _Label.of(name, textSize);
      if (!(p + at & label.size).inflate(8).overlaps(view)) continue;
      label.halo.paint(c, p + at);
      label.fill.paint(c, p + at);
      if (name.kind == 'ville') {
        final r = name.size == 17 ? 3.4 : 2.7;
        c.drawCircle(p, r, Paint()..color = Colors.white);
        c.drawCircle(
          p,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = _ink,
        );
      } else if (name.kind == 'sommet') {
        c.drawPath(
          ui.Path()
            ..moveTo(p.dx, p.dy - 5)
            ..lineTo(p.dx + 4.6, p.dy + 3.5)
            ..lineTo(p.dx - 4.6, p.dy + 3.5)
            ..close(),
          Paint()..color = const Color(0xFF6A3D1E),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_NamesPainter old) =>
      old.camera != camera || old.placed != placed;
}
