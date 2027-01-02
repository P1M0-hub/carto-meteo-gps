import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../menu/choice_sheet.dart' show PanelTitle;
import '../menu/menu_theme.dart';
import '../spot_brand.dart';
import 'trip_prep.dart';

/// Déplace ou étire le cadre [r] dans [area]. [corner] : 0 haut gauche,
/// 1 haut droite, 2 bas gauche, 3 bas droite, null pour tout le cadre.
Rect moveFrame(Rect r, Offset d, Rect area, {int? corner, double min = 72}) {
  if (corner == null) {
    final x = (r.left + d.dx).clamp(area.left, area.right - r.width);
    final y = (r.top + d.dy).clamp(area.top, area.bottom - r.height);
    return Rect.fromLTWH(x, y, r.width, r.height);
  }
  final right = corner.isOdd, bottom = corner > 1;
  return Rect.fromLTRB(
    right ? r.left : (r.left + d.dx).clamp(area.left, r.right - min),
    bottom ? r.top : (r.top + d.dy).clamp(area.top, r.bottom - min),
    right ? (r.right + d.dx).clamp(r.left + min, area.right) : r.right,
    bottom ? (r.bottom + d.dy).clamp(r.top + min, area.bottom) : r.bottom,
  );
}

/// Choix de la zone : un cadre posé sur la carte. Un doigt dans le cadre le
/// déplace, ses coins se tirent ; autour, la carte bouge normalement. Deux
/// doigts zooment partout.
class TripFrame extends StatefulWidget {
  const TripFrame({
    super.key,
    required this.map,
    required this.start,
    required this.onClose,
    required this.onChoose,
  });
  final MapController map;

  /// Lieu choisi, placé au milieu du cadre ; null : la carte reste où elle est.
  final LatLng? start;
  final VoidCallback onClose;
  final ValueChanged<LatLngBounds> onChoose;

  @override
  State<TripFrame> createState() => _TripFrameState();
}

class _TripFrameState extends State<TripFrame> {
  Rect? _rect;
  Size? _size;
  late Rect _area;
  double _zoom = 0;

  /// Vue de départ : environ 8 km de large.
  static const _startZoom = 12.0;
  static const _panelHeight = 196.0;
  static const _sidePanel = 300.0;

