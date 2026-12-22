import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Balises de vent en direct : mesures réelles, pas une prévision.
///
/// - winds.mobi réunit les réseaux (SLF, OpenWindMap / Pioupiou, FFVL, Holfuy,
///   MétéoSuisse, Windspots, METAR…) : une requête par zone affichée ;
/// - OpenWindMap en direct s'y ajoute, car winds.mobi ne suit plus les
///   Pioupiou qui ont été déplacés (environ un sur six dans les Alpes) ;
/// - SLF en direct seulement si winds.mobi est en panne (réponse lourde).
///
/// Conditions de winds.mobi : s'identifier (User-Agent), peu d'appels, et
/// aucune monétisation de l'application (ni vente, ni publicité).

const windStationsAttribution =
    'Balises : winds.mobi, © contributeurs OpenWindMap, SLF';
const _userAgent = 'Spot (ch.francois.carto_meteo_gps)';

/// Au-delà, la balise est grisée puis cachée : ce n'est plus du direct.
const windStationOld = Duration(hours: 1);
const windStationMaxAge = Duration(hours: 3);

class WindStation {
  WindStation({
    required this.id,
    required this.name,
    required this.network,
    required this.position,
    required this.time,
    required this.average,
    this.gust = double.nan,
    this.direction = double.nan,
    this.elevation = double.nan,
    this.temperature = double.nan,
    this.url,
  });

  /// Identifiant unique, réseau compris (« slf-WFJ1 »).
  final String id;
  final String name;
  final String network;
  final LatLng position;

  /// Heure de la mesure (UTC).
  final DateTime time;

  /// Vent moyen et rafale en km/h, direction d'où il vient en degrés.
  /// NaN si la balise ne le mesure pas.
  final double average;
  final double gust;
  final double direction;
  final double elevation;
  final double temperature;

  /// Page de la balise sur le site de son réseau.
  final String? url;

  Duration age(DateTime now) => now.difference(time);
}

double _n(dynamic v) => v is num ? v.toDouble() : double.nan;

LatLng? _pos(dynamic lat, dynamic lon) {
  if (lat is! num || lon is! num) return null;
  if (lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) return null;
  return LatLng(lat.toDouble(), lon.toDouble());
}

/// SLF : dernière mesure de vent de chaque station (vitesses en m/s).
List<WindStation> parseSlfWind(
  List<dynamic> stations,
  List<dynamic> measurements,
) {
  final last = <String, (DateTime, Map<dynamic, dynamic>)>{};
  for (final m in measurements) {
    if (m is! Map || m['VW_30MIN_MEAN'] is! num) continue;
    final code = m['station_code'];
    final t = DateTime.tryParse('${m['measure_date']}');
    if (code is! String || t == null) continue;
    final old = last[code];
    if (old == null || t.isAfter(old.$1)) last[code] = (t, m);
  }
  return [
    for (final s in stations)
      if (s is Map)
        if ((last[s['code']], _pos(s['lat'], s['lon'])) case (
          (final t, final m),
          final pos?,
        ))
          WindStation(
            id: 'slf-${s['code']}',
            name: '${s['label'] ?? s['code']}',
            network: 'SLF',
            position: pos,
            elevation: _n(s['elevation']),
            time: t.toUtc(),
            average: _n(m['VW_30MIN_MEAN']) * 3.6,
            gust: _n(m['VW_30MIN_MAX']) * 3.6,
            direction: _n(m['DW_30MIN_MEAN']),
            temperature: _n(m['TA_30MIN_MEAN']),
          ),
  ];
}

/// Pioupiou / OpenWindMap, « live-with-meta/all » (vitesses en km/h).
List<WindStation> parsePioupiou(dynamic json) {
  final data = json is Map ? json['data'] : null;
  final out = <WindStation>[];
  for (final d in data is List ? data : const []) {
    if (d is! Map) continue;
    final loc = d['location'], m = d['measurements'], meta = d['meta'];
    if (loc is! Map || m is! Map || m['wind_speed_avg'] is! num) continue;
    final pos = _pos(loc['latitude'], loc['longitude']);
    final t = DateTime.tryParse('${m['date']}');
    if (pos == null || t == null) continue;
    final name = meta is Map ? meta['name'] : null;
    out.add(
      WindStation(
        id: 'pioupiou-${d['id']}',
        name: name is String && name.isNotEmpty ? name : 'Pioupiou ${d['id']}',
        network: 'OpenWindMap',
        position: pos,
        time: t.toUtc(),
        average: _n(m['wind_speed_avg']),
        gust: _n(m['wind_speed_max']),
        direction: _n(m['wind_heading']),
        url: 'https://www.openwindmap.org/PP${d['id']}',
      ),
    );
  }
  return out;
}

