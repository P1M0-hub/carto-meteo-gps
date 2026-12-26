import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Découpes du tuto des trois modes, d'après un croquis fait à la main : la crête
/// de montagne de « Spot neige », et le bord de mer de « Spot vent ».
///
/// Les largeurs sont en unités de la maquette, un écran de 412 de large.
const _page = 412.0;

/// Tracé de la crête, de gauche à droite. Hauteurs : 0 au bas du slogan de
/// « Spotidien », 1 en haut du nom « Spot neige ».
const _ridge = <(double, double)>[
  (-1.0, 0.935),
  (2.2, 0.924),
  (5.4, 0.910),
  (6.9, 0.905),
  (9.2, 0.897),
  (11.4, 0.888),
  (12.8, 0.888),
  (15.0, 0.881),
  (17.8, 0.855),
  (20.0, 0.849),
  (22.8, 0.835),
  (25.0, 0.831),
  (27.0, 0.838),
  (29.4, 0.826),
  (32.9, 0.821),
  (35.4, 0.797),
  (37.6, 0.785),
  (40.0, 0.759),
  (43.4, 0.760),
  (45.7, 0.771),
  (47.0, 0.769),
  (48.8, 0.767),
  (51.1, 0.771),
  (53.9, 0.766),
  (57.3, 0.751),
  (59.8, 0.743),
  (62.8, 0.749),
  (64.5, 0.745),
  (67.5, 0.751),
  (68.8, 0.749),
  (71.0, 0.743),
  (73.0, 0.741),
  (76.3, 0.737),
  (78.5, 0.738),
  (79.8, 0.735),
  (82.1, 0.734),
  (83.5, 0.733),
  (85.7, 0.744),
  (87.8, 0.747),
  (89.7, 0.751),
  (92.5, 0.767),
  (94.5, 0.780),
  (97.6, 0.794),
  (100.4, 0.800),
  (102.3, 0.802),
  (105.0, 0.812),
  (107.8, 0.838),
  (109.3, 0.842),
  (111.4, 0.851),
  (113.6, 0.856),
  (115.0, 0.857),
  (117.9, 0.852),
  (119.8, 0.829),
  (122.5, 0.808),
  (124.7, 0.790),
  (127.4, 0.782),
  (128.8, 0.779),
  (131.0, 0.771),
  (134.2, 0.747),
  (136.2, 0.727),
  (138.5, 0.706),
  (141.1, 0.669),
  (142.5, 0.649),
  (144.3, 0.634),
  (146.0, 0.608),
  (148.0, 0.623),
  (151.0, 0.665),
  (153.4, 0.680),
  (156.6, 0.717),
  (160.0, 0.731),
  (162.9, 0.701),
  (165.0, 0.657),
  (167.2, 0.641),
  (170.5, 0.588),
  (173.9, 0.615),
  (176.0, 0.629),
  (179.3, 0.653),
  (180.7, 0.682),
  (183.0, 0.706),
  (185.5, 0.720),
  (189.0, 0.731),
  (191.1, 0.725),
  (194.0, 0.706),
  (195.5, 0.717),
  (197.7, 0.727),
  (201.0, 0.755),
  (203.5, 0.764),
  (205.8, 0.764),
  (208.6, 0.771),
  (210.2, 0.782),
  (211.5, 0.788),
  (214.0, 0.808),
  (216.9, 0.793),
  (219.6, 0.791),
  (222.0, 0.794),
  (223.3, 0.794),
  (225.8, 0.786),
  (227.8, 0.777),
  (229.8, 0.782),
  (231.9, 0.782),
  (233.6, 0.773),
  (236.7, 0.792),
  (239.6, 0.808),
  (242.5, 0.816),
  (245.2, 0.788),
  (248.5, 0.706),
  (251.9, 0.670),
  (255.1, 0.643),
  (257.5, 0.604),
  (260.9, 0.581),
  (263.2, 0.546),
  (265.2, 0.523),
  (267.5, 0.486),
  (269.7, 0.480),
  (271.2, 0.476),
  (273.4, 0.460),
  (275.3, 0.449),
  (277.7, 0.426),
  (280.0, 0.400),
  (282.8, 0.370),
  (285.8, 0.338),
  (287.5, 0.306),
  (289.8, 0.279),
  (291.5, 0.256),
  (294.5, 0.224),
  (296.7, 0.257),
  (299.0, 0.278),
  (301.3, 0.322),
  (302.6, 0.342),
  (305.0, 0.371),
  (308.2, 0.393),
  (311.5, 0.429),
  (313.5, 0.506),
  (316.2, 0.504),
  (318.5, 0.490),
  (320.2, 0.479),
  (322.5, 0.478),
  (324.0, 0.521),
  (326.0, 0.563),
  (327.8, 0.593),
  (330.5, 0.665),
  (332.8, 0.683),
  (335.6, 0.698),
  (337.8, 0.700),
  (341.1, 0.706),
  (343.4, 0.714),
  (344.9, 0.721),
  (347.5, 0.718),
  (349.2, 0.711),
  (352.0, 0.699),
  (354.4, 0.697),
  (356.0, 0.690),
  (359.0, 0.668),
  (361.0, 0.660),
  (363.0, 0.656),
  (365.3, 0.627),
  (368.5, 0.592),
  (370.7, 0.622),
  (372.5, 0.649),
  (374.1, 0.750),
  (376.0, 0.829),
  (378.2, 0.829),
  (380.4, 0.836),
  (381.8, 0.851),
  (385.0, 0.865),
  (386.5, 0.864),
  (389.1, 0.872),
  (391.6, 0.861),
  (394.3, 0.864),
  (396.0, 0.855),
  (398.6, 0.855),
  (401.5, 0.857),
  (404.7, 0.814),
  (407.5, 0.780),
  (410.5, 0.625),
  (413.0, 0.461),
];

