import 'dart:io';

import 'package:carto_meteo_gps/src/couches/time_cursor.dart';
import 'package:carto_meteo_gps/src/favorites.dart';
import 'package:carto_meteo_gps/src/geocoding.dart';
import 'package:carto_meteo_gps/src/map_screen.dart';
import 'package:carto_meteo_gps/src/menu/bottom_panel.dart';
import 'package:carto_meteo_gps/src/menu/icon_column.dart';
import 'package:carto_meteo_gps/src/settings.dart';
import 'package:carto_meteo_gps/src/spot_brand.dart';
import 'package:carto_meteo_gps/src/weather_layers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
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
  final bottom = find.byType(BottomPanel);
  final legend = find.byTooltip(RegExp('la légende'));
  const phone = Size(412, 892);

  // Le lieu choisi a les mêmes logos, sur la carte.
  Finder button(String tip) =>
      find.descendant(of: bottom, matching: find.byTooltip(tip));

  testWidgets('le modèle et la légende s\'ouvrent sans le menu latéral', (
    t,
  ) async {
    await open(t, phone, {'field_neige': 'precipitation'});
    final model = find.byTooltip('Modèle');
    expect(find.byType(PrecipLegend), findsNothing);
    expect(model, findsNothing);
    await tap(t, legend);
    expect(find.byType(PrecipLegend), findsOneWidget);
    expect(model, findsOneWidget);
    expect(column, findsNothing);
    await tap(t, sun);
    expect(column, findsOneWidget);
    expect(find.byType(PrecipLegend), findsOneWidget);
    await tap(t, legend);
    expect(column, findsOneWidget);
    expect(find.byType(PrecipLegend), findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getBool('basOuvert'),
      isFalse,
    );
    await close(t);
  });

  testWidgets('le soleil ouvre et ferme la colonne', (t) async {
    await open(t, phone);
    expect(column, findsNothing);
    await tap(t, sun);
    expect(column, findsOneWidget);
    await tap(t, sun);
    expect(column, findsNothing);
    await close(t);
  });

  testWidgets('barre de défilement : avec une couche qui dépend de l\'heure', (
    t,
  ) async {
    await open(t, phone, {'basOuvert': true});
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
    expect(t.getCenter(find.byType(TextField)).dx, greaterThan(200));
    await close(t);

    leftHanded.value = false;
    await open(t, const Size(1280, 760));
    expect(find.text('Neige fraîche'), findsOneWidget);
    await close(t);
  });

  testWidgets('les logos dans l\'ordre, puis le trait, la recherche, l\'étoile '
      'et le soleil', (t) async {
    addTearDown(() => leftHanded.value = false);
    addTearDown(() => recentPlaces.value = const []);
    recentPlaces.value = const [
      Place(name: 'La Grave', point: LatLng(45.045, 6.306)),
    ];
    for (final size in const [Size(320, 568), phone, Size(1280, 760)]) {
      leftHanded.value = false;
      await open(t, size, {'field_neige': 'precipitation'});
      final logos = [
        button('Météogramme'),
        button('Vue 3D'),
        button('Préparer sa sortie'),
        button('Ma position'),
      ];
      final search = [
        find.byType(TextField),
        button('Lieux favoris et derniers lieux'),
        sun,
      ];
      final line = t.getCenter(find.byKey(const ValueKey('trait'))).dy;
      for (final row in [logos, search]) {
        List<double> xs() => [for (final f in row) t.getCenter(f).dx];
        expect(xs(), [...xs()]..sort());
        leftHanded.value = true;
        await settle(t);
        expect(xs().reversed, [...xs()]..sort());
        leftHanded.value = false;
        await settle(t);
        for (final f in row) {
          final y = t.getCenter(f).dy;
          expect(y, closeTo(t.getCenter(row.first).dy, 2));
          expect(y, row == logos ? lessThan(line) : greaterThan(line));
        }
      }
      expect(t.getSize(logos.first).width, 46);
      await close(t);
    }
  });

  testWidgets('un seul flux à la fois ; les repères s\'ajoutent', (t) async {
    await open(t, phone, {'field_neige': 'precipitation', 'avalanche': true});
    List<String> shown() => [
      for (final i in t.widget<BottomPanel>(bottom).layers) i.id,
    ];
    // Deux flux gardés d'une ancienne version : un seul reste.
    expect(shown(), ['precipitation']);
    await tap(t, sun);
    await tap(t, find.text('Refuges'));
    await tap(t, find.text('Avalan.'));
    expect(shown(), ['avalanche', 'huts']);
    await tap(t, find.text('Vent'));
    expect(shown(), ['wind', 'huts']);
    await tap(t, find.text('Vent'));
    expect(shown(), ['huts']);
    await close(t);
  });

  testWidgets('« Sources et infos » sous la légende', (t) async {
    await open(t, phone, {'field_neige': 'precipitation'});
    final info = find.text('Sources et infos');
    expect(info, findsNothing);
    await tap(t, legend);
    await tap(t, info);
    expect(find.text('Mentions'), findsOneWidget);
    await close(t);
  });

  testWidgets('à l\'ouverture, le dernier lieu est choisi', (t) async {
    addTearDown(() => recentPlaces.value = const []);
    recentPlaces.value = const [
      Place(name: 'La Grave', point: LatLng(45.045, 6.306)),
      Place(name: 'Chamonix', point: LatLng(45.923, 6.869)),
    ];
    await open(t, phone);
    expect(find.text('La Grave'), findsNWidgets(2));
    await tap(t, find.byTooltip('Lieux favoris et derniers lieux'));
    await tap(t, find.text('Chamonix'));
    expect(recentPlaces.value.map((p) => p.name), ['Chamonix', 'La Grave']);
    await close(t);
  });

  testWidgets('sans lieu : pas de logos, un message dans la recherche', (
    t,
  ) async {
    await open(t, phone);
    final invite = find.textContaining('Choisis un lieu', findRichText: true);
    final line = find.byKey(const ValueKey('trait'));
    final views = ['Météogramme', 'Vue 3D', 'Préparer sa sortie'].map(button);
    expect(invite, findsOneWidget);
    expect(line, findsNothing);
    for (final v in views) {
      expect(v, findsNothing);
    }
    expect(button('Ma position'), findsOneWidget);
    final low = t.getSize(bottom).height;
    await t.tapAt(const Offset(150, 300));
    await settle(t);
    expect(invite, findsNothing);
    expect(line, findsOneWidget);
    for (final v in views) {
      expect(v, findsOneWidget);
    }
    expect(button('Ma position'), findsOneWidget);
    expect(t.getSize(bottom).height, greaterThan(low + 50));
    await tap(t, find.byTooltip('Retirer ce lieu'));
    expect(invite, findsOneWidget);
    expect(t.getSize(bottom).height, low);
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
    expect(
      t.getRect(menu).top - t.getRect(record).top,
      inInclusiveRange(34, 44),
    );
    expect(t.getRect(record).left, closeTo(t.getRect(menu).left, 1));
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
      addTearDown(() => recentPlaces.value = const []);
      recentPlaces.value = const [
        Place(name: 'La Grave', point: LatLng(45.045, 6.306)),
      ];
      await open(t, size, {
        'field_neige': 'precipitation',
        'avalanche': true,
        'huts_neige': true,
      });
      if (column.evaluate().isEmpty) await tap(t, sun);
      for (var i = 0; i < 2; i++) {
        expect(t.takeException(), isNull);
        // Tout le menu est à l'écran, sans défilement ni recouvrement.
        final box = t.getRect(column), panel = t.getRect(bottom);
        expect(box.bottom, lessThanOrEqualTo(size.height));
        expect(box.overlaps(panel), isFalse);
        final items = find.descendant(
          of: column,
          matching: find.byType(InkWell),
        );
        expect(items, findsNWidgets(14));
        for (final e in items.evaluate()) {
          final r = t.getRect(find.byWidget(e.widget));
          expect(r.height, greaterThanOrEqualTo(20));
          expect(box.contains(r.topLeft), isTrue);
          expect(box.contains(r.bottomRight), isTrue);
        }
        await tap(t, legend);
      }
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
