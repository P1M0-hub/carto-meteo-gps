import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:carto_meteo_gps/src/geocoding.dart';
import 'package:carto_meteo_gps/src/places_offline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

const _tsv =
    'Torino\t45.0705\t7.6868\tIT\tPiémont\t870456\tTurin|Turijn\n'
    'Chamonix-Mont-Blanc\t45.9237\t6.8694\tFR\tHaute-Savoie\t8611\t\n'
    'Saint-Gervais-les-Bains\t45.8920\t6.7120\tFR\tHaute-Savoie\t5500\t\n'
    'Zermatt\t46.0207\t7.7491\tCH\tValais\t6629\t\n'
    'Les Praz de Chamonix\t45.9380\t6.8900\tFR\tChamonix-Mont-Blanc, Haute-Savoie\t0\t\n'
    'Turin\t46.2000\t2.1000\tFR\tCreuse\t0\t\n'
    'ligne invalide\n';

void main() {
  test('noms simplifiés : accents, tirets, St', () {
    expect(foldName('Saint-Gervais-les-Bains'), 'saint gervais les bains');
    expect(foldName('St Gervais'), 'saint gervais');
    expect(foldName('Évolène'), 'evolene');
    expect(foldName("L'Œuvre Straße"), 'l oeuvre strasse');
    expect(foldName('Kraków Łódź'), 'krakow lodz');
  });

  test('lecture de la base', () {
    final all = parseOfflinePlaces(_tsv);
    expect(all, hasLength(6));
    expect(all.first.country, 'Italie');
    expect(all.first.keys, ['torino', 'turin', 'turijn']);
  });

  test('recherche hors ligne', () {
    final all = parseOfflinePlaces(_tsv);
    List<String> names(String q, {LatLng? near}) => [
      for (final p in searchOffline(all, q, near: near)) p.name,
    ];
    expect(names('chamo'), ['Chamonix-Mont-Blanc', 'Les Praz de Chamonix']);
    expect(names('st gervais'), ['Saint-Gervais-les-Bains']);
    expect(names('praz'), ['Les Praz de Chamonix']);
    expect(names('zerm'), ['Zermatt']);
    expect(names('z'), isEmpty);
    // Le hameau « Turin » porte exactement ce nom : il passe devant
    // Torino, trouvé par son autre nom.
    expect(names('turin'), ['Turin', 'Torino']);
  });

  test('fusion avec Open-Meteo sans doublon', () {
    final off = [Place.offline(parseOfflinePlaces(_tsv)[1])];
    final online = [
      const Place(name: 'Chamonix-Mont-Blanc', point: LatLng(45.92, 6.87)),
      const Place(name: 'Chamonix', point: LatLng(46.06, 7.1)),
    ];
    final m = mergePlaces(off, online);
    expect(m.map((p) => p.name), ['Chamonix-Mont-Blanc', 'Chamonix']);
    expect(m.first.detail, 'Haute-Savoie, France');
  });

  test('base embarquée : France, Suisse, Italie détaillées', () {
    final gz = File(placesAsset).readAsBytesSync();
    final sw = Stopwatch()..start();
    final all = parseOfflinePlaces(
      utf8.decode(const GZipDecoder().decodeBytes(gz)),
    );
    final parse = sw.elapsedMilliseconds;
    expect(all.length, greaterThan(300000));
    String first(String q) {
      final r = searchOffline(all, q, near: const LatLng(45.92, 6.87));
      return '${r.first.name} (${r.first.countryCode})';
    }

    sw.reset();
    expect(first('arolla'), 'Arolla (CH)');
    expect(first('zinal'), 'Zinal (CH)');
    expect(first('les praz de cham'), 'Les Praz de Chamonix (FR)');
    expect(first('argentiere'), 'Argentière (FR)');
    expect(first('cervinia'), 'Breuil-Cervinia (IT)');
    expect(first('turin'), 'Turin (IT)');
    expect(first('geneve'), 'Genève (CH)');
    expect(first('munich'), 'Munich (DE)');
    // ignore: avoid_print
    print('lecture $parse ms, 8 recherches ${sw.elapsedMilliseconds} ms');
  });

  testWidgets('fenêtre des lieux : toucher un lieu le choisit', (t) async {
    // Base lue d'avance, hors de l'horloge simulée du test.
    await t.runAsync(() => loadOfflinePlaces());
    Place? chosen;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: PlaceSearchBar(place: null, onSelected: (p) => chosen = p),
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'arolla');
    // Délai de frappe, puis lecture de la base (vraie tâche asynchrone).
    await t.pump(const Duration(milliseconds: 500));
    for (
      var i = 0;
      i < 30 && find.text('Valais, Suisse').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Valais, Suisse'), findsWidgets);
    await t.tap(find.text('Valais, Suisse').first);
    await t.pump();
    expect(chosen?.name, 'Arolla');
  });
}
