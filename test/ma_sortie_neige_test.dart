import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:carto_meteo_gps/src/ma_sortie_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'décocher « Spot avait raison » garde chaque tranche de neige à sa place',
    (tester) async {
      await initializeDateFormatting('fr_FR');
      tester.view.physicalSize = const Size(412 * 2, 2600 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final s =
          Sortie(id: 'x', date: DateTime(2026, 12, 19), trackFile: 'a.gpx')
            ..infoDone = true
            ..nom = 'Dent de Crolles'
            ..sommet = const LatLng(45.31, 5.86)
            ..meteoPrevue = 'Éclaircies, -6 / 2 °C, vent 25 km/h'
            ..meteoJuste = true
            ..neige.neige = [
              SnowBand(altitudes: '1800-2351 m', type: 'Poudreuse'),
              SnowBand(altitudes: '1445-1800 m', type: 'Croûte'),
            ];
      await tester.pumpWidget(MaterialApp(home: SortieFormScreen(sortie: s)));
      await tester.pump(const Duration(milliseconds: 300));

      List<String> altitudes() => [
        for (final f in tester.widgetList<TextField>(
          find.descendant(
            of: find.byType(TextFormField),
            matching: find.byType(TextField),
          ),
        ))
          if (f.decoration?.labelText == 'Altitudes') f.controller!.text,
      ];
      expect(altitudes(), ['1800-2351 m', '1445-1800 m']);

      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Spot avait raison'),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(s.meteoJuste, isFalse);
      expect(altitudes(), ['1800-2351 m', '1445-1800 m']);
    },
  );
}
