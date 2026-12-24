import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'skitour.dart';
import 'spot_server.dart';

/// Sorties récentes de ski de randonnée.
///
/// Source : API publique de Camptocamp, sans clé. Son point d'accès
/// /partner-outings rassemble les sorties de Camptocamp et celles de sites
/// partenaires (Skitour, Gipfelbuch, Bivouak, Gulliver, Skitourenportal,
/// On-ice), c'est-à-dire les sources de Metaskirando. S'il ne répond pas,
/// on se rabat sur /outings (Camptocamp seul).
///
/// Les textes restent la propriété de leurs auteurs (Camptocamp : CC BY-NC-ND) :
/// l'appli montre l'auteur, le site et un lien vers la sortie d'origine.

const outingsAttribution = 'Sorties : camptocamp.org et sites partenaires';
const _api = 'https://api.camptocamp.org';

/// Camptocamp demande un User-Agent propre à l'application.
const outingsUserAgent = 'Spot/2 (appli Android carto-meteo-gps)';

/// Clé de l'API Skitour (traces et détails), fournie au build par le secret du dépôt
/// SKITOUR_API_KEY (--dart-define=SKITOUR_KEY=...), jamais dans le code.
///
/// Jamais dans la version web : la clé y serait lisible par tous. Le
/// serveur Spot, s'il est installé, la garde de son côté (voir server/).
const skitourKey = kIsWeb ? '' : String.fromEnvironment('SKITOUR_KEY');

/// Accès partagé à l'API Skitour (le cache vit le temps de l'appli).
final skitourApi = SkitourApi(skitourKey, relay: Uri.parse(spotCloudApi));

/// Nombre de jours de sorties affichés (aujourd'hui compris).
const outingsDays = 7;

/// Au plus 3 pages de 100 sorties par zone affichée.
const _pageSize = 100;
const _maxPages = 3;

class Outing {
  Outing({
    required this.id,
    required this.source,
    required this.site,
    required this.title,
    required this.url,
    required this.date,
    required this.position,
    this.approximate = false,
    this.author,
    this.rating,
    this.elevationMax,
    this.heightDiffUp,
    this.region,
    this.conditions,
    this.orientations = const [],
    this.skitour,
  });

  /// Sortie Skitour lue directement sur son API : trace GPS et détails.
  factory Outing.fromSkitour(SkitourOuting s) => Outing(
    id: 'skitour:${s.id}',
    source: 'skitour',
    site: skitourSite,
    title: s.title,
    url: s.url,
    date: s.date,
    position: s.position!,
    author: s.author,
    rating: s.rating,
    elevationMax: s.elevationMax,
    heightDiffUp: s.heightDiffUp,
    region: s.massif,
    conditions: s.conditions,
    orientations: [if (s.orientation != null) s.orientation!],
    skitour: s,
  );

  Outing withSkitour(SkitourOuting s) => Outing(
    id: id,
    source: source,
    site: site,
    title: title,
    url: url,
    date: date,
    position: position,
    approximate: approximate,
    author: author ?? s.author,
    rating: rating ?? s.rating,
    elevationMax: elevationMax ?? s.elevationMax,
    heightDiffUp: heightDiffUp ?? s.heightDiffUp,
    region: region ?? s.massif,
    conditions: s.conditions ?? conditions,
    orientations: orientations,
    skitour: s,
  );

  /// Identifiant Skitour (sans préfixe) quand la sortie vient de skitour.fr.
  String? get skitourId {
    if (source != 'skitour') return null;
    final i = id.lastIndexOf(':');
    final n = i < 0 ? id : id.substring(i + 1);
    return int.tryParse(n) == null ? null : n;
  }

  final String id;

  /// Identifiant de la source (c2c, skitour, gipfelbuch…).
  final String source;

  /// Nom du site à créditer (camptocamp.org, skitour.fr…).
  final String site;
  final String title;
  final String url;
  final DateTime date;
  final LatLng position;

  /// Vrai quand la position est le centre d'une zone, pas un sommet ni un
  /// départ : le point est alors seulement indicatif.
  final bool approximate;
  final String? author;
  final String? rating;
  final int? elevationMax;
  final int? heightDiffUp;
  final String? region;
  final String? conditions;
  final List<String> orientations;
  final SkitourOuting? skitour;
}

/// Mercator sphérique (EPSG:3857, unité de Camptocamp) ↔ degrés.
const _r = 6378137.0;

LatLng mercatorToLatLng(double x, double y) => LatLng(
  (2 * math.atan(math.exp(y / _r)) - math.pi / 2) * 180 / math.pi,
  x / _r * 180 / math.pi,
);

