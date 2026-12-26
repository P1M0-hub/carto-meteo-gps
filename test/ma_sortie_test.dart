import 'dart:convert';

import 'package:carto_meteo_gps/src/gpx.dart';
import 'package:carto_meteo_gps/src/ma_sortie.dart';
import 'package:carto_meteo_gps/src/ma_sortie_net.dart';
import 'package:carto_meteo_gps/src/share_spot.dart';
import 'package:carto_meteo_gps/src/spot_cloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// Montée plein nord vers un sommet à 2500 m, puis descente vers l'est.
List<TrackPoint> _track() {
  final t0 = DateTime.utc(2026, 12, 19, 7, 30);
  final pts = <TrackPoint>[];
  for (var i = 0; i <= 100; i++) {
    pts.add(
      TrackPoint(
        LatLng(45.0 + i * 0.0005, 6.0),
        t0.add(Duration(minutes: i * 2)),
        // Bruit de ±4 m qui ne doit pas compter dans le dénivelé.
        elevation: 1500 + i * 10.0 + (i.isEven ? 4 : -4),
      ),
    );
  }
  for (var i = 1; i <= 60; i++) {
    pts.add(
      TrackPoint(
        LatLng(45.05, 6.0 + i * 0.0008),
        t0.add(Duration(minutes: 200 + i)),
        elevation: 2500 - i * 15.0,
      ),
    );
  }
  return pts;
}

void main() {
  test('liens envoyés : page de la sortie, site complet pour iPhone', () {
    expect(
      sortieLink('0123456789ab'),
      'https://spot.maxofficine.fr/sortie?id=0123456789ab',
    );
    expect(spotShareText, contains('$spotSiteUrl\n'));
    expect(spotShareText, isNot(contains('github.io')));
  });

  test('pré-remplissage à partir de la trace', () {
    final f = trackFacts(_track())!;
    expect(f.highest.latitude, closeTo(45.05, 1e-6));
    expect(f.highestElevation, closeTo(2500, 20));
    expect(f.startElevation, closeTo(1500, 15));
    expect(f.ascent, inInclusiveRange(960, 1010));
    expect(f.orientation, 'E');
    expect(hhmm(f.start!).length, 5);
  });

  test('cap et orientations', () {
    const a = LatLng(45, 6);
    expect(bearing(a, const LatLng(45.1, 6)), closeTo(0, 0.5));
    expect(bearing(a, const LatLng(45, 6.1)), closeTo(90, 0.5));
    expect(bearing(a, const LatLng(44.9, 6)), closeTo(180, 0.5));
  });

  test('Mercator aller-retour', () {
    const p = LatLng(45.8326, 6.8652);
    final (x, y) = toMercator(p);
    final back = fromMercator(x, y);
    expect(back.latitude, closeTo(p.latitude, 1e-9));
    expect(back.longitude, closeTo(p.longitude, 1e-9));
  });

  test('lecture des sommets Camptocamp', () {
    final json = jsonDecode('''
{"total":1,"documents":[{"elevation":4807,"waypoint_type":"summit",
 "locales":[{"lang":"fr","title":"Mont Blanc"}],
 "areas":[{"area_type":"country","locales":[{"title":"France"}]},
          {"area_type":"range","locales":[{"title":"Mont-Blanc"}]}],
 "geometry":{"geom":"{\\"type\\": \\"Point\\", \\"coordinates\\": [764226.66, 5753576.05]}"}}]}
''');
    final l = parseWaypoints(json);
    expect(l.single.name, 'Mont Blanc');
    expect(l.single.elevation, 4807);
    expect(l.single.massif, 'Mont-Blanc');
    expect(l.single.position.latitude, closeTo(45.833, 0.01));
  });

  test('sortie : JSON local et fiche publique', () {
    final s =
        Sortie(id: 'abc', date: DateTime(2026, 12, 19), trackFile: 't.gpx')
          ..nom = 'Dent de Crolles'
          ..participants = 'Paul'
          ..anonymous = true
          ..neige.neige = [SnowBand(altitudes: '1800-2000 m', epaisseur: 20)]
          ..meteoCommentaire = 'Plus de vent que prévu'
          ..publishedToken = 'secret';
    final back = Sortie.fromJson(jsonDecode(jsonEncode(s.toJson())));
    expect(back.nom, 'Dent de Crolles');
    expect(back.neige.neige.single.epaisseur, 20);
    final pub = s.toPublicJson();
    expect(pub.containsKey('participants'), isFalse); // anonyme
    expect(pub['meteo_commentaire'], 'Plus de vent que prévu');
    expect(jsonEncode(pub).contains('secret'), isFalse);
    expect(jsonEncode(pub).contains('t.gpx'), isFalse);
  });

  test('trace au format du serveur et réduction', () {
    final t = _track();
    final j = trackToJson(t);
    final back = trackFromJson(jsonDecode(jsonEncode(j)));
    expect(back.length, t.length);
    expect(back.first.position.latitude, closeTo(45, 1e-5));
    expect(thinTrack(t, maxPoints: 50).length, 51);
  });
}
