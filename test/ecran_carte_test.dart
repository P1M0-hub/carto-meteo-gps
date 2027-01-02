import 'dart:io';

import 'package:carto_meteo_gps/src/couches/time_cursor.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/menu/bottom_panel.dart';
import 'package:carto_meteo_gps/src/menu/icon_column.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// L'écran de la carte : panneau du bas, colonne d'icônes et soleil.
void main() {
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester t,
    Size size, [
    Map<String, Object> prefs = const {},
  ]) async {
    await initializeDateFormatting('fr_FR');
    final dir = Directory.systemTemp.createTempSync('ecran');
    addTearDown(() => dir.deleteSync(recursive: true));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => dir.path,
    );
    SharedPreferences.setMockInitialValues({'mode': 'neige', ...prefs});
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: MapScreen()));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 2));
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await settle(t);
  }

  final column = find.byType(IconColumn), sun = find.byType(SpotDot);
  const phone = Size(412, 892);

  testWidgets('le soleil ouvre et ferme la colonne', (t) async {
    await open(t, phone);
    expect(column, findsNothing);
    expect(find.text('3D'), findsOneWidget);
    await tap(t, sun);
    expect(column, findsOneWidget);
    await tap(t, sun);
    expect(column, findsNothing);
    await close(t);
  });

  testWidgets('barre de défilement : avec une couche qui dépend de l\'heure', (
    t,
  ) async {
    await open(t, phone);
    expect(find.byType(TimeSlider), findsNothing);
    await tap(t, sun);
    await tap(t, find.text('Pentes'));
    expect(find.text('Pentes > 30°'), findsOneWidget);
    expect(find.byType(TimeSlider), findsNothing);
    await tap(t, find.text('Vent'));
    expect(find.byType(TimeSlider), findsOneWidget);
    expect(find.text(' +1'), findsOneWidget);
    // Tout masquer depuis les réglages des couches.
    await tap(t, find.byTooltip('Réglages des couches affichées'));
    await tap(t, find.text('Masquer').first);
    await tap(t, find.text('Masquer'));
    expect(find.text('Masquer'), findsNothing);
    expect(find.byType(TimeSlider), findsNothing);
    await close(t);
  });

  testWidgets('gaucher : en miroir ; ordinateur : ouvert, noms complets', (
    t,
  ) async {
    addTearDown(() => leftHanded.value = false);
    await open(t, phone);
    await tap(t, sun);
    expect(t.getCenter(column).dx, greaterThan(300));
    expect(t.getCenter(sun).dx, greaterThan(300));
    leftHanded.value = true;
    await settle(t);
    expect(t.getCenter(column).dx, lessThan(100));
    expect(t.getCenter(sun).dx, lessThan(100));
    expect(t.getCenter(find.text('3D')).dx, greaterThan(300));
    await close(t);

    leftHanded.value = false;
    await open(t, const Size(1280, 760));
    expect(find.text('Neige fraîche'), findsOneWidget);
    await close(t);
  });

  testWidgets('tout en bas, une ligne : 3D, météogramme, position, soleil', (
    t,
  ) async {
    addTearDown(() => leftHanded.value = false);
    for (final size in const [Size(320, 568), phone, Size(1280, 760)]) {
      leftHanded.value = false;
      await open(t, size, {'field_neige': 'precipitation'});
      final row = [
        find.byTooltip('Vue 3D'),
        find.byTooltip('Météogramme'),
        find.byTooltip('Ma position'),
        sun,
      ];
      List<double> xs() => [for (final f in row) t.getCenter(f).dx];
      expect(xs(), [...xs()]..sort());
      for (final f in row) {
        expect(t.getCenter(f).dy, closeTo(t.getCenter(sun).dy, 2));
        expect(
          t.getCenter(f).dy - t.getCenter(find.byType(TextField)).dy,
          greaterThan(40),
        );
      }
      leftHanded.value = true;
      await settle(t);
      expect(xs().reversed, [...xs()]..sort());
      await close(t);
    }
  });

  testWidgets('sans lieu choisi, météogramme et 3D sont gris', (t) async {
    await open(t, phone);
    PanelButton button(String tip) => t.widget(
      find.byWidgetPredicate((w) => w is PanelButton && w.tip == tip),
    );
    expect(button('Vue 3D').enabled, isFalse);
    expect(button('Météogramme').enabled, isFalse);
    expect(button('Ma position').enabled, isTrue);
    await tap(t, find.byTooltip('Météogramme'));
    expect(find.textContaining('Choisis d\'abord un lieu'), findsOneWidget);
    await t.tapAt(const Offset(150, 300));
    await settle(t);
    expect(button('Vue 3D').enabled, isTrue);
    expect(button('Météogramme').enabled, isTrue);
    // Le « i » est dans la barre de recherche.
    expect(
      t.getCenter(find.byTooltip('Sources et infos')).dy,
      closeTo(t.getCenter(find.byType(TextField)).dy, 2),
    );
    await close(t);
  });

  testWidgets('Neige et Sorties : les vues en boutons', (t) async {
    String? yellow() {
      for (final m in t.widgetList<Material>(
        find.descendant(
          of: find.byType(BottomPanel),
          matching: find.byType(Material),
        ),
      )) {
        if (m.color == spotYellow) {
          return t
              .widget<Text>(
                find.descendant(
                  of: find.byWidget(m),
                  matching: find.byType(Text),
                ),
              )
              .data;
        }
      }
      return null;
    }

    Future<String?> saved(String key) async =>
        (await SharedPreferences.getInstance()).getString(key);

    await open(t, phone, {'field_neige': 'snowDepth', 'outings': true});
    expect(find.byTooltip('Modèle'), findsNothing);
    expect(yellow(), 'Satellite');
    await tap(t, find.text('Hauteur'));
    expect((yellow(), await saved('snowSource')), ('Hauteur', 'hauteur'));
    await tap(t, find.text('Skiabilité'));
    expect((yellow(), await saved('snowSource')), ('Skiabilité', 'zones'));

    // La pastille ouvre les réglages ; de là, les Sorties.
    await tap(t, find.byTooltip('Réglages des couches affichées'));
    await tap(t, find.text('Sorties ski'));
    await settle(t);
    expect(yellow(), '7 jours');
    await tap(t, find.text('Traces'));
    expect((yellow(), await saved('outingsView')), ('Traces', 'traces'));
    await close(t);
  });

  testWidgets('Enregistrer : dans la colonne, juste au-dessus de Menu', (
    t,
  ) async {
    await open(t, phone);
    final record = find.text('Ma sortie');
    expect(record, findsNothing);
    await tap(t, sun);
    expect(find.descendant(of: column, matching: record), findsOneWidget);
    final menu = find.text('Menu');
    expect(t.getRect(menu).top - t.getRect(record).top, closeTo(56, 1));
    expect(t.getRect(record).center.dx, closeTo(t.getRect(menu).center.dx, 1));
    await close(t);
  });

  for (final size in const [
    Size(320, 568),
    Size(360, 640),
    Size(740, 360),
    Size(915, 412),
    Size(900, 600),
  ]) {
    testWidgets('${size.width.round()}×${size.height.round()} : tout tient', (
      t,
    ) async {
      await open(t, size, {
        'field_neige': 'precipitation',
        'avalanche': true,
        'huts_neige': true,
      });
      if (column.evaluate().isEmpty) await tap(t, sun);
      expect(t.takeException(), isNull);
      // La colonne garde le fond, le menu et au moins une couche à l'écran.
      final box = t.getRect(column);
      expect(box.height, greaterThan(150));
      expect(box.bottom, lessThanOrEqualTo(size.height));
      await close(t);
    });
  }

  test('sauts de 12 heures', () {
    final t0 = DateTime(2027, 1, 1);
    final cursor = TimeCursor()..index = 5;
    final time = TimeLine(
      cursor: cursor,
      times: [for (var i = 0; i < 24; i++) t0.add(Duration(hours: i))],
      daily: false,
      onIndex: (_) {},
    );
    expect(time.jump(12), 17);
    expect(time.jump(-12), 0);
    cursor.index = 20;
    expect((time.jump(12), time.jump(-12)), (23, 8));
  });
}
