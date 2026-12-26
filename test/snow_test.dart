// ignore_for_file: avoid_print

import 'dart:io';

import 'package:carto_meteo_gps/src/snow.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('point dans un massif, trou exclu', () {
    final r = AvalancheRegion('X', [
      [
        [LatLng(0, 0), LatLng(0, 10), LatLng(10, 10), LatLng(10, 0)],
        [LatLng(4, 4), LatLng(4, 6), LatLng(6, 6), LatLng(6, 4)],
      ],
    ]);
    expect(r.contains(const LatLng(2, 2)), isTrue);
    expect(r.contains(const LatLng(5, 5)), isFalse);
    expect(r.contains(const LatLng(12, 2)), isFalse);
  });

  test('webcam Windy', () {
    final w = parseWebcam({
      'webcamId': 123,
      'title': 'Verbier',
      'lastUpdatedOn': '2026-12-11T10:00:00.000Z',
      'location': {'latitude': 46.1, 'longitude': 7.2},
      'images': {
        'current': {
          'preview': 'https://x/p.jpg',
          'thumbnail': 'https://x/t.jpg',
        },
      },
    })!;
    expect(w.id, '123');
    expect(w.preview, 'https://x/p.jpg');
    expect(w.position.latitude, 46.1);
    // Sans « urls » (serveur Spot pas encore à jour) : page Windy par défaut.
    expect(w.pageUrl, 'https://www.windy.com/webcams/123');
    expect(w.providerUrl, isNull);
  });

  test('webcam Windy : liens', () {
    Webcam cam(Map urls) => parseWebcam({
      'webcamId': 123,
      'location': {'latitude': 46.1, 'longitude': 7.2},
      'urls': urls,
    })!;
    final w = cam({
      'detail': 'https://www.windy.com/-Webcams/123',
      'provider': 'http://verbier.ch/webcam',
    });
    expect(w.pageUrl, 'https://www.windy.com/-Webcams/123');
    expect(w.providerUrl, 'http://verbier.ch/webcam');
    expect(cam({'provider': 'javascript:alert(1)'}).providerUrl, isNull);
    expect(cam({'provider': ''}).providerUrl, isNull);
  });

  test('EAWS en direct (réseau)', () async {
    final d = await fetchAvalanche();
    expect(d.regions.where((r) => r.id.startsWith('FR-')), isNotEmpty);
    expect(d.regions.where((r) => r.id.startsWith('CH-')), isNotEmpty);
    expect(d.names['FR-01'], 'Chablais');
    // Chamonix est dans le massif du Mont-Blanc (FR-03).
    expect(d.regionAt(const LatLng(45.92, 6.87))?.id, 'FR-03');
    final day = d.days.first;
    print(
      '${day.date} FR-03=${day.level('FR-03')} '
      'CH-4116=${day.level('CH-4116')} jours=${d.days.length}',
    );
  }, skip: Platform.environment.containsKey('CI') ? 'réseau' : null);

  // Vérifie le format réel d'Open-Meteo (multi-points, multi-modèles).
  // Ignoré si le quota du jour est atteint.
  test('Open-Meteo en direct : neige fraîche et ensoleillement', () async {
    try {
      final s = await fetchSunshineGrid(
        southWest: const LatLng(45.8, 6.8),
        northEast: const LatLng(46.3, 7.5),
      );
      print('soleil : ${s.times.length} j, ex. ${s.cells.first.values}');
      expect(s.times, isNotEmpty);
      final f = await fetchDailyGrid(
        southWest: const LatLng(45.8, 6.8),
        northEast: const LatLng(46.3, 7.5),
        field: WeatherField.freshSnow,
      );
      print('neige fraîche : ${f.times}, ex. ${f.cells.first.values}');
      expect(f.times.length, greaterThan(3));
    } catch (e) {
      if ('$e'.contains('trop de demandes') ||
          '$e'.contains('Quota') ||
          '$e'.contains('ClientException')) {
        markTestSkipped('Open-Meteo injoignable : $e');
        return;
      }
      rethrow;
    }
  });
}
