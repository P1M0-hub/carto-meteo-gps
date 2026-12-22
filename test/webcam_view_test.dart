import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/webcam_view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// WEBCAM_PNG=dossier écrit des aperçus (sans image : pas de réseau en test).
void main() {
  testWidgets('toucher l\'image d\'une webcam l\'ouvre en grand', (
    tester,
  ) async {
    await initializeDateFormatting('fr_FR');
    final orientations = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (c) async {
        if (c.method == 'SystemChrome.setPreferredOrientations') {
          orientations.add(c.arguments);
        }
        return null;
      },
    );
    tester.view.physicalSize = const Size(412, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    Future<void> shot(String name) async {
      final dir = Platform.environment['WEBCAM_PNG'];
      if (dir == null) return;
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    final w = Webcam(
      id: '123',
      title: 'Verbier',
      position: const LatLng(46.1, 7.2),
      preview: 'https://x/p.jpg',
      updated: DateTime(2026, 12, 22, 10),
      providerUrl: 'https://verbier.ch',
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showWebcamDialog(ctx, w),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('Site de la webcam'), findsOneWidget);
    expect(find.text('Voir sur Windy'), findsOneWidget);
    await shot('fiche');

    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pumpAndSettle();
    expect(find.byType(WebcamFullScreen), findsOneWidget);
    expect(orientations.last, contains('DeviceOrientation.landscapeLeft'));
    tester.view.physicalSize = const Size(850, 412);
    await tester.pumpAndSettle();
    await shot('plein-ecran');

    // Deux touchers : zoom, puis retour.
    double zoom() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    for (final expected in [2.5, 1.0]) {
      await tester.tapAt(const Offset(420, 150));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(420, 150));
      await tester.pumpAndSettle();
      expect(zoom(), expected);
    }

    await tester.tap(find.byTooltip('Fermer').last);
    await tester.pumpAndSettle();
    expect(find.byType(WebcamFullScreen), findsNothing);
    expect(orientations.last, isEmpty);
    expect(find.text('Verbier'), findsOneWidget);
  });
}
