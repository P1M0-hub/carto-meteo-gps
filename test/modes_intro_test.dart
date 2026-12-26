import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/home_animations.dart';
import 'package:carto_meteo_gps/src/home_screen.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/modes_intro.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/tuto_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Première ouverture : mode selon la date, puis tuto des trois modes.
void main() {
  // Vraie police : celle des tests, bien plus large, déborderait.
  setUpAll(() async {
    final fin = FontLoader('SpotFin')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Inter-ExtraLight.ttf').readAsBytesSync(),
          ),
        ),
      );
    await fin.load();
  });
  setUp(() => homeAnimationsEnabled.value = true);

  test('première ouverture : le mode dépend de la date', () {
    for (final (m, d, mode) in [
      (10, 14, SpotMode.vent),
      (10, 15, SpotMode.neige),
      (12, 31, SpotMode.neige),
      (1, 1, SpotMode.neige),
      (3, 31, SpotMode.neige),
      (4, 1, SpotMode.vent),
      (7, 14, SpotMode.vent),
    ]) {
      expect(firstMode(DateTime(2027, m, d)), mode, reason: '$d/$m');
    }
  });

  test('ensuite : toujours le dernier mode choisi', () async {
    final summer = DateTime(2027, 7), winter = DateTime(2027, 12);
    SharedPreferences.setMockInitialValues({});
    expect(await loadSpotMode(now: summer), SpotMode.vent);
    expect(await loadSpotMode(now: winter), SpotMode.vent);
    SharedPreferences.setMockInitialValues({'mode': 'simple'});
    expect(await loadSpotMode(now: winter), SpotMode.simple);
    // Déjà installé, mode jamais changé : reste en mode Neige, même l'été.
    SharedPreferences.setMockInitialValues({'layer': 'opentopomap'});
    expect(await loadSpotMode(now: summer), SpotMode.neige);
  });

  test('tuto à l\'ouverture désactivé : pas de présentation', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await modesIntroDue(), isTrue);
    homeAnimationsEnabled.value = false;
    expect(await modesIntroDue(), isFalse);
    homeAnimationsEnabled.value = true;
    await markModesIntroSeen();
    expect(await modesIntroDue(), isFalse);
  });

  void mockFiles(WidgetTester tester) {
    final dir = Directory.systemTemp.createTempSync('spot_intro');
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
  }

  testWidgets('accueil : la présentation passe une fois, puis la carte', (
    tester,
  ) async {
    await initializeDateFormatting('fr_FR');
    mockFiles(tester);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await Future<void>.delayed(const Duration(milliseconds: 2300));
    });
    await tester.pump();
    expect(find.byType(ModesIntro), findsOneWidget);
    expect(find.byType(MapScreen), findsNothing);
    expect(await modesIntroDue(), isFalse);

    await tester.pump(const Duration(seconds: 6));
    expect(find.byType(MapScreen), findsNothing);
    await tester.pump(ModesIntro.duration);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MapScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });

  testWidgets('menu Tuto : en premier, même sans vidéo sur le téléphone', (
    tester,
  ) async {
    mockFiles(tester);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: TutoPage()));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text(modesIntroTitle));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ModesIntro), findsOneWidget);
    // Toucher l'écran ferme la présentation.
    await tester.tapAt(const Offset(100, 100));
    await tester.pumpAndSettle();
    expect(find.byType(ModesIntro), findsNothing);
    expect(find.text(modesIntroTitle), findsOneWidget);
  });

  // Petit téléphone, téléphone courant, téléphone couché.
  for (final size in const [Size(320, 568), Size(412, 892), Size(800, 360)]) {
    testWidgets('présentation lisible en ${size.width}×${size.height}', (
      tester,
    ) async {
      final out = Platform.environment['INTRO_PNG'];
      if (out != null) {
        const f =
            '/opt/flutter/bin/cache/artifacts/material_fonts/'
            'MaterialIcons-Regular.otf';
        final icons = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(ByteData.sublistView(File(f).readAsBytesSync())),
          );
        await icons.load();
      }
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: ModesIntroPage(),
          ),
        ),
      );
      for (final s in [2, 5, 8]) {
        await tester.pump(Duration(seconds: s));
        expect(tester.takeException(), isNull);
        if (out != null) {
          await tester.runAsync(() async {
            final b =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 2);
            final png = await img.toByteData(format: ui.ImageByteFormat.png);
            File('$out-${size.width.round()}-$s.png')
                .writeAsBytesSync(png!.buffer.asUint8List());
          });
        }
      }
      for (final m in SpotMode.values) {
        expect(
          find.bySemanticsLabel(RegExp('${m.title} : ${m.slogan}')),
          findsOneWidget,
        );
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
