import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// Recherche de ville (ou de lieu habité) par son nom, via l'API de
/// géocodage d'Open-Meteo (gratuite, sans clé, comme la météo).
class Place {
  const Place({
    required this.name,
    required this.point,
    this.region,
    this.country,
    this.elevation,
  });
  final String name;
  final LatLng point;
  final String? region;
  final String? country;
  final double? elevation;

  /// « Région, pays » pour distinguer les homonymes.
  String get detail =>
      [?region, ?country].where((s) => s.isNotEmpty).join(', ');
}

/// Lieux de la réponse JSON de l'API de géocodage.
List<Place> parsePlaces(Map<String, dynamic> j) => [
  for (final r in (j['results'] as List?) ?? const [])
    if (r is Map &&
        r['name'] is String &&
        r['latitude'] is num &&
        r['longitude'] is num)
      Place(
        name: r['name'] as String,
        point: LatLng(
          (r['latitude'] as num).toDouble(),
          (r['longitude'] as num).toDouble(),
        ),
        region: r['admin1'] as String?,
        country: r['country'] as String?,
        elevation: (r['elevation'] as num?)?.toDouble(),
      ),
];

Future<List<Place>> searchPlaces(String query, {http.Client? client}) async {
  final q = query.trim();
  if (q.length < 2) return const [];
  final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
    'name': q,
    'count': '10',
    'language': 'fr',
    'format': 'json',
  });
  final c = client ?? http.Client();
  try {
    final res = await c.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Recherche indisponible (${res.statusCode})');
    }
    return parsePlaces(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    );
  } finally {
    if (client == null) c.close();
  }
}

/// Nom du lieu le plus proche (village, ville, lieu-dit ou sommet) d'après
/// OpenStreetMap (Nominatim), ou null.
String? parseReverse(Map<String, dynamic> j) {
  final a = (j['address'] as Map?) ?? const {};
  for (final k in const [
    'peak',
    'hamlet',
    'locality',
    'isolated_dwelling',
    'village',
    'town',
    'city',
    'municipality',
    'county',
  ]) {
    if (a[k] case final String v when v.isNotEmpty) {
      final city = a['village'] ?? a['town'] ?? a['city'];
      return city is String && city != v ? '$v ($city)' : v;
    }
  }
  final n = j['name'];
  return n is String && n.isNotEmpty ? n : null;
}

final _reverseCache = <String, String?>{};

Future<String?> reverseGeocode(LatLng p, {http.Client? client}) async {
  final key =
      '${p.latitude.toStringAsFixed(3)},${p.longitude.toStringAsFixed(3)}';
  if (_reverseCache.containsKey(key)) return _reverseCache[key];
  final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
    'format': 'jsonv2',
    'lat': p.latitude.toStringAsFixed(5),
    'lon': p.longitude.toStringAsFixed(5),
    'zoom': '14',
    'accept-language': 'fr',
  });
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(
          uri,
          headers: kIsWeb
              ? null
              : {'User-Agent': 'Spot (ch.francois.carto_meteo_gps)'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    final name = j is Map<String, dynamic> ? parseReverse(j) : null;
    return _reverseCache[key] = name;
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

/// Boîte de recherche : on tape un nom, on touche un résultat.
Future<Place?> showPlaceSearch(BuildContext context) =>
    showDialog<Place>(context: context, builder: (_) => const _PlaceSearch());

class _PlaceSearch extends StatefulWidget {
  const _PlaceSearch();

  @override
  State<_PlaceSearch> createState() => _PlaceSearchState();
}

class _PlaceSearchState extends State<_PlaceSearch> {
  Timer? _debounce;
  List<Place> _results = const [];
  String? _error;
  bool _busy = false;
  int _seq = 0;

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await searchPlaces(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = r;
        _error = r.isEmpty && q.trim().length >= 2
            ? 'Aucun lieu trouvé.'
            : null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _error = 'Recherche impossible : vérifiez le réseau.');
    } finally {
      if (mounted && seq == _seq) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Chercher une ville'),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Ex. Chamonix, Briançon, Zermatt',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _busy
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
              onChanged: _changed,
              onSubmitted: (q) {
                _debounce?.cancel();
                _search(q);
              },
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in _results)
                    ListTile(
                      leading: const Icon(Icons.location_city),
                      title: Text(p.name),
                      subtitle: Text(
                        [
                          if (p.detail.isNotEmpty) p.detail,
                          if (p.elevation != null) '${p.elevation!.round()} m',
                        ].join(' · '),
                      ),
                      onTap: () => Navigator.pop(context, p),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}
