import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Aperçu du logo v2 (accueil, petits formats, bouton de la carte) :
/// LOGO_PNG=/tmp/logo.png flutter test test/zz_logo_preview_test.dart
void main() {
  final out = Platform.environment['LOGO_PNG'];
  const size = Size(412, 892);

  test('logo v2 : pleine largeur, soleil dans le creux du t', () {
    final l = spotLayout(size);
    expect(l.origin.dx, closeTo(6.1, 0.1));
    expect(l.dot.right, closeTo(412 - 6.1, 0.1));
    // Le soleil est centré en face du pied du t (314 unités d'épaisseur).
    expect(l.dot.center.dy, closeTo(l.origin.dy - 157 * l.scale, 1e-6));
  });

  testWidgets('aperçu du logo v2', (tester) async {
    debugDisableShadows = false; // montre la lueur du soleil
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    final l = spotLayout(size);
    final map = SpotLayout(
      origin: l.origin,
      scale: l.scale,
      dot: l.dot.shift(const Offset(-20, -250)),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Stack(
              children: [
                const Positioned(
                  left: 16,
                  top: 40,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 24,
                    children: [
                      SpotSmall(),
                      SpotSmall(size: 28),
                      SpotSmall(size: 26),
                      SpotSmall(size: 22, rec: true),
                      SpotLogo(size: 30, mono: true),
                    ],
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: map.dot.top - 30,
                  height: map.dot.height + 60,
                  child: const ColoredBox(color: Color(0xFFB9CBA5)),
                ),
                SpotDot(layout: map, outlined: true),
                SpotWord(layout: l),
                SpotDot(layout: l, halo: true),
              ],
            ),
          ),
        ),
      ),
    );
    debugDisableShadows = true;
    expect(find.byType(SpotSmall), findsNWidgets(4));
    if (out == null) return;
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(out).writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
