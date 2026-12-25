import 'dart:convert';

import 'package:carto_meteo_gps/src/om_cache.dart';
import 'package:carto_meteo_gps/src/weather.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Réponse Open-Meteo d'un point pour deux modèles : AROME HD sur 24 h
/// (sans isotherme), ARPEGE sur 72 h.
Map<String, dynamic> _twoModels(DateTime t0) {
  String iso(int i) =>
      t0.add(Duration(hours: i)).toIso8601String().substring(0, 16);
  return {
    'elevation': 1035,
    'hourly': {
      'time': [for (var i = 0; i < 72; i++) iso(i)],
      'temperature_2m_meteofrance_arome_france_hd': [
        for (var i = 0; i < 72; i++) i < 24 ? 5.0 : null,
      ],
      'freezing_level_height_meteofrance_arome_france_hd': [
        for (var i = 0; i < 72; i++) null,
      ],
      'temperature_2m_meteofrance_arpege_europe': [
        for (var i = 0; i < 72; i++) 2.0,
      ],
      'freezing_level_height_meteofrance_arpege_europe': [
        for (var i = 0; i < 72; i++) 1800,
      ],
      'precipitation_meteofrance_arome_france_hd': [
        for (var i = 0; i < 72; i++) i < 24 ? 0.5 : null,
      ],
      'showers_meteofrance_arome_france_hd': [
        for (var i = 0; i < 72; i++) i < 24 ? 0.2 : null,
      ],
      'precipitation_meteofrance_arpege_europe': [
        for (var i = 0; i < 72; i++) 3.0,
      ],
    },
    'daily': {
      'time': ['2026-12-17'],
      'sunrise_meteofrance_arome_france_hd': ['2026-12-17T08:12'],
      'sunrise_meteofrance_arpege_europe': ['2026-12-17T08:12'],
    },
  };
}

