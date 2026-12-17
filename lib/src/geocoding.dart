import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'spot_brand.dart';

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

/// Barre de recherche des villes, dans le bandeau sous la carte : barre
/// noire, loupe soleil à gauche, champ cerclé de jaune → orange. Le lieu
/// choisi reste écrit dans le champ ; toucher le champ sélectionne tout son
/// texte, et la première lettre tapée remplace l'ancien lieu. Les résultats
/// s'affichent au-dessus de la barre.
class PlaceSearchBar extends StatefulWidget {
  const PlaceSearchBar({
    super.key,
    required this.place,
    required this.onSelected,
    this.height = 44,
  });

  /// Lieu affiché dans le champ (null : champ vide).
  final Place? place;
  final ValueChanged<Place> onSelected;
  final double height;

  @override
  State<PlaceSearchBar> createState() => _PlaceSearchBarState();
}

class _PlaceSearchBarState extends State<PlaceSearchBar> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.place?.name ?? '',
  );
  final FocusNode _focus = FocusNode();
  Timer? _debounce;
  List<Place> _results = const [];
  String? _error;
  bool _busy = false;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void didUpdateWidget(PlaceSearchBar old) {
    super.didUpdateWidget(old);
    if (old.place != widget.place && !_focus.hasFocus) _restore();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  /// Remet dans le champ le nom du lieu choisi (ou rien).
  void _restore() => _ctrl.text = widget.place?.name ?? '';

  void _selectAll() => _ctrl.selection = TextSelection(
    baseOffset: 0,
    extentOffset: _ctrl.text.length,
  );

  void _focusChanged() {
    if (_focus.hasFocus) {
      // Après le toucher, qui place lui-même le curseur.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focus.hasFocus) _selectAll();
      });
    } else {
      _debounce?.cancel();
      _seq++;
      setState(() {
        _results = const [];
        _error = null;
        _busy = false;
      });
      _restore();
    }
  }

  void _changed(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  Future<void> _search(String q) async {
    final seq = ++_seq;
    if (q.trim().length < 2) {
      setState(() {
        _results = const [];
        _error = null;
        _busy = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await searchPlaces(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = r;
        _error = r.isEmpty ? 'Aucun lieu trouvé.' : null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _error = 'Recherche impossible : vérifiez le réseau.');
    } finally {
      if (mounted && seq == _seq) setState(() => _busy = false);
    }
  }

  void _pick(Place p) {
    _ctrl.text = p.name;
    _focus.unfocus();
    widget.onSelected(p);
  }

  Future<void> _submitted(String q) async {
    _debounce?.cancel();
    if (_results.isEmpty) await _search(q);
    if (mounted && _results.isNotEmpty) _pick(_results.first);
  }

  Widget _resultList() {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      constraints: const BoxConstraints(maxHeight: 230),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: _error != null
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.white70),
              ),
            )
          : ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                for (final p in _results)
                  ListTile(
                    dense: true,
                    title: Text(
                      p.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      [
                        if (p.detail.isNotEmpty) p.detail,
                        if (p.elevation != null) '${p.elevation!.round()} m',
                      ].join(' · '),
                      style: const TextStyle(color: spotYellow),
                    ),
                    onTap: () => _pick(p),
                  ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final showList = _focus.hasFocus && (_results.isNotEmpty || _error != null);
    final field = Container(
      // Trait jaune → orange autour du champ noir.
      padding: const EdgeInsets.all(2),
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        gradient: LinearGradient(colors: [spotYellow, spotOrange]),
      ),
      child: Container(
        decoration: const ShapeDecoration(
          shape: StadiumBorder(),
          color: Colors.black,
        ),
        padding: EdgeInsets.symmetric(horizontal: h * 0.32),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                cursorColor: spotYellow,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: h * 0.34,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration.collapsed(
                  hintText: 'Chercher une ville',
                  hintStyle: TextStyle(
                    color: const Color(0xFF8A8A8A),
                    fontSize: h * 0.34,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onChanged: _changed,
                onSubmitted: _submitted,
                onTapOutside: (_) => _focus.unfocus(),
              ),
            ),
            if (_busy)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: spotYellow,
                ),
              ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showList) _resultList(),
        Container(
          height: h,
          padding: EdgeInsets.fromLTRB(h * 0.12, h * 0.1, h * 0.1, h * 0.1),
          decoration: const ShapeDecoration(
            shape: StadiumBorder(),
            color: Colors.black,
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => _focus.requestFocus(),
                child: SpotSearchIcon(size: h * 0.8),
              ),
              SizedBox(width: h * 0.08),
              Expanded(child: field),
            ],
          ),
        ),
      ],
    );
  }
}
