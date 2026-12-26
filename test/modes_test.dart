import 'dart:io';

import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/meteogram.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:carto_meteo_gps/src/weather_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les trois modes de Spot : ce que chacun montre, et le passage de l'un à
/// l'autre.
void main() {
  final hours = [
    for (var i = 0; i < 110; i++)
      HourlyWeather(
        time: DateTime.now().add(Duration(hours: i)),
        temperature: -5,
        apparentTemperature: -9,
        precipProbability: 0,
        precipitation: 1,
        weatherCode: 73,
        cloudCover: 90,
        windSpeed: 10,
        windDirection: 300,
        windGusts: 20,
        freezingLevel: 1200,
        snowDepth: 0.85,
        snowfall: 1,
        sunshine: 0,
      ),
  ];

  for (final mode in SpotMode.values) {
    testWidgets('fiche d\'un point : mode ${mode.name}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initializeDateFormatting('fr_FR');
      tester.view.physicalSize = const Size(900, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: WeatherPage(
            point: const LatLng(45.9, 6.9),
            mode: mode,
            title: 'Test',
            avalanche: AvalancheData([], {}, []),
            debugWeather: PointWeather(
              model: weatherModels.first,
              elevation: 2000,
              hours: hours,
              daily: dailyFromHours(hours),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      final snow = mode == SpotMode.neige;
      for (final t in [
        'Hauteur de neige',
        'Neige fraîche',
        'Type de neige',
        'Danger d\'avalanche',
        'Isotherme 0 °C',
      ]) {
        expect(find.text(t), snow ? findsOneWidget : findsNothing, reason: t);
      }
      expect(find.textContaining('❄'), snow ? findsWidgets : findsNothing);
      expect(find.text('Vent'), findsOneWidget);
      expect(find.text('Température'), snow ? findsNothing : findsOneWidget);
      // La neige qui tombe reste dans la légende des précipitations.
      expect(find.text('Neige'), findsOneWidget);
      expect(tester.widget<Meteogram>(find.byType(Meteogram)).mode, mode);
    });
  }

  testWidgets('changer de mode : filtres propres à chacun, puis retrouvés', (
    tester,
  ) async {
    await initializeDateFormatting('fr_FR');
    // Vraie police : celle des tests, bien plus large, déborde partout.
    final fonts =
        '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        Future.value(
          ByteData.sublistView(File('$fonts/Roboto-$f.ttf').readAsBytesSync()),
        ),
      );
    }
    await roboto.load();
    final dir = Directory.systemTemp.createTempSync('spot_modes');
    addTearDown(() => dir.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    PackageInfo.setMockInitialValues(
      appName: 'Spot',
      packageName: 'test',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    SharedPreferences.setMockInitialValues({
      'mode': 'neige',
      'field_neige': 'snowDepth',
      'snowSource': 'hauteur',
      'windStations': true,
      'defaultCopernicus': true,
      'defaultOpenTopo': true,
      'slfStations': false,
    });
    // Petit écran : les trois noms de mode doivent tenir.
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: MapScreen()));
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    final p = await SharedPreferences.getInstance();
    final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold).first);
    final snowFilter = find.widgetWithText(FilterChip, 'Hauteur de neige');
    expect(snowFilter, findsOneWidget);

    Future<void> goTo(SpotMode mode) async {
      scaffold.openEndDrawer();
      await settle();
      await tester.tap(find.text('Menu'));
      await settle();
      final choice = find.widgetWithText(RadioListTile<SpotMode>, mode.title);
      expect(
        find.descendant(of: choice, matching: find.text(mode.slogan)),
        findsOneWidget,
      );
      await tester.tap(choice);
      await settle();
      expect(p.getString('mode'), mode.name);
      Navigator.of(tester.element(choice)).pop();
      await settle();
      if (!scaffold.isEndDrawerOpen) scaffold.openEndDrawer();
      await settle();
      expect(find.text(mode.title), findsOneWidget);
    }

    Future<void> closeDrawer() async {
      scaffold.closeEndDrawer();
      await settle();
    }

    final balises = find.text('Balises de vent en direct');
    await goTo(SpotMode.simple);
    expect(balises, findsNothing);
    expect(find.text('Neige fraîche'), findsNothing);
    expect(find.text('Température'), findsWidgets);
    await closeDrawer();
    expect(snowFilter, findsNothing);
    // Les balises choisies en mode Vent ne sont pas oubliées.
    expect(p.getBool('windStations'), isTrue);

    await goTo(SpotMode.vent);
    expect(balises, findsWidgets);
    await closeDrawer();
    expect(p.getBool('windStations'), isTrue);

    await goTo(SpotMode.neige);
    expect(balises, findsNothing);
    await closeDrawer();
    expect(snowFilter, findsOneWidget);
    expect(p.getBool('windStations'), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  });
}