  /// Place du cadre au départ, et après un changement de taille de l'écran.
  void _layout(Size size, EdgeInsets pad, bool side) {
    if (_size == size) return;
    final first = _size == null;
    _size = size;
    _area = Rect.fromLTRB(
      pad.left + 20,
      pad.top + 20,
      size.width - pad.right - 20 - (side ? _sidePanel + 8 : 0),
      size.height - pad.bottom - 24 - (side ? 0 : _panelHeight),
    );
    final w = math.min(_area.width * 0.9, 420.0);
    final h = math.min(_area.height * 0.8, w * 1.05);
    _rect = Rect.fromCenter(center: _area.center, width: w, height: h);
    if (!first) return;
    final to = _rect!.center - size.center(Offset.zero);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cam = widget.map.camera;
      // Carte vue de loin : on s'approche, sinon la zone serait immense.
      final zoom = math.max(cam.zoom, _startZoom);
      if (widget.start case final p?) {
        widget.map.move(p, zoom, offset: to);
      } else if (zoom != cam.zoom) {
        widget.map.move(cam.center, zoom, offset: to);
      }
    });
  }

  LatLngBounds _bounds(MapCamera cam) {
    final r = _rect!;
    return LatLngBounds.fromPoints([
      for (final o in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight])
        cam.screenOffsetToLatLng(o),
    ]);
  }

  void _scale(ScaleUpdateDetails d) {
    if (d.pointerCount > 1) {
      final cam = widget.map.camera;
      widget.map.move(
        cam.center,
        (_zoom + math.log(d.scale) / math.ln2).clamp(6, 18),
      );
    } else {
      setState(() => _rect = moveFrame(_rect!, d.focalPointDelta, _area));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final side = size.height < 520 && size.width > 560;
        _layout(size, pad, side);
        final r = _rect!;
        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(child: CustomPaint(painter: _Shade(r))),
            ),
            Positioned.fromRect(
              rect: r,
              child: GestureDetector(
                key: const ValueKey('cadre'),
                behavior: HitTestBehavior.opaque,
                onScaleStart: (_) => _zoom = widget.map.camera.zoom,
                onScaleUpdate: _scale,
              ),
            ),
            for (final (i, c) in [
              r.topLeft,
              r.topRight,
              r.bottomLeft,
              r.bottomRight,
            ].indexed)
              Positioned.fromRect(
                rect: Rect.fromCenter(center: c, width: 48, height: 48),
                child: GestureDetector(
                  key: ValueKey('coin$i'),
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => setState(
                    () => _rect = moveFrame(_rect!, d.delta, _area, corner: i),
                  ),
                  child: Center(
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: spotYellow,
                        shape: BoxShape.circle,
                        border: Border.all(width: 3),
                      ),
                    ),
                  ),
                ),
              ),
            // La taille suit aussi les déplacements de la carte dessous.
            StreamBuilder<MapEvent>(
              stream: widget.map.mapEventStream,
              builder: (context, _) {
                final b = _bounds(widget.map.camera);
                final tooBig = tripTooBig(b);
                return Stack(
                  children: [
                    Positioned(
                      left: r.left,
                      width: r.width,
                      top: r.top + 10,
                      child: IgnorePointer(
                        child: Center(child: TripLabel(tripSize(b), size: 15)),
                      ),
                    ),
                    Align(
                      alignment: side
                          ? Alignment.centerRight
                          : Alignment.bottomCenter,
                      child: _panel(pad, side, tooBig, b),
                    ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _panel(EdgeInsets pad, bool side, bool tooBig, LatLngBounds b) =>
      Theme(
        data: menuTheme(),
        child: Material(
          color: Colors.black,
          textStyle: const TextStyle(color: Colors.white, fontSize: 14.5),
          borderRadius: side
              ? const BorderRadius.horizontal(left: Radius.circular(20))
              : const BorderRadius.vertical(top: Radius.circular(20)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              6,
              6 + (side ? pad.right : 0),
              14 + pad.bottom,
            ),
            child: SizedBox(
              width: side ? _sidePanel - 26 : 434,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(child: PanelTitle('Préparer sa sortie')),
                      IconButton(
                        tooltip: 'Fermer',
                        onPressed: widget.onClose,
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 14, bottom: 14),
                    child: Text(
                      tooBig
                          ? 'Zone trop grande : rapprocher la carte avec deux '
                                'doigts, ou réduire le cadre.'
                          : 'Télécharger une zone pour s\'en servir sans '
                                'réseau. Déplacer le cadre et tirer les coins.',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: TripAction(
                      label: 'Choisir cette zone',
                      onTap: tooBig ? null : () => widget.onChoose(b),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Étiquette noire posée sur la carte.
class TripLabel extends StatelessWidget {
  const TripLabel(this.text, {super.key, this.size = 12.5});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: Colors.white,
        fontSize: size,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// Grand bouton jaune, ou au contour gris ([second]).
class TripAction extends StatelessWidget {
  const TripAction({
    super.key,
    required this.label,
    required this.onTap,
    this.second = false,
  });
  final String label;
  final VoidCallback? onTap;
  final bool second;

  @override
  Widget build(BuildContext context) {
    const size = Size.fromHeight(50);
    final text = Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
    );
    return second
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: size,
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white54),
            ),
            onPressed: onTap,
            child: text,
          )
        : FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onTap,
            child: text,
          );
  }
}

/// Assombrit la carte hors du cadre et dessine son bord.
class _Shade extends CustomPainter {
  const _Shade(this.hole);
  final Rect hole;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..drawPath(
      ui.Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(hole),
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    )
    ..drawRect(
      hole,
      Paint()
        ..color = spotYellow
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );

  @override
  bool shouldRepaint(_Shade old) => old.hole != hole;
}