/// Sommet de la crête, dans la même mesure.
final double ridgeTop = _ridge.map((p) => p.$2).reduce(math.min);

/// Tout ce qui est sous la crête, jusqu'à [bottom]. [y] est la hauteur du
/// sommet, [gap] la distance entre le slogan et le nom. Sur un écran large, la
/// chaîne continue de chaque côté, en miroir.
Path underRidge(Size size, double unit, double y, double gap, double bottom) {
  final tile = _page * unit;
  final left = (size.width - tile) / 2;
  final around = (left / tile).ceil();
  final path = Path()..moveTo(left - around * tile, bottom);
  for (var i = -around; i <= around; i++) {
    final x = left + i * tile;
    for (final p in i.isEven ? _ridge : _ridge.reversed) {
      path.lineTo(
        x + (i.isEven ? p.$1 : _page - p.$1) * unit,
        // Répétée, la remontée du bord droit ferait une aiguille.
        y + ((around > 0 && p.$1 > 402 ? 0.85 : p.$2) - ridgeTop) * gap,
      );
    }
  }
  return path
    ..lineTo(left + (around + 1) * tile, bottom)
    ..close();
}

/// Tracé de la côte, de l'eau jusqu'au bord droit, hauteurs vers le haut.
const _coast = <(double, double)>[
  (218.0, -8.0),
  (221.5, -2.2),
  (224.5, 4.0),
  (226.7, 5.8),
  (228.3, 7.9),
  (231.0, 12.0),
  (233.9, 14.2),
  (237.1, 16.4),
  (239.0, 18.0),
  (240.8, 21.1),
  (242.7, 23.7),
  (245.0, 26.0),
  (248.3, 31.0),
  (251.5, 36.0),
  (253.8, 37.4),
  (255.6, 37.8),
  (258.0, 39.0),
  (260.7, 40.0),
  (263.0, 40.2),
  (266.4, 40.2),
  (268.5, 39.5),
  (270.2, 39.7),
  (272.5, 39.5),
  (275.0, 39.0),
  (277.4, 38.7),
  (280.0, 38.7),
  (282.1, 39.1),
  (283.8, 39.9),
  (285.5, 40.9),
  (287.6, 41.4),
  (290.0, 42.0),
  (292.6, 43.0),
  (295.9, 44.6),
  (299.1, 44.6),
  (301.8, 45.2),
  (305.0, 45.5),
  (307.2, 46.2),
  (309.0, 46.2),
  (312.2, 47.2),
  (313.9, 47.0),
  (317.4, 47.2),
  (320.0, 48.0),
  (322.5, 47.9),
  (325.3, 47.9),
  (328.7, 49.5),
  (331.3, 49.2),
  (332.8, 49.3),
  (335.0, 50.0),
  (337.2, 49.9),
  (339.3, 50.1),
  (341.2, 49.8),
  (344.4, 49.7),
  (347.7, 50.4),
  (350.0, 51.5),
  (352.0, 51.0),
  (355.4, 49.7),
  (357.7, 49.1),
  (360.5, 49.2),
  (362.8, 49.7),
  (365.0, 50.0),
  (367.5, 50.9),
  (369.8, 50.8),
  (371.7, 51.3),
  (375.0, 51.9),
  (378.2, 51.3),
  (380.0, 51.0),
  (382.1, 50.6),
  (384.4, 50.1),
  (385.8, 49.8),
  (388.3, 50.2),
  (391.6, 49.2),
  (393.6, 48.6),
  (395.1, 48.6),
  (397.5, 47.5),
  (400.7, 47.1),
  (402.7, 46.4),
  (405.9, 46.2),
  (409.0, 46.4),
  (411.6, 46.2),
  (413.0, 46.5),
];

