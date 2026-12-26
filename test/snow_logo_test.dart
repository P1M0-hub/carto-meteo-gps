import 'dart:io';

import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:carto_meteo_gps/src/ma_sortie_ui.dart';
import 'package:carto_meteo_gps/src/snow_day.dart';
import 'package:carto_meteo_gps/src/snow_logo.dart';
import 'package:carto_meteo_gps/src/snow_type.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('un logo, et son image, pour chaque type', () {
    expect(snowLogos.keys.toSet(), sortieNeiges.toSet());
    for (final f in snowLogos.values) {
      expect(File('assets/neige/$f.png').existsSync(), isTrue, reason: f);
    }
    for (final t in SnowType.values) {
      for (final l in snowLogoTypes(t)) {
        expect(snowLogos, contains(l.label), reason: t.name);
      }
    }
  });

  testWidgets('évolution du jour : un logo par type, sans doublon', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SnowLogoRow.day(const [
          SnowSpan(SnowType.petitePoudreBeton, 8, 11),
          SnowSpan(SnowType.beton, 11, 12),
          SnowSpan(SnowType.moquette, 12, 17),
        ]),
      ),
    );
    final logos = tester.widgetList<SnowLogo>(find.byType(SnowLogo));
    expect(
      [for (final l in logos) l.type],
      ['Petite poudre', 'Béton', 'Moquette'],
    );
  });

  testWidgets('saisie : logo du type, cm pour la poudre seulement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final s = Sortie(id: 'x', date: DateTime(2026, 12, 19))
      ..infoDone = true
      ..neige.neige = [
        SnowBand(type: 'Super canadian powder', epaisseur: 45),
        SnowBand(type: 'Croûte'),
      ];
    await tester.pumpWidget(MaterialApp(home: SortieFormScreen(sortie: s)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('cm'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is SnowLogo && w.type == 'Croûte'),
      findsWidgets,
    );
  });
}
