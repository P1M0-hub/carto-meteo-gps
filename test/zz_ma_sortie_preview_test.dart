import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:carto_meteo_gps/src/ma_sortie_ui.dart';
import 'package:carto_meteo_gps/src/spot_cloud.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Charge les images affichées, pour qu'elles soient sur l'aperçu.
Future<void> loadImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      final image = (e.widget as Image).image;
      if (image is! NetworkImage) await precacheImage(image, e);
    }
  });
  await tester.pump();
}

/// Aperçus de « Ma sortie » :
/// `SORTIE_PNG=/dossier FONTS=…/material_fonts flutter test test/zz_ma_sortie_preview_test.dart`.
void main() {
  final out = Platform.environment['SORTIE_PNG'];
  final m =
      Platform.environment['FONTS'] ??
      '/opt/flutter/bin/cache/artifacts/material_fonts';

  Future<void> fonts() async {
    for (final (fam, files) in [
      (
        'Roboto',
        ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf', '$m/Roboto-Medium.ttf'],
      ),
      ('MaterialIcons', ['$m/MaterialIcons-Regular.otf']),
    ]) {
      final l = FontLoader(fam);
      for (final f in files) {
        if (File(f).existsSync()) {
          l.addFont(
            Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
          );
        }
      }
      await l.load();
    }
    await initializeDateFormatting('fr_FR');
  }

  Future<void> shoot(WidgetTester tester, GlobalKey key, String name) async {
    await loadImages(tester);
    await tester.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final shot = await b.toImage(pixelRatio: 2);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('aperçu du formulaire', (tester) async {
    await fonts();
    tester.view.physicalSize = const Size(412 * 2, 1700 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final s = Sortie(id: 'x', date: DateTime(2026, 12, 19), trackFile: 'a.gpx')
      ..infoDone = true
      ..nom = 'Dent de Crolles'
      ..neige.altitudeSommet = 2062
      ..massif = 'Chartreuse'
      ..sommet = const LatLng(45.31, 5.86)
      ..neige.denivele = 1010
      ..neige.orientation = 'E'
      ..neige.diffMontee = 'PD'
      ..neige.diffDescente = 'AD-'
      ..neige.altitudeDepart = 1050
      ..neige.altitudeChaussage = 1050
      ..heureDepart = '08:12'
      ..heureArrivee = '13:40'
      ..meteoPrevue = 'Éclaircies, -6 / 2 °C, vent 25 km/h'
      ..meteoJuste = true
      ..neige.neige = [
        SnowBand(altitudes: '1700-2062 m', type: 'Poudreuse', epaisseur: 25),
        SnowBand(altitudes: '1050-1700 m', type: 'Croûte'),
      ]
      ..publish = true;
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: SortieFormScreen(sortie: s),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await shoot(tester, key, 'formulaire');
  }, skip: out == null);

  testWidgets('aperçu du bouton et du menu', (tester) async {
    await fonts();
    tester.view.physicalSize = const Size(412 * 2, 520 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    Widget btn(Widget icon, String a, [String? b]) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(height: 28, child: Center(child: icon)),
        const SizedBox(height: 4),
        Text(
          a,
          style: TextStyle(
            fontSize: 12,
            color: a == 'REC' ? recRed : Colors.white,
            fontWeight: a == 'REC' ? FontWeight.bold : null,
          ),
        ),
        if (b != null)
          Text(
            b,
            style: const TextStyle(fontSize: 10.5, color: Colors.white70),
          ),
      ],
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Builder(
            builder: (ctx) {
              return Scaffold(
                backgroundColor: Colors.black,
                body: Column(
                  children: [
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        btn(const RecIcon(size: 26), 'Ma sortie'),
                        btn(
                          const RecIcon(size: 26, recording: true),
                          'REC',
                          '1:24:05',
                        ),
                        btn(
                          const RecIcon(
                            size: 26,
                            recording: true,
                            paused: true,
                          ),
                          'Pause',
                          '1:24:05',
                        ),
                      ],
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => showSortieStartSheet(ctx),
                      child: const Text('menu'),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('menu'));
    await tester.pump(const Duration(milliseconds: 600));
    await shoot(tester, key, 'bouton-et-menu');
  }, skip: out == null);

  testWidgets('aperçu du menu de départ', (tester) async {
    await fonts();
    tester.view.physicalSize = const Size(412 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    late BuildContext c;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Builder(
            builder: (ctx) {
              c = ctx;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    showSortieStartSheet(c);
    await tester.pumpAndSettle();
    await shoot(tester, key, 'menu-depart');
  }, skip: out == null);

  testWidgets('aperçu de la fiche Sortie Spot', (tester) async {
    await fonts();
    tester.view.physicalSize = const Size(412 * 2, 900 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    late BuildContext c;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: Builder(
            builder: (ctx) {
              c = ctx;
              return const Scaffold();
            },
          ),
        ),
      ),
    );
    final o = PublishedSortie('x', {
      'nom': 'Croix des Chaux',
      'date': '2026-12-20',
      'lat': 46.29,
      'lon': 7.11,
      'altitude_sommet': 2241,
      'massif': 'Alpes vaudoises',
      'denivele': 950,
      'orientation': 'N',
      'heure_depart': '08:30',
      'heure_arrivee': '13:10',
      'meteo_prevue': 'Averses de neige, -2 / 0 °C, vent 12 km/h, neige 10 cm',
      'meteo_juste': true,
      'avalanches': 'Rien vu',
      'commentaire': 'Belle poudre en haut.',
      'neige': [
        {'altitudes': '1700-2062 m', 'type': 'Super powder', 'epaisseur': 25},
        {'altitudes': '1050-1700 m', 'type': 'Croûte'},
      ],
    });
    showModalBottomSheet<void>(
      context: c,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141414),
      builder: (ctx) =>
          recThemed(PublishedSortieSheet(sortie: o, onShowTrack: (_) {})),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await shoot(tester, key, 'fiche-sortie-spot');
  }, skip: out == null);
}