/// Hauteur de la découpe du bord de mer, drapeau compris.
const seasideHeight = 88.0;

/// Bord de mer posé en bas de l'écran, à l'échelle [unit] : des vagues, un
/// voilier à corne et la côte avec son drapeau. Le vent vient de la droite :
/// le voilier file vent arrière, flamme et drapeau flottent vers la gauche.
void paintSeaside(Canvas canvas, Size size, double unit, double seconds) {
  final edge = size.width / 2 / unit;
  canvas
    ..save()
    ..translate(size.width / 2, size.height)
    ..scale(unit, -unit)
    ..translate(-_page / 2, 0);
  final from = _page / 2 - edge - 2, to = _page / 2 + edge + 2;
  final black = Paint()..color = Colors.black;

  final coast = Path()..moveTo(_coast.first.$1, -9);
  for (final (x, y) in _coast) {
    coast.lineTo(x, y);
  }
  // Écran large : le plateau continue, en aller et retour.
  final plateau = [
    for (final p in _coast)
      if (p.$1 > 300) p,
  ];
  for (var i = 1; _page + (i - 1) * 113 < to; i++) {
    for (final (x, y) in i.isOdd ? plateau.reversed : plateau) {
      coast.lineTo(_page + (i - 1) * 113 + (i.isOdd ? 413 - x : x - 300), y);
    }
  }
  canvas.drawPath(
    coast
      ..lineTo(to + 120, 40)
      ..lineTo(to + 120, -9)
      ..close(),
    black,
  );
  _flagpole(canvas, seconds);

  const boat = 183.0;
  canvas
    ..save()
    ..translate(boat, 11.5 + 0.9 * math.sin(seconds * 2.1))
    ..rotate(0.025 * math.sin(seconds * 2.1 + 1.2));
  _boat(canvas, seconds);
  canvas.restore();

  // L'eau passe devant la coque et le pied des rochers.
  final sea = Path()..moveTo(from, -9);
  for (var u = from - 10; u <= 244; u += 0.8) {
    final p = _swell(u, seconds);
    sea.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(
    sea
      ..lineTo(244, -9)
      ..close(),
    black,
  );
  // Reflets : quelques rides claires sur l'eau.
  final glint = Paint()
    ..color = Colors.white
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 0.7;
  for (final (depth, step, length, phase) in [
    (3.4, 31.0, 12.0, 0.0),
    (6.6, 43.0, 16.0, 19.0),
  ]) {
    final first = ((from - phase) / step).floor();
    for (var i = first; phase + i * step + length < 226; i++) {
      final x0 = phase + i * step + 5 * math.sin(i * 2.4);
      final line = Path();
      for (var d = 0.0; d <= length; d += 1) {
        final p = _swell(x0 + d, seconds).translate(0, -depth);
        d == 0 ? line.moveTo(p.dx, p.dy) : line.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(line, glint);
    }
  }
  canvas.restore();
}

/// Point de la surface de l'eau parti de [u] : il tourne au passage de la
/// houle, ce qui creuse les creux et pince les crêtes. Les vagues vont dans le
/// sens du vent, plus fortes au large qu'au pied de la côte.
Offset _swell(double u, double seconds) {
  final open = ((225 - u) / 150).clamp(0.38, 1.0);
  var p = Offset(u, 12);
  for (final (length, radius, speed) in [
    (41.0, 4.4 * open, 0.2),
    (23.0, 0.9 * open, 0.31),
    (9.5, 0.22, 0.6),
  ]) {
    final a = (u / length + seconds * speed) * 2 * math.pi;
    p += Offset(-math.sin(a), math.cos(a)) * radius;
  }
  // Crêtes penchées vers l'avant.
  return p.translate(-0.3 * math.max(0, p.dy - 12), 0);
}

/// Mât de pavillon planté sur la côte.
void _flagpole(Canvas canvas, double seconds) {
  const x = 317.0, foot = 45.0, top = 86.0;
  final black = Paint()..color = Colors.black;
  canvas
    ..drawPath(
      Path()
        ..moveTo(x - 1.1, foot)
        ..lineTo(x - 0.6, top)
        ..lineTo(x + 0.6, top)
        ..lineTo(x + 1.1, foot)
        ..close(),
      black,
    )
    ..drawCircle(const Offset(x, top + 0.8), 1.3, black)
    ..drawPath(
      _streamer(
        const Offset(x - 0.4, top - 1.6),
        length: 27,
        height: 15,
        end: 14,
        sway: 2.3,
        waves: 1.25,
        seconds: seconds,
      ),
      black,
    );
}

/// Étoffe qui flotte vers la gauche depuis [at], son coin haut.
Path _streamer(
  Offset at, {
  required double length,
  required double height,
  required double end,
  required double sway,
  required double waves,
  required double seconds,
}) {
  const n = 28;
  Offset point(int i, double side) {
    final t = i / n;
    final a = (t * waves - seconds * 1.1) * 2 * math.pi;
    final drop = sway * math.sqrt(t) * math.sin(a) - 1.6 * t;
    final h = height + (end - height) * t;
    // Le bas du tissu traîne un peu, et l'étoffe se raccourcit dans les plis.
    return at +
        Offset(
          -length * t + side * 1.2 * t * math.cos(a),
          drop - (height - h) / 2 - side * h,
        );
  }

  final path = Path()..moveTo(at.dx, at.dy);
  for (var i = 0; i <= n; i++) {
    final p = point(i, 0);
    path.lineTo(p.dx, p.dy);
  }
  for (var i = n; i >= 0; i--) {
    final p = point(i, 1);
    path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

/// Cotre à corne cap à gauche, le pied du mât en (0, 7), flottaison à 0.
void _boat(Canvas canvas, double seconds) {
  final black = Paint()..color = Colors.black;
  Paint line(double w) => Paint()
    ..color = Colors.black
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = w;

  // Coque : étrave droite, tonture, voûte à l'arrière.
  canvas
    ..drawPath(
      Path()
        ..moveTo(-21, 8.4)
        ..quadraticBezierTo(2, 4.6, 31, 7.6)
        ..quadraticBezierTo(27, 2.5, 22, -4)
        ..lineTo(-18, -4)
        ..quadraticBezierTo(-20.5, 1, -21, 8.4)
        ..close(),
      black,
    )
    // Beaupré, rouf.
    ..drawLine(const Offset(-19, 7.6), const Offset(-34, 11), line(0.9))
    ..drawPath(
      Path()
        ..moveTo(3, 5)
        ..lineTo(3.6, 8.6)
        ..lineTo(13, 8.4)
        ..lineTo(14, 5)
        ..close(),
      black,
    )
    // Mât, bôme, corne.
    ..drawLine(const Offset(0, 5), const Offset(0.6, 62), line(1.1))
    ..drawLine(const Offset(0, 11.4), const Offset(32, 12.6), line(0.9))
    ..drawLine(const Offset(0.4, 41.5), const Offset(20.5, 57.5), line(0.9))
    // Drisse de pic, étais, écoute.
    ..drawLine(const Offset(0.6, 60), const Offset(14, 52.3), line(0.35))
    ..drawLine(const Offset(0.6, 60), const Offset(-34, 11), line(0.35))
    ..drawLine(const Offset(29, 12.4), const Offset(27, 7), line(0.35))
    // Grand-voile à corne, la chute gonflée.
    ..drawPath(
      Path()
        ..moveTo(1.6, 12.8)
        ..lineTo(1.9, 41)
        ..lineTo(19.6, 55.2)
        ..quadraticBezierTo(28.5, 34, 30.4, 13.8)
        ..quadraticBezierTo(16, 11.6, 1.6, 12.8)
        ..close(),
      black,
    )
    // Trinquette, puis foc sur le beaupré.
    ..drawPath(
      Path()
        ..moveTo(-1.6, 45)
        ..quadraticBezierTo(-13.5, 28, -18.5, 10.8)
        ..quadraticBezierTo(-10, 10.2, -3, 12.6)
        ..quadraticBezierTo(-4.6, 29, -1.6, 45)
        ..close(),
      black,
    )
    ..drawPath(
      Path()
        ..moveTo(-1.4, 55.5)
        ..quadraticBezierTo(-20.5, 34, -32.4, 12.2)
        ..quadraticBezierTo(-26, 12, -20.6, 14.4)
        ..quadraticBezierTo(-15.5, 32, -1.4, 55.5)
        ..close(),
      black,
    )
    // Flamme en tête de mât.
    ..drawPath(
      _streamer(
        const Offset(0.4, 62.4),
        length: 11,
        height: 2.6,
        end: 0.2,
        sway: 0.9,
        waves: 1.1,
        seconds: seconds,
      ),
      black,
    );
}
