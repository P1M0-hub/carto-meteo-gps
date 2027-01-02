import 'dart:io';

import 'package:carto_meteo_gps/src/alps_overview.dart';
import 'package:carto_meteo_gps/src/layers.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Carte d'ensemble des Alpes, sous OpenTopoMap aux couleurs d'hiver.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fondu entre les deux cartes', () {
    expect(topoShare(8), 0);
    expect(topoShare(9.3), 0);
    expect(topoShare(9.55), closeTo(.5, 1e-9));
    expect(topoShare(9.8), 1);
  });

  test('les noms ne se touchent pas, les grandes villes d\'abord', () async {
    final names = await loadOverviewNames();
    expect(names, hasLength(375));
    const crs = Epsg3857();
    Size measure(OverviewName n, double size) =>
        Size(n.name.length * size * .55, size * 1.12);
    for (final zoom in [5.0, 6.6, 8.0, 9.2]) {
      final placed = placeNames(names, zoom, measure);
      expect(placed.first.name.name, 'Grenoble');
      expect(placed.every((p) => zoom >= p.name.minZoom), isTrue);
      final boxes = [
        for (final p in placed)
          crs.latLngToOffset(p.name.point, zoom) + p.at &
              measure(p.name, p.size),
      ];
      for (var i = 0; i < boxes.length; i++) {
        for (var j = 0; j < i; j++) {
          expect(
            boxes[i].overlaps(boxes[j]),
            isFalse,
            reason: '${placed[i].name.name} sur ${placed[j].name.name} à $zoom',
          );
        }
      }
    }
  });

  testWidgets('OpenTopoMap n\'est demandé qu\'en zoomant ou hors de la zone', (
    t,
  ) async {
    final map = MapController();
    await t.pumpWidget(
      MaterialApp(
        home: FlutterMap(
          mapController: map,
          options: const MapOptions(
            initialCenter: LatLng(45.9, 8),
            initialZoom: 8,
          ),
          children: [
            WinterBase(base: baseLayer('opentopomap'), userAgent: 'essai'),
            const OverviewNames(),
          ],
        ),
      ),
    );
    await t.pump();
    Iterable<String> layers() => t
        .widgetList<TileLayer>(find.byType(TileLayer))
        .map((l) => (l.key! as ValueKey<String>).value);
    expect(layers(), ['alpes']);
    for (final (center, zoom, want) in const [
      (LatLng(45.9, 8), 5.0, ['loin', 'alpes']),
      (LatLng(40, 2), 8.0, ['loin', 'alpes']),
      (LatLng(45.9, 8), 9.5, ['alpes', 'topo']),
      (LatLng(45.9, 8), 12.0, ['topo']),
    ]) {
      map.move(center, zoom);
      await t.pump();
      expect(layers(), want, reason: '$zoom');
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 1));
  });

  test('les images annoncées sont livrées', () {
    final files = Directory('assets/carte-alpes')
        .listSync()
        .where((f) => f.path.endsWith('.webp'));
    expect(files, hasLength(382));
  });
}