(double, double) latLngToMercator(LatLng p) {
  final lat = p.latitude.clamp(-85.0, 85.0) * math.pi / 180;
  return (
    _r * p.longitude * math.pi / 180,
    _r * math.log(math.tan(math.pi / 4 + lat / 2)),
  );
}

/// Position d'un document Camptocamp (GeoJSON en Mercator).
LatLng? mercatorPoint(dynamic geometry) {
  if (geometry is! Map) return null;
  var g = geometry['geom'];
  if (g is String) {
    try {
      g = jsonDecode(g);
    } on FormatException {
      return null;
    }
  }
  if (g is! Map || g['type'] != 'Point') return null;
  final c = g['coordinates'];
  if (c is! List || c.length < 2 || c[0] is! num || c[1] is! num) return null;
  return mercatorToLatLng((c[0] as num).toDouble(), (c[1] as num).toDouble());
}

int? _int(dynamic v) => v is num ? v.round() : null;
String? _str(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

String _c2cUrl(dynamic id, String? lang) =>
    'https://www.camptocamp.org/outings/$id${lang == null ? '' : '/$lang'}';

/// Une sortie de /partner-outings (null si sans position ou hors ski).
Outing? parsePartnerOuting(Map j) {
  final acts = j['activities'];
  if (acts is! List || !acts.contains('skitouring')) return null;
  final pos = mercatorPoint(j['geometry']);
  final date = DateTime.tryParse('${j['date_end'] ?? j['date']}');
  final id = _str(j['id']);
  if (pos == null || date == null || id == null) return null;
  final source = _str(j['source']) ?? 'c2c';
  final lang = _str(j['lang']);
  final url =
      _str(j['url']) ??
      (source == 'c2c' && j['document_id'] != null
          ? _c2cUrl(j['document_id'], lang)
          : null);
  if (url == null) return null;
  final credit = j['credit'];
  final rating = j['rating'];
  String? grade;
  if (rating is Map) {
    final min = _str(rating['ski_rating_min']);
    final max = _str(rating['ski_rating_max']);
    grade = min != null && max != null && min != max
        ? '$min à $max'
        : (max ?? min ?? _str(rating['raw']));
  }
  final author = j['author'];
  final geo = j['geometry'];
  return Outing(
    id: id,
    source: source,
    site: credit is Map ? _str(credit['site']) ?? source : source,
    title: _str(j['title']) ?? 'Sortie',
    url: url,
    date: date,
    position: pos,
    approximate: geo is Map && geo['quality'] == 'area_centroid',
    author: author is Map ? _str(author['name']) : null,
    rating: grade,
    elevationMax: _int(j['elevation_max']),
    heightDiffUp: _int(j['height_diff_up']),
    region: _str(j['region']) ?? _areaRange(j['areas']),
    conditions: _str(j['conditions']),
    orientations: [
      for (final o in (j['orientations'] as List? ?? const []))
        if (o is String) o,
    ],
  );
}

String? _areaRange(dynamic areas) {
  if (areas is! List) return null;
  for (final a in areas) {
    if (a is Map && a['area_type'] == 'range') return _str(a['title']);
  }
  return null;
}

/// Une sortie de /outings (Camptocamp seul, secours).
Outing? parseC2cOuting(Map j) {
  final pos = mercatorPoint(j['geometry']);
  final date = DateTime.tryParse('${j['date_end'] ?? j['date_start']}');
  final id = j['document_id'];
  if (pos == null || date == null || id == null) return null;
  final locales = j['locales'];
  final loc = locales is List && locales.isNotEmpty && locales.first is Map
      ? locales.first as Map
      : const {};
  final lang = _str(loc['lang']);
  final author = j['author'];
  return Outing(
    id: 'c2c:$id',
    source: 'c2c',
    site: 'camptocamp.org',
    title: _str(loc['title']) ?? 'Sortie',
    url: _c2cUrl(id, lang),
    date: date,
    position: pos,
    author: author is Map ? _str(author['name']) : null,
    rating: _str(j['ski_rating']) ?? _str(j['labande_global_rating']),
    elevationMax: _int(j['elevation_max']),
    heightDiffUp: _int(j['height_diff_up']),
    region: _areaRange(j['areas']),
  );
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Paramètres communs : ski de rando, zone visible, derniers jours.
Map<String, String> outingsQuery({
  required LatLng southWest,
  required LatLng northEast,
  required DateTime today,
  int days = outingsDays,
}) {
  final (x1, y1) = latLngToMercator(southWest);
  final (x2, y2) = latLngToMercator(northEast);
  final from = today.subtract(Duration(days: days - 1));
  return {
    'act': 'skitouring',
    'bbox': [x1, y1, x2, y2].map((v) => v.round()).join(','),
    'date': '${_day(from)},${_day(today)}',
  };
}

class OutingsResult {
  OutingsResult(
    this.outings, {
    required this.total,
    required this.partners,
    this.skitourError,
  });
  final List<Outing> outings;

  /// Nombre de sorties dans la zone (peut dépasser celles chargées).
  final int total;

  /// Faux quand seul Camptocamp a répondu (point d'accès de secours).
  final bool partners;

  /// Erreur du flux Skitour (les sorties Camptocamp restent affichées).
  final String? skitourError;
}

/// Ajoute les traces et détails Skitour aux sorties [base], et les sorties
/// Skitour de la zone que Camptocamp n'a pas relayées.
List<Outing> mergeSkitour(
  List<Outing> base,
  List<SkitourOuting> feed, {
  required LatLng southWest,
  required LatLng northEast,
}) {
  final byId = {for (final s in feed) s.id: s};
  final used = <String>{};
  final out = <Outing>[];
  for (final o in base) {
    final s = byId[o.skitourId];
    if (s != null) used.add(s.id);
    out.add(s == null ? o : o.withSkitour(s));
  }
  bool inside(LatLng p) =>
      p.latitude >= southWest.latitude &&
      p.latitude <= northEast.latitude &&
      p.longitude >= southWest.longitude &&
      p.longitude <= northEast.longitude;
  for (final s in feed) {
    final p = s.position;
    if (p == null || used.contains(s.id)) continue;
    if (inside(p) || s.track.any(inside)) out.add(Outing.fromSkitour(s));
  }
  out.sort((a, b) => b.date.compareTo(a.date));
  return out;
}

/// Sorties de ski de rando des derniers jours dans la zone, plus récentes
/// d'abord.
Future<OutingsResult> fetchOutings({
  required LatLng southWest,
  required LatLng northEast,
  http.Client? client,
  DateTime? today,
  SkitourApi? skitour,
}) async {
  final c = client ?? http.Client();
  final q = outingsQuery(
    southWest: southWest,
    northEast: northEast,
    today: today ?? DateTime.now(),
  );
  Future<Map> get(String path, Map<String, String> params) async {
    // Version web : via le serveur Spot (Camptocamp refuse les sites tiers).
    final viaServer = serverHas('outings');
    final res = await c
        .get(
          viaServer
              ? serverUri('c2c', {'path': path, ...params})
              : Uri.parse('$_api$path').replace(queryParameters: params),
          headers: viaServer ? null : {'User-Agent': outingsUserAgent},
        )
        .timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) {
      throw Exception('Camptocamp a répondu ${res.statusCode}');
    }
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is! Map) throw Exception('Réponse de Camptocamp illisible');
    return j;
  }

  Future<OutingsResult> load(
    String path,
    String listKey,
    Outing? Function(Map) parse,
    bool partners,
  ) async {
    final out = <Outing>[];
    final seen = <String>{};
    var total = 0;
    for (var page = 0; page < _maxPages; page++) {
      final j = await get(path, {
        ...q,
        'limit': '$_pageSize',
        'offset': '${page * _pageSize}',
      });
      total = _int(j['total']) ?? total;
      final items = j[listKey];
      if (items is! List) break;
      for (final it in items.whereType<Map>()) {
        final o = parse(it);
        if (o != null && seen.add(o.id)) out.add(o);
      }
      if (items.length < _pageSize || (page + 1) * _pageSize >= total) break;
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return OutingsResult(out, total: total, partners: partners);
  }

  final feed = skitour != null && skitour.enabled
      ? skitour
            .recent(days: outingsDays + 1)
            .then<Object>((l) => l, onError: (e) => e)
      : null;
  OutingsResult r;
  try {
    r = await load('/partner-outings', 'items', parsePartnerOuting, true);
  } catch (_) {
    r = await load('/outings', 'documents', parseC2cOuting, false);
  }
  if (feed == null) return r;
  final f = await feed;
  if (f is! List<SkitourOuting>) {
    return OutingsResult(
      r.outings,
      total: r.total,
      partners: r.partners,
      skitourError: '$f',
    );
  }
  final from = (today ?? DateTime.now()).subtract(
    const Duration(days: outingsDays - 1),
  );
  final start = DateTime(from.year, from.month, from.day);
  final merged = mergeSkitour(
    r.outings,
    [
      for (final s in f)
        if (!s.date.isBefore(start)) s,
    ],
    southWest: southWest,
    northEast: northEast,
  );
  return OutingsResult(
    merged,
    total: r.total + merged.length - r.outings.length,
    partners: r.partners,
  );
}