/// winds.mobi, « stations/ » (vitesses en km/h, heure en secondes Unix).
List<WindStation> parseWindsMobi(dynamic json) {
  final out = <WindStation>[];
  for (final s in json is List ? json : const []) {
    if (s is! Map || s['status'] == 'red') continue;
    final id = s['_id'], last = s['last'], loc = s['loc'];
    final c = loc is Map ? loc['coordinates'] : null;
    if (id is! String || last is! Map || c is! List || c.length < 2) continue;
    final t = last['_id'];
    final pos = _pos(c[1], c[0]);
    if (t is! num || pos == null || last['w-avg'] is! num) continue;
    String? text(String k) {
      final v = s[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    final url = s['url'];
    final link = url is Map ? url['fr'] ?? url['default'] : null;
    out.add(
      WindStation(
        id: id,
        name: text('short') ?? text('name') ?? id,
        network: _networkName(id, text('pv-name')),
        position: pos,
        elevation: _n(s['alt']),
        time: DateTime.fromMillisecondsSinceEpoch(
          (t * 1000).round(),
          isUtc: true,
        ),
        average: _n(last['w-avg']),
        gust: _n(last['w-max']),
        direction: _n(last['w-dir']),
        temperature: _n(last['temp']),
        url: link is String ? link : null,
      ),
    );
  }
  return out;
}

String _networkName(String id, String? provider) =>
    switch (id.split('-').first) {
      'slf' => 'SLF',
      'pioupiou' => 'OpenWindMap',
      'ffvl' => 'FFVL',
      'holfuy' => 'Holfuy',
      'meteoswiss' => 'MétéoSuisse',
      'metar' => 'METAR (aéroport)',
      _ => provider ?? 'winds.mobi',
    };

/// Réunit plusieurs listes : une seule balise par identifiant, avec sa mesure
/// la plus récente. Écarte celles qui n'émettent plus.
List<WindStation> mergeWindStations(
  Iterable<List<WindStation>> lists,
  DateTime now,
) {
  final byId = <String, WindStation>{};
  for (final s in lists.expand((l) => l)) {
    if (s.age(now) > windStationMaxAge) continue;
    final old = byId[s.id];
    if (old == null) {
      byId[s.id] = s;
      continue;
    }
    // La plus récente, complétée par ce que seule l'autre connaît.
    final (a, b) = s.time.isAfter(old.time) ? (s, old) : (old, s);
    byId[s.id] = WindStation(
      id: a.id,
      name: a.name,
      network: a.network,
      position: a.position,
      time: a.time,
      average: a.average,
      gust: a.gust,
      direction: a.direction,
      elevation: a.elevation.isNaN ? b.elevation : a.elevation,
      temperature: a.temperature,
      url: a.url ?? b.url,
    );
  }
  return byId.values.toList();
}

/// Charge les balises et garde les réponses pour limiter les appels.
class WindStationsLoader {
  WindStationsLoader({http.Client? client, DateTime Function()? now})
    : _client = client ?? http.Client(),
      _now = now ?? DateTime.now;

  final http.Client _client;
  final DateTime Function() _now;

  static const _zoneTtl = Duration(minutes: 5);
  static const _networkTtl = Duration(minutes: 10);
  static const _limit = 500;

  LatLngBounds? _zone;
  DateTime? _zoneAt;
  List<WindStation> _zoneList = const [];
  final Map<String, (DateTime, List<WindStation>)> _networks = {};

  /// Balises de la zone et ses alentours. [force] : bouton Actualiser.
  /// Lève une exception seulement si aucun réseau ne répond.
  Future<List<WindStation>> load(
    LatLngBounds view, {
    bool force = false,
  }) async {
    Object? error;
    Future<List<WindStation>?> attempt(
      Future<List<WindStation>> Function() f,
    ) async {
      try {
        return await f();
      } catch (e) {
        error = e;
        return null;
      }
    }

    final r = await Future.wait([
      attempt(() => _windsMobi(view, force)),
      attempt(() => _network('pioupiou', force, _pioupiou)),
    ]);
    final slf = r[0] == null && slfWindAvailable
        ? await attempt(() => _network('slf', force, _slf))
        : null;
    final ok = [...r, slf].nonNulls.toList();
    if (ok.isEmpty) throw error!;
    return mergeWindStations(ok, _now());
  }

  Future<dynamic> _get(Uri uri) async {
    final res = await _client
        .get(uri, headers: kIsWeb ? null : {'User-Agent': _userAgent})
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw Exception('${uri.host} a répondu ${res.statusCode}');
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<List<WindStation>> _network(
    String id,
    bool force,
    Future<List<WindStation>> Function() fetch,
  ) async {
    final old = _networks[id];
    // Actualiser à la main ne redemande pas une réponse de moins d'une minute.
    final ttl = force ? const Duration(minutes: 1) : _networkTtl;
    if (old != null && _now().difference(old.$1) < ttl) return old.$2;
    try {
      final l = await fetch();
      _networks[id] = (_now(), l);
      return l;
    } catch (_) {
      if (old != null) return old.$2;
      rethrow;
    }
  }

  Future<List<WindStation>> _windsMobi(LatLngBounds v, bool force) async {
    final zone = _zone, at = _zoneAt;
    if (zone != null &&
        at != null &&
        _now().difference(at) <
            (force ? const Duration(minutes: 1) : _zoneTtl) &&
        zone.containsBounds(v) &&
        // Zone très large : le serveur n'en a donné qu'une sélection.
        (_zoneList.length < 250 || _area(v) > _area(zone) / 5)) {
      return _zoneList;
    }
    // Un peu plus large que l'écran : les petits déplacements ne coûtent rien.
    final dLat = (v.north - v.south) * 0.25, dLon = (v.east - v.west) * 0.25;
    final wide = LatLngBounds.unsafe(
      north: (v.north + dLat).clamp(-89.0, 89.0),
      south: (v.south - dLat).clamp(-89.0, 89.0),
      east: (v.east + dLon).clamp(-179.0, 179.0),
      west: (v.west - dLon).clamp(-179.0, 179.0),
    );
    final l = parseWindsMobi(
      await _get(
        Uri.https('winds.mobi', '/api/2.3/stations/', {
          'limit': '$_limit',
          'last-measure': '${windStationMaxAge.inSeconds}',
          'within-pt1-lat': wide.north.toStringAsFixed(3),
          'within-pt1-lon': wide.east.toStringAsFixed(3),
          'within-pt2-lat': wide.south.toStringAsFixed(3),
          'within-pt2-lon': wide.west.toStringAsFixed(3),
          'keys': const [
            'pv-name',
            'short',
            'name',
            'alt',
            'loc',
            'status',
            'url',
            'last._id',
            'last.w-dir',
            'last.w-avg',
            'last.w-max',
            'last.temp',
          ],
        }),
      ),
    );
    _zone = wide;
    _zoneAt = _now();
    return _zoneList = l;
  }

  static double _area(LatLngBounds b) =>
      (b.north - b.south) * (b.east - b.west);

  Future<List<WindStation>> _pioupiou() async {
    const path = '/v1/live-with-meta/all';
    try {
      return parsePioupiou(await _get(Uri.https('api.pioupiou.fr', path)));
    } catch (_) {
      // Ancienne adresse, appelée à disparaître : voici la nouvelle.
      return parsePioupiou(await _get(Uri.https('api.openwindmap.org', path)));
    }
  }

  Future<List<WindStation>> _slf() async {
    const base = 'https://measurement-api.slf.ch/public/api/imis';
    final r = await Future.wait([
      _get(Uri.parse('$base/stations')),
      _get(Uri.parse('$base/measurements')),
    ]);
    return parseSlfWind(r[0] as List, r[1] as List);
  }
}

/// L'API du SLF refuse les appels depuis un site (pas d'en-têtes CORS).
const slfWindAvailable = !kIsWeb;
