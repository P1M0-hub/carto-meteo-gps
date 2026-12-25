import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'favorites.dart';
import 'places_offline.dart';

/// Recherche de lieu par son nom : d'abord dans la base embarquée
/// (hors ligne, voir places_offline.dart), puis, s'il y a du réseau, via
/// l'API de géocodage d'Open-Meteo (gratuite, sans clé, comme la météo).
/// Couleurs de la barre de recherche (proposition C « Ciel ») : bleu ciel,
/// pour que l'étoile ambre des favoris ressorte.
const searchSky = Color(0xFF8FD3FF);
const searchBlue = Color(0xFF1E88E5);

class Place {
  const Place({
    required this.name,
    required this.point,
    this.region,
    this.country,
    this.elevation,
    this.summit = false,
  });
  final String name;
  final LatLng point;
  final String? region;
  final String? country;
  final double? elevation;

  /// Sommet de la liste de Camptocamp.
  final bool summit;

  factory Place.offline(OfflinePlace p) => Place(
    name: p.name,
    point: p.point,
    region: p.region,
    country: p.country,
    elevation: p.elevation,
    summit: p.summit,
  );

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

/// Résultats hors ligne d'abord, puis ceux d'Open-Meteo qui n'y sont pas
/// déjà (même nom à moins de 3 km).
List<Place> mergePlaces(
  List<Place> offline,
  List<Place> online, {
  int limit = 12,
}) {
  const d = Distance();
  final out = [...offline];
  for (final p in online) {
    if (out.length >= limit) break;
    final key = foldName(p.name);
    final dup = out.any(
      (o) =>
          foldName(o.name) == key &&
          d.as(LengthUnit.Kilometer, o.point, p.point) < 3,
    );
    if (!dup) out.add(p);
  }
  return out;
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
    this.near,
  });

  /// Lieu affiché dans le champ (null : champ vide).
  final Place? place;
  final ValueChanged<Place> onSelected;
  final double height;

  /// Centre de la carte : à nom égal, les lieux proches passent devant.
  final LatLng Function()? near;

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

  final _link = LayerLink();
  final _portal = OverlayPortalController();

  /// Barre fermée par la croix : il ne reste que la loupe pour la rouvrir.
  bool _closed = false;

  /// Liste des favoris ouverte par l'étoile de la barre.
  bool _favs = false;
  final _favGroup = Object();

  void _toggleFavs() {
    _focus.unfocus();
    setState(() => _favs = !_favs);
  }

  void _close() {
    _focus.unfocus();
    setState(() {
      _closed = true;
      _favs = false;
    });
  }

  void _open() {
    _portal.show();
    setState(() => _closed = false);
    _focus.requestFocus();
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
    // Fenêtre des résultats toujours montée ; vide tant qu'il n'y a rien.
    _portal.show();
    // Base des lieux chargée d'avance, en tâche de fond, pour une première
    // recherche rapide. Sur le web, pas de tâche de fond : on attend que
    // l'utilisateur touche le champ pour ne pas figer la carte à l'ouverture.
    if (!kIsWeb) loadOfflinePlaces().ignore();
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
      if (_favs) setState(() => _favs = false);
      loadOfflinePlaces().ignore();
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
    // 1) Base embarquée : immédiat, même sans réseau.
    var offline = const <Place>[];
    try {
      final all = await loadOfflinePlaces();
      offline = [
        for (final p in searchOffline(all, q, near: widget.near?.call()))
          Place.offline(p),
      ];
    } catch (_) {
      // Base absente ou illisible : on passe à la recherche en ligne.
    }
    if (!mounted || seq != _seq) return;
    if (offline.isNotEmpty) setState(() => _results = offline);
    // 2) Open-Meteo, en complément (autres pays, noms étrangers…).
    try {
      final online = await searchPlaces(q);
      if (!mounted || seq != _seq) return;
      final all = mergePlaces(offline, online);
      setState(() {
        _results = all;
        _error = all.isEmpty ? 'Aucun lieu trouvé.' : null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = offline;
        _error = offline.isEmpty
            ? 'Aucun lieu trouvé hors ligne, et la recherche en ligne '
                  'est impossible : vérifiez le réseau.'
            : null;
      });
    } finally {
      if (mounted && seq == _seq) setState(() => _busy = false);
    }
  }

  void _pick(Place p) {
    if (_favs) setState(() => _favs = false);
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
    return Material(
      color: Colors.black,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: searchSky, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 300),
        child: _favs
            ? _favoriteList()
            : _error != null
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
                      title: Row(
                        children: [
                          if (p.summit)
                            const Padding(
                              padding: EdgeInsets.only(right: 6),
                              child: Icon(
                                Icons.landscape_rounded,
                                size: 18,
                                color: searchSky,
                                semanticLabel: 'Sommet',
                              ),
                            ),
                          Flexible(
                            child: Text(
                              p.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        [
                          if (p.detail.isNotEmpty) p.detail,
                          if (p.elevation != null) '${p.elevation!.round()} m',
                        ].join(' · '),
                        style: const TextStyle(color: searchSky),
                      ),
                      trailing: FavoriteStar(place: p),
                      onTap: () => _pick(p),
                    ),
                  if (_results.any((p) => p.summit))
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 2, 16, 6),
                      child: Text(
                        summitsAttribution,
                        style: TextStyle(color: Colors.white54, fontSize: 10),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  /// Lieux favoris, les derniers ajoutés en tête ; l'étoile pleine les
  /// retire.
  Widget _favoriteList() => ValueListenableBuilder<List<Place>>(
    valueListenable: favorites,
    builder: (_, favs, _) => favs.isEmpty
        ? const Padding(
            padding: EdgeInsets.all(14),
            child: Text(
              'Aucun lieu favori. Touchez l\'étoile à côté d\'un lieu '
              'trouvé, ou celle du météogramme, pour le mémoriser.',
              style: TextStyle(color: Colors.white70),
            ),
          )
        : ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 2),
                child: Text(
                  'Lieux favoris',
                  style: TextStyle(
                    color: favoriteColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              for (final p in favs)
                ListTile(
                  dense: true,
                  title: Text(
                    p.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: p.detail.isEmpty && p.elevation == null
                      ? null
                      : Text(
                          [
                            if (p.detail.isNotEmpty) p.detail,
                            if (p.elevation != null)
                              '${p.elevation!.round()} m',
                          ].join(' · '),
                          style: const TextStyle(color: searchSky),
                        ),
                  trailing: FavoriteStar(place: p),
                  onTap: () => _pick(p),
                ),
            ],
          ),
  );

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    if (_closed) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Tooltip(
          message: 'Chercher un lieu',
          child: GestureDetector(
            onTap: _open,
            child: Container(
              width: h,
              height: h,
              padding: EdgeInsets.all(h * 0.1),
              decoration: const ShapeDecoration(
                shape: CircleBorder(),
                color: Colors.black,
              ),
              child: Icon(
                Icons.search_rounded,
                size: h * 0.62,
                color: searchSky,
              ),
            ),
          ),
        ),
      );
    }
    final showList =
        _favs || (_focus.hasFocus && (_results.isNotEmpty || _error != null));
    final field = Container(
      // Trait jaune → orange autour du champ noir.
      padding: const EdgeInsets.all(2),
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        gradient: LinearGradient(colors: [searchSky, searchBlue]),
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
            // Loupe dans le champ.
            Padding(
              padding: EdgeInsets.only(right: h * 0.14),
              child: Icon(
                Icons.search_rounded,
                size: h * 0.46,
                color: searchSky,
              ),
            ),
            Expanded(
              child: TextField(
                controller: _ctrl,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                cursorColor: searchSky,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: h * 0.34,
                  fontWeight: FontWeight.w600,
                ),
                decoration: InputDecoration.collapsed(
                  hintText: 'Chercher un lieu',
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
                  color: searchSky,
                ),
              ),
            // Croix : ferme la barre (la loupe seule reste affichée).
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _close,
              child: Tooltip(
                message: 'Fermer la recherche',
                child: Padding(
                  padding: EdgeInsets.only(left: h * 0.15),
                  child: Icon(
                    Icons.close,
                    size: h * 0.42,
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final bar = Container(
      height: h,
      padding: EdgeInsets.fromLTRB(h * 0.12, h * 0.1, h * 0.1, h * 0.1),
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        color: Colors.black,
      ),
      child: Row(
        children: [
          // Étoile : ouvre ou ferme la liste des lieux favoris.
          TapRegion(
            groupId: _favGroup,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleFavs,
              child: Tooltip(
                message: 'Lieux favoris',
                child: SizedBox.square(
                  dimension: h * 0.8,
                  child: Icon(
                    _favs ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: h * 0.66,
                    color: favoriteColor,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: h * 0.08),
          Expanded(child: field),
        ],
      ),
    );
    // Les lieux trouvés s'affichent dans une fenêtre flottante au-dessus de
    // la barre, par-dessus la carte. Elle compte comme une partie du champ :
    // la toucher ne ferme pas le clavier, et le lieu touché est choisi.
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) {
          if (!showList) return const SizedBox.shrink();
          final w = math.min(MediaQuery.sizeOf(context).width - 20, 440.0);
          return CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.topLeft,
            followerAnchor: Alignment.bottomLeft,
            offset: const Offset(0, -8),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: SizedBox(
                width: w,
                // Toucher ailleurs ferme la liste des favoris.
                child: TapRegion(
                  groupId: _favGroup,
                  onTapOutside: (_) {
                    if (_favs) setState(() => _favs = false);
                  },
                  child: TextFieldTapRegion(child: _resultList()),
                ),
              ),
            ),
          );
        },
        child: bar,
      ),
    );
  }
}
