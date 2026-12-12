import 'dart:io';
import 'dart:ui' as ui;

import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final out = Platform.environment['MAP_PNG'];
  testWidgets('carte : bandeau avec le point jaune', (tester) async {
    await initializeDateFormatting('fr_FR');
    const m = '/opt/flutter/bin/cache/artifacts/material_fonts';
    await _font('Roboto', ['$m/Roboto-Regular.ttf', '$m/Roboto-Bold.ttf']);
    await _font('MaterialIcons', ['$m/MaterialIcons-Regular.otf']);
    await _font('SpotDisplay', ['assets/fonts/InterDisplay-Black.otf']);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '/tmp/mstest',
        );
    SharedPreferences.setMockInitialValues({
      'mode': 'neige',
      'slopes_neige': true,
      'field_neige': 'cloudCover',
      'defaultOpenTopo': true,
    });
    tester.view.physicalSize = const Size(412 * 2, 892 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: const MapScreen(),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    if (Platform.environment['MAP_DRAWER'] != null) {
      tester.state<ScaffoldState>(find.byType(Scaffold).first).openEndDrawer();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }
    if (out != null) {
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }, skip: out == null);
}
