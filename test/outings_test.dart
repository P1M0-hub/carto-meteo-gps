import 'dart:convert';

import 'package:carto_meteo_gps/src/outings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('Mercator EPSG:3857 aller-retour', () {
    final p = mercatorToLatLng(671590.5, 5659652.8);
    expect(p.latitude, closeTo(45.24, 0.01));
    expect(p.longitude, closeTo(6.03, 0.01));
    final (x, y) = latLngToMercator(p);
    expect(x, closeTo(671590.5, 0.5));
    expect(y, closeTo(5659652.8, 0.5));
  });

  test('sortie partenaire (skitour)', () {
    final o = parsePartnerOuting({
      'id': 'skitour:189626',
      'source': 'skitour',
      'url': 'https://skitour.fr/sorties/189626',
      'title': 'Double Belle Etoile',
      'lang': 'fr',
      'date': '2026-12-15',
      'date_end': '2026-12-15',
      'author': {'name': 'Maxime'},
      'activities': ['skitouring'],
      'rating': {'ski_rating_min': '3.3', 'ski_rating_max': '3.3'},
      'elevation_max': 2718,
      'height_diff_up': 1250,
      'orientations': ['N'],
      'region': 'Belledonne',
      'geometry': {
        'geom': '{"type":"Point","coordinates":[671590.5,5659652.8]}',
        'quality': 'summit',
      },
      'credit': {'site': 'skitour.fr'},
    })!;
    expect(o.site, 'skitour.fr');
    expect(o.author, 'Maxime');
    expect(o.rating, '3.3');
    expect(o.approximate, isFalse);
    expect(o.date, DateTime(2026, 12, 15));
  });

  test('sortie Camptocamp sans url, hors ski, sans position', () {
    final base = {
      'id': 'c2c:1974500',
      'source': 'c2c',
      'document_id': 1974500,
      'url': null,
      'lang': 'fr',
      'title': 'Mont Lachat',
      'date': '2026-12-15',
      'activities': ['skitouring'],
      'geometry': {
        'geom': '{"type":"Point","coordinates":[721335.8,5774518.3]}',
        'quality': 'area_centroid',
      },
      'credit': {'site': 'camptocamp.org'},
    };
    final o = parsePartnerOuting(base)!;
    expect(o.url, 'https://www.camptocamp.org/outings/1974500/fr');
    expect(o.approximate, isTrue);
    expect(
      parsePartnerOuting({
        ...base,
        'activities': ['hiking'],
      }),
      isNull,
    );
    expect(parsePartnerOuting({...base, 'geometry': null}), isNull);
  });

  test('requête : ski de rando, bbox en mètres, 7 jours', () {
    final q = outingsQuery(
      southWest: const LatLng(45, 6),
      northEast: const LatLng(46, 7),
      today: DateTime(2026, 12, 16),
    );
    expect(q['act'], 'skitouring');
    expect(q['date'], '2026-12-10,2026-12-16');
    expect(q['bbox']!.split(',').length, 4);
  });

  test('secours sur /outings si /partner-outings échoue', () async {
    final client = MockClient((req) async {
      expect(req.headers['User-Agent'], outingsUserAgent);
      if (req.url.path == '/partner-outings') return http.Response('', 404);
      return http.Response(
        jsonEncode({
          'total': 1,
          'documents': [
            {
              'document_id': 1,
              'locales': [
                {'lang': 'fr', 'title': 'Grand Som'},
              ],
              'date_end': '2026-12-14',
              'geometry': {
                'geom': '{"type": "Point", "coordinates": [650000, 5680000]}',
              },
              'areas': [
                {'area_type': 'range', 'title': 'Chartreuse'},
              ],
            },
          ],
        }),
        200,
      );
    });
    final r = await fetchOutings(
      southWest: const LatLng(45, 5),
      northEast: const LatLng(46, 6),
      client: client,
      today: DateTime(2026, 12, 16),
    );
    expect(r.partners, isFalse);
    expect(r.outings.single.title, 'Grand Som');
    expect(r.outings.single.region, 'Chartreuse');
  });
}
