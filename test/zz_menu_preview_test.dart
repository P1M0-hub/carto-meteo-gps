import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Images du menu et des réglages dans chaque mode, et réglages enregistrés
/// après chaque geste, pour comparer deux versions de Spot :
///
///   MENU_OUT=/tmp/avant MATERIAL_FONTS=… flutter test test/zz_menu_preview_test.dart
Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final out = Platform.environment['MENU_OUT'];
  final key = GlobalKey();

  Future<void> wait(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> open(
    WidgetTester t,
    SpotMode mode,
    Size size, {
    bool left = false,
  }) async {
    await initializeDateFormatting('fr_FR');
    final m = Platform.environment['MATERIAL_FONTS']!;
    await _font('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']);
    await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '/tmp/mstest',
        );
    PackageInfo.setMockInitialValues(
      appName: 'Spot',
      packageName: 'spot',
      version: '0',
      buildNumber: '0',
      buildSignature: '',
    );
    SharedPreferences.setMockInitialValues({
      'mode': mode.name,
      'defaultOpenTopo': true,
      'defaultCopernicus': true,
    });
    leftHanded.value = left;
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: const MapScreen(),
        ),
      ),
    );
    await wait(t);
  }

  Future<void> shot(WidgetTester t, String name) async {
    await wait(t);
    await t.runAsync(() async {
      final b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final png = await (await b.toImage()).toByteData(
        format: ui.ImageByteFormat.png,
      );
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
    final p = await SharedPreferences.getInstance();
    final keys = p.getKeys().toList()..sort();
    File('$out/$name.json').writeAsStringSync(
      const JsonEncoder.withIndent(' ')
          .convert({for (final k in keys) k: p.get(k)}),
    );
  }

  Future<void> tap(WidgetTester t, String text) async {
    await t.tap(find.text(text).last);
    await wait(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    leftHanded.value = false;
  }

  Future<void> drawer(WidgetTester t, {bool left = false}) async {
    final s = t.state<ScaffoldState>(find.byType(Scaffold).first);
    left ? s.openDrawer() : s.openEndDrawer();
    await wait(t);
  }

  for (final mode in SpotMode.values) {
    final n = mode.name;
    testWidgets('menu et réglages : $n', (t) async {
      await open(t, mode, const Size(412, 892));
      await shot(t, '$n-1-carte');
      await drawer(t);
      await shot(t, '$n-2-volet');
      // Une couche, puis un autre fond.
      await tap(t, 'Nébulosité');
      await shot(t, '$n-3-couche');
      await tap(t, 'OpenTopoMap');
      await tap(t, 'Swisstopo – photo aérienne');
      await shot(t, '$n-4-fond');
      await tap(t, 'Menu');
      await shot(t, '$n-5-reglages');
      await tap(t, 'Changer');
      await shot(t, '$n-6-modes');
      await close(t);
    }, skip: out == null);

    testWidgets('réglages ouverts : $n', (t) async {
      await open(t, mode, const Size(412, 3400));
      await drawer(t);
      await tap(t, 'Menu');
      for (final s in [
        if (mode == SpotMode.neige) 'ENREGISTRER MA SORTIE',
        'CARTES',
        'MÉTÉO',
        'SOURCES',
        'CONTACT',
        'COMPTES',
      ]) {
        await tap(t, s);
      }
      await shot(t, '$n-7-tout-ouvert');
      if (mode == SpotMode.neige) {
        await tap(t, 'Module « Ma sortie »');
        await tap(t, 'Rester anonyme');
        await shot(t, '$n-8-ma-sortie');
        await tap(t, 'Module « Ma sortie »');
        await tap(t, 'Rester anonyme');
      }
      await tap(t, 'Réglages des cartes');
      await shot(t, '$n-9-cartes');
      await tap(t, 'Mode gris');
      await t.tap(find.text('Swisstopo – photo aérienne').first);
      await shot(t, '$n-10-cartes-changees');
      await close(t);
    }, skip: out == null);
  }

  testWidgets('grand écran, gaucher et droitier', (t) async {
    for (final left in [false, true]) {
      await open(t, SpotMode.neige, const Size(1280, 900), left: left);
      await tap(t, 'Pentes > 30°');
      await shot(t, 'pc-${left ? 'gaucher' : 'droitier'}');
      await tap(t, 'Menu');
      await shot(t, 'pc-${left ? 'gaucher' : 'droitier'}-reglages');
      await tap(t, left ? 'Droitier' : 'Gaucher');
      await shot(t, 'pc-${left ? 'gaucher' : 'droitier'}-change');
      await close(t);
    }
  }, skip: out == null);

  testWidgets('gaucher, téléphone', (t) async {
    await open(t, SpotMode.vent, const Size(412, 892), left: true);
    await drawer(t, left: true);
    await shot(t, 'gaucher-volet');
    await close(t);
  }, skip: out == null);
}