void main() {
  final t0 = DateTime(2026, 12, 17, 0);
  const chain = ['meteofrance_arome_france_hd', 'meteofrance_arpege_europe'];

  test('Pimotatique : pays et modèles, France par défaut', () {
    expect(modelCountries.map((c) => c.code), ['fr', 'ch', 'it', 'at', 'no']);
    final no = modelCountries.firstWhere((c) => c.code == 'no');
    expect(no.chain.first, 'metno_nordic');
    expect(modelById('pimo_fr').chain, contains('meteofrance_arpege_europe'));
    expect(modelById('pimo_fr').name, 'Pimotatique France');
    expect(selectedModel.value.id, 'pimo_fr');
    expect(modelMode.value, ModelMode.pimo);
    for (final c in modelCountries) {
      for (final id in c.chain) {
        expect(modelById(id).id, id, reason: 'modèle inconnu : $id');
      }
    }
    // Nouveaux modèles.
    for (final id in [
      'meteofrance_arpege_europe',
      'icon_eu',
      'ecmwf_aifs025_single',
      'metno_nordic',
    ]) {
      expect(weatherModels.map((m) => m.id), contains(id));
    }
  });

  test('Automatique : modèles cochés du plus précis au moins précis', () {
    enabledModelIds.value = {'ecmwf_ifs', 'meteoswiss_icon_ch1', 'icon_d2'};
    expect(autoModel.chain, [
      'meteoswiss_icon_ch1',
      'icon_d2',
      'ecmwf_ifs',
      'best_match',
    ]);
    enabledModelIds.value = {for (final m in weatherModels) m.id};
  });

  test('compilation : variable par variable, le plus précis d\'abord', () {
    final parts = splitModels(_twoModels(t0), chain);
    expect(parts.keys, chain);
    final hd = parsePointWeather(
      parts[chain[0]]!,
      modelById(chain[0]),
      now: t0,
    );
    final arp = parsePointWeather(
      parts[chain[1]]!,
      modelById(chain[1]),
      now: t0,
    );
    expect(hd.hours, hasLength(24));
    expect(arp.hours, hasLength(72));
    final w = mergeChain(modelById('pimo_fr'), [hd, arp]);
    expect(w.hours, hasLength(72));
    // 24 premières heures : AROME HD ; isotherme manquante prise dans ARPEGE.
    expect(w.hours[5].temperature, 5);
    expect(w.hours[5].freezingLevel, 1800);
    expect(w.hours[5].source, 'AROME HD');
    expect(w.hours[5].showers, closeTo(0.2, 1e-9));
    expect(w.hours[5].rainWater, closeTo(0.3, 1e-9));
    // Ensuite : ARPEGE.
    expect(w.hours[30].temperature, 2);
    expect(w.hours[30].source, 'ARPEGE');
    expect(w.hours[30].fromFallback, isTrue);
    expect(w.segments.map((s) => s.$2), ['AROME HD', 'ARPEGE']);
    expect(w.sunrises, isNotEmpty);
  });

  test('grille fixe : mêmes points après un petit déplacement', () {
    final a = gridLattice(const LatLng(45.80, 6.80), const LatLng(46.30, 7.50));
    final b = gridLattice(const LatLng(45.82, 6.83), const LatLng(46.32, 7.53));
    expect(a.dLat, b.dLat);
    expect(a.centers.length, lessThanOrEqualTo(11 * 9));
    final shared = a.centers.toSet().intersection(b.centers.toSet());
    expect(shared.length, greaterThan(a.centers.length * 0.7));
  });

  test('série multi-modèles : premier modèle qui donne la valeur', () {
    final s = pickSeries(
      {
        'x_a': [1, null, null],
        'x_b': [9, 2, null],
      },
      'x',
      ['a', 'b'],
    );
    expect(s[0], 1);
    expect(s[1], 2);
    expect(s[2].isNaN, isTrue);
  });

  test('quota : poids d\'un point', () {
    expect(omWeight(variables: 5, models: 1), 1);
    expect(omWeight(variables: 32, models: 4, days: 5), closeTo(12.8, 1e-9));
    expect(omWeight(variables: 15, models: 1, days: 28), closeTo(3.0, 1e-9));
  });

  group('mémoire tampon', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      omCacheReset();
    });

    test(
      'ne redemande que les points absents, jusqu\'au run suivant',
      () async {
        var now = DateTime(2026, 12, 17, 10);
        omNow = () => now;
        addTearDown(() => omNow = DateTime.now);
        var calls = 0;
        var points = 0;
        final client = MockClient((req) async {
          calls++;
          final lats = req.url.queryParameters['latitude']!.split(',');
          points += lats.length;
          final body = [
            for (final l in lats)
              {
                'latitude': double.parse(l),
                'hourly': {
                  'time': ['2026-12-17T10:00'],
                  'temperature_2m': [calls.toDouble()],
                },
              },
          ];
          return http.Response(
            jsonEncode(lats.length == 1 ? body.first : body),
            200,
          );
        });
        // Run du modèle disponible à 9 h.
        omSetRunForTest('icon_d2', DateTime(2026, 12, 17, 9), checked: now);
        const params = {'hourly': 'temperature_2m', 'forecast_days': '1'};
        const p1 = LatLng(46, 7), p2 = LatLng(46.1, 7.1);

        var r = await omFetch(
          points: [p1],
          params: params,
          models: ['icon_d2'],
          client: client,
        );
        expect(calls, 1);
        expect(omCallsToday.value, 1);
        // Même point + un nouveau : seul le nouveau est demandé.
        r = await omFetch(
          points: [p1, p2],
          params: params,
          models: ['icon_d2'],
          client: client,
        );
        expect(calls, 2);
        expect(points, 2);
        expect(r, hasLength(2));
        // Plus tard, toujours le même run : rien n'est demandé.
        now = DateTime(2026, 12, 17, 11, 30);
        omSetRunForTest('icon_d2', DateTime(2026, 12, 17, 9), checked: now);
        await omFetch(
          points: [p1, p2],
          params: params,
          models: ['icon_d2'],
          client: client,
        );
        expect(calls, 2);
        // Nouveau run disponible à 12 h : tout est redemandé, en une requête.
        now = DateTime(2026, 12, 17, 12, 30);
        omSetRunForTest('icon_d2', DateTime(2026, 12, 17, 12), checked: now);
        r = await omFetch(
          points: [p1, p2],
          params: params,
          models: ['icon_d2'],
          client: client,
        );
        expect(calls, 3);
        expect(points, 4);
        expect((r.first['hourly'] as Map)['temperature_2m'], [3.0]);
      },
    );

    test('modèle sans fichier meta : gardé 1 h', () async {
      var now = DateTime(2026, 12, 17, 10);
      omNow = () => now;
      addTearDown(() => omNow = DateTime.now);
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(
          jsonEncode({
            'hourly': {'time': []},
          }),
          200,
        );
      });
      Future<void> get() => omFetch(
        points: [const LatLng(46, 7)],
        params: const {'hourly': 'snow_depth'},
        models: ['best_match'],
        client: client,
      );
      await get();
      now = now.add(const Duration(minutes: 50));
      await get();
      expect(calls, 1);
      now = now.add(const Duration(minutes: 20));
      await get();
      expect(calls, 2);
    });

    test('quota à la minute : message d\'attente', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': true,
            'reason':
                'Minutely API request limit exceeded. '
                'Please try again in one minute.',
          }),
          429,
        ),
      );
      // La deuxième demande est refusée par Spot, avec le même message.
      for (var i = 0; i < 2; i++) {
        await expectLater(
          omFetch(
            points: [const LatLng(46, 7)],
            params: const {'hourly': 'snow_depth'},
            models: ['best_match'],
            client: client,
          ),
          throwsA(
            predicate(
              (e) =>
                  '$e' ==
                  'Quota autorisé à la minute dépassé. Veuillez patienter.',
            ),
          ),
        );
      }
    });

    test('quota atteint : plus de demandes, données gardées', () async {
      final now = DateTime(2026, 12, 17, 10);
      omNow = () => now;
      addTearDown(() => omNow = DateTime.now);
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        if (calls == 1) {
          return http.Response(
            jsonEncode({
              'hourly': {'time': []},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'error': true,
            'reason': 'Daily API request limit exceeded.',
          }),
          429,
        );
      });
      const params = {'hourly': 'snow_depth'};
      await omFetch(
        points: [const LatLng(46, 7)],
        params: params,
        models: ['best_match'],
        client: client,
      );
      await expectLater(
        omFetch(
          points: [const LatLng(47, 7)],
          params: params,
          models: ['best_match'],
          client: client,
        ),
        throwsA(isA<OmQuotaExceeded>()),
      );
      expect(calls, 2);
      // Bloqué : aucune nouvelle demande, mais le point déjà chargé reste.
      await expectLater(
        omFetch(
          points: [const LatLng(48, 7)],
          params: params,
          models: ['best_match'],
          client: client,
        ),
        throwsA(isA<OmQuotaExceeded>()),
      );
      expect(calls, 2);
      final r = await omFetch(
        points: [const LatLng(46, 7)],
        params: params,
        models: ['best_match'],
        client: client,
      );
      expect(r, hasLength(1));
    });
  });
}
