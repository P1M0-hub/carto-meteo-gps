import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'kept_files.dart';
import 'outings.dart';
import 'spot_server.dart';

/// Refuges, cabanes, abris, bivouacs et gîtes.
///
/// Deux sources publiques, sans clé, réunies sans doublon :
/// - refuges.info (CC BY-SA 2.0) : surtout la France, cabanes non gardées,
///   eau, poêle, latrines, points d'eau, cabanes fermées ou détruites ;
/// - points de passage de Camptocamp (CC BY-SA 3.0) : aussi la Suisse,
///   l'Italie et l'Autriche, avec les téléphones et l'accès hors gardiennage.
/// Les fiches complètes sont lues quand on touche un refuge.

const hutsAttribution = 'Refuges : refuges.info, camptocamp.org (CC BY-SA)';
const _api = 'https://api.camptocamp.org';
const _riApi = 'https://www.refuges.info/api';

/// Nombre maximal de points demandés à refuges.info par vue.
const _riMax = 500;

/// Camptocamp donne au plus 100 points par page.
const _pageSize = 100;
const _maxPages = 5;

/// Camptocamp refuse les sites web : il faut alors le serveur Spot.
/// refuges.info les accepte, donc la couche existe partout.
bool get _c2cAvailable => !kIsWeb || serverHas('huts');

enum HutKind {
  warden('Refuge gardé'),
  free('Cabane non gardée'),
  hut('Refuge (gardiennage non précisé)'),
  shelter('Abri'),
  bivouac('Emplacement de bivouac'),
  gite('Gîte'),
  water('Point d\'eau');

  const HutKind(this.label);
  final String label;
}

class Hut {
  const Hut({
    this.c2cId,
    this.riId,
    this.riUrl,
    required this.name,
    required this.kind,
    required this.position,
    this.elevation,
    this.region,
    this.closed,
  });

  /// Identifiants chez Camptocamp et refuges.info (au moins un des deux).
  final int? c2cId;
  final int? riId;
  final String? riUrl;
  final String name;
  final HutKind kind;
  final LatLng position;
  final int? elevation;

  /// Massif.
  final String? region;

  /// « Fermé », « Détruit »… ; nul si utilisable ou inconnu.
  final String? closed;

  Map<String, dynamic> toJson() => {
    'c2c': c2cId,
    'ri': riId,
    'url': riUrl,
    'name': name,
    'kind': kind.name,
    'lat': position.latitude,
    'lon': position.longitude,
    'ele': elevation,
    'region': region,
    'closed': closed,
  };

  static Hut fromJson(Map<String, dynamic> j) => Hut(
    c2cId: j['c2c'] as int?,
    riId: j['ri'] as int?,
    riUrl: j['url'] as String?,
    name: '${j['name']}',
    kind: HutKind.values.byName('${j['kind']}'),
    position: LatLng(
      (j['lat'] as num).toDouble(),
      (j['lon'] as num).toDouble(),
    ),
    elevation: j['ele'] as int?,
    region: j['region'] as String?,
    closed: j['closed'] as String?,
  );

  String? get c2cUrl =>
      c2cId == null ? null : 'https://www.camptocamp.org/waypoints/$c2cId';

  /// Même refuge dans les deux sources : refuges.info, complété.
  Hut merge(Hut c2c) => Hut(
    c2cId: c2c.c2cId,
    riId: riId,
    riUrl: riUrl,
    name: name,
    kind: kind,
    position: position,
    elevation: elevation ?? c2c.elevation,
    region: region ?? c2c.region,
    closed: closed,
  );
}

/// Détails d'un refuge. Une valeur nulle n'est pas renseignée.
class HutDetails {
  const HutDetails({
    this.capacity,
    this.capacityStaffed,
    this.access,
    this.mattress,
    this.blankets,
    this.gas,
    this.heating,
    this.phones = const [],
    this.website,
    this.period,
    this.description,
    this.route,
    this.gear = const [],
    this.contact,
    this.partial = false,
  });

  /// Places hors gardiennage, et pendant le gardiennage.
  final int? capacity;
  final int? capacityStaffed;

  /// Accès hors gardiennage, en clair.
  final String? access;

  /// Équipement hors gardiennage.
  final bool? mattress;
  final bool? blankets;
  final bool? gas;
  final bool? heating;
  final List<String> phones;
  final String? website;
  final String? period;
  final String? description;
  final String? route;

  /// Équipement selon refuges.info : (nom, présent).
  final List<(String, bool)> gear;

  /// Propriétaire, gardien, à qui s'adresser (refuges.info).
  final String? contact;

  /// Vrai si l'une des deux sources n'a pas répondu.
  final bool partial;

  /// [this] vient de refuges.info, [c2c] de Camptocamp.
  HutDetails merge(HutDetails c2c) => HutDetails(
    capacity: capacity ?? c2c.capacity,
    capacityStaffed: capacityStaffed ?? c2c.capacityStaffed,
    access: c2c.access,
    mattress: c2c.mattress,
    blankets: c2c.blankets,
    gas: c2c.gas,
    heating: c2c.heating,
    phones: c2c.phones,
    website: c2c.website,
    period: c2c.period,
    description: description ?? c2c.description,
    route: route ?? c2c.route,
    gear: gear,
    contact: contact,
  );

  HutDetails asPartial() => HutDetails(
    capacity: capacity,
    capacityStaffed: capacityStaffed,
    access: access,
    mattress: mattress,
    blankets: blankets,
    gas: gas,
    heating: heating,
    phones: phones,
    website: website,
    period: period,
    description: description,
    route: route,
    gear: gear,
    contact: contact,
    partial: true,
  );
}

String? _str(dynamic v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
bool? _bool(dynamic v) => v is bool ? v : null;

/// Zéro place veut dire « aucune » ou « pas renseigné » : on ne l'affiche pas.
int? _places(dynamic v) => v is num && v > 0 ? v.round() : null;

/// Texte dans la langue la plus utile : français, anglais, sinon la première.
Map _locale(dynamic locales) {
  if (locales is! List) return const {};
  final l = locales.whereType<Map>().toList();
  for (final lang in const ['fr', 'en']) {
    for (final m in l) {
      if (m['lang'] == lang) return m;
    }
  }
  return l.isEmpty ? const {} : l.first;
}

HutKind _kind(Map j) => switch (j['waypoint_type']) {
  'shelter' => HutKind.shelter,
  'bivouac' => HutKind.bivouac,
  'gite' => HutKind.gite,
  _ => switch (j['hut_category']) {
    'wardened' => HutKind.warden,
    'no_warden' => HutKind.free,
    _ => HutKind.hut,
  },
};

Hut? parseHut(Map j) {
  final id = j['document_id'];
  final pos = mercatorPoint(j['geometry']);
  final name = _str(_locale(j['locales'])['title']);
  if (id is! int || pos == null || name == null) return null;
  String? region;
  for (final a in (j['areas'] as List? ?? const []).whereType<Map>()) {
    if (a['area_type'] == 'range') {
      region = _str(_locale(a['locales'])['title']);
      break;
    }
  }
  final alt = j['elevation'];
  return Hut(
    c2cId: id,
    name: name,
    kind: _kind(j),
    position: pos,
    elevation: alt is num ? alt.round() : null,
    region: region,
  );
}

/// Un point de refuges.info (null pour les types sans intérêt ici).
Hut? parseRefugesInfo(Map j) {
  final p = j['properties'];
  final c = (j['geometry'] as Map?)?['coordinates'];
  if (p is! Map || c is! List || c.length < 2) return null;
  if (c[0] is! num || c[1] is! num) return null;
  final id = p['id'];
  final name = _str(p['nom']);
  final kind = switch ((p['type'] as Map?)?['id']) {
    7 => HutKind.free,
    9 => HutKind.gite,
    10 => HutKind.warden,
    23 => HutKind.water,
    29 => HutKind.shelter,
    _ => null,
  };
  if (id is! int || name == null || kind == null) return null;
  final etat = p['etat'] as Map?;
  final closed = switch (etat?['id']) {
    'fermeture' => _str(etat?['valeur']) ?? 'Fermé',
    'detruit' => _str(etat?['valeur']) ?? 'Détruit',
    _ => null,
  };
  final alt = (p['coord'] as Map?)?['alt'];
  return Hut(
    riId: id,
    riUrl: _str(p['lien']),
    name: '${name[0].toUpperCase()}${name.substring(1)}',
    kind: kind,
    position: LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
    elevation: alt is num && alt > 0 ? alt.round() : null,
    closed: closed,
  );
}

/// Fiche complète d'un point de refuges.info.
HutDetails parseRefugesInfoDetails(Map j) {
  final p = j['properties'] as Map? ?? const {};
  final info = p['info_comp'] as Map? ?? const {};
  final warden = (p['type'] as Map?)?['id'] == 10;
  final places = _places((p['places'] as Map?)?['valeur']);
  String? text(String key) => cleanC2cText(_str((p[key] as Map?)?['valeur']));
  final cle = (p['etat'] as Map?)?['id'] == 'cle_a_recuperer';
  return HutDetails(
    capacity: warden ? null : places,
    capacityStaffed: warden ? places : null,
    gear: [
      if (cle) ('Ouverture sur contact préalable', true),
      for (final (key, label) in const [
        ('eau', 'eau'),
        ('poele', 'poêle'),
        ('cheminee', 'cheminée'),
        ('bois', 'forêt à moins de 100 m'),
        ('couvertures', 'couvertures'),
        ('latrines', 'latrines'),
      ])
        if (_yesNo((info[key] as Map?)?['valeur']) case final v?) (label, v),
      if (_yesNo((info['manque_un_mur'] as Map?)?['valeur']) == true)
        ('il manque un mur', true),
    ],
    description: text('remarque'),
    route: text('acces'),
    contact: text('proprio'),
  );
}

bool? _yesNo(dynamic v) {
  final t = '$v'.toLowerCase();
  if (t.startsWith('oui') || t == '1' || t == 'true') return true;
  if (t.startsWith('non') || t == '0' || t == 'false') return false;
  return null;
}

const _commonWords = {
  'refuge',
  'cabane',
  'cabanes',
  'abri',
  'chalet',
  'gite',
  'bivouac',
  'rifugio',
  'hutte',
  'hut',
  'bivacco',
  'baraque',
  'maison',
  'ancien',
  'de',
  'du',
  'des',
  'la',
  'le',
  'les',
  'del',
  'della',
  'et',
  'lac',
  'col',
};

/// Mots propres au nom, sans accents ni « refuge », « de », « la »…
Set<String> _nameWords(String name) {
  const from = 'àâäéèêëîïôöùûüç', to = 'aaaeeeeiioouuuc';
  var n = name.toLowerCase();
  for (var i = 0; i < from.length; i++) {
    n = n.replaceAll(from[i], to[i]);
  }
  return {
    for (final w in n.split(RegExp(r'[^a-z0-9]+')))
      if (w.length > 1 && !_commonWords.contains(w)) w,
  };
}

/// Réunit les deux listes : même refuge à moins de 25 m (60 m si l'un n'a
/// pas de nom propre), ou à moins de 500 m avec un mot du nom en commun.
List<Hut> mergeHuts(List<Hut> ri, List<Hut> c2c) {
  const dist = Distance();
  final pairs = <(double, int, int)>[];
  final riWords = [for (final h in ri) _nameWords(h.name)];
  for (var j = 0; j < c2c.length; j++) {
    final b = c2c[j];
    final words = _nameWords(b.name);
    for (var i = 0; i < ri.length; i++) {
      final a = ri[i];
      if (a.kind == HutKind.water) continue;
      // Écart grossier d'abord : la distance exacte est plus lente.
      if ((a.position.latitude - b.position.latitude).abs() > 0.006 ||
          (a.position.longitude - b.position.longitude).abs() > 0.01) {
        continue;
      }
      final d = dist(a.position, b.position);
      final noName = words.isEmpty || riWords[i].isEmpty;
      if (d < (noName ? 60 : 25) ||
          (d < 500 && riWords[i].intersection(words).isNotEmpty)) {
        pairs.add((d, i, j));
      }
    }
  }
  pairs.sort((x, y) => x.$1.compareTo(y.$1));
  final withC2c = <int, Hut>{};
  final used = <int>{};
  for (final (_, i, j) in pairs) {
    if (withC2c.containsKey(i) || !used.add(j)) continue;
    withC2c[i] = c2c[j];
  }
  return [
    for (var i = 0; i < ri.length; i++)
      withC2c[i] == null ? ri[i] : ri[i].merge(withC2c[i]!),
    for (var j = 0; j < c2c.length; j++)
      if (!used.contains(j)) c2c[j],
  ];
}

/// Enlève les balises de mise en forme (images, liens, titres, gras).
String? cleanC2cText(String? s) {
  if (s == null) return null;
  final t = s
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'\[->\d+\]'), '')
      .replaceAll(RegExp(r'\[img=[^\]]*\].*?\[/img\]', dotAll: true), '')
      .replaceAll(RegExp(r'\[img=[^\]]*\]'), '')
      .replaceAllMapped(RegExp(r'\[\[[^\]|]*\|([^\]]*)\]\]'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!)
      .replaceAll(RegExp(r'\[/?[a-z]+(=[^\]]*)?\]'), '')
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll('**', '')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'\n\s*\n\s*(\n\s*)*'), '\n\n')
      .trim();
  // « ? », « - »… : champ rempli sans rien dire.
  return RegExp(r'[a-zA-ZÀ-ÿ0-9]').hasMatch(t) ? t : null;
}

/// Premier numéro d'un champ libre (« 06 78… ou 06 81… », « +33 (0) 9… »),
/// prêt à composer ; null si ce n'est pas un numéro.
String? dialable(String phone) {
  final first = phone
      .replaceAll('(0)', '')
      .trim()
      .split(RegExp(r'[a-zA-Z/;,]'))
      .first;
  final n = first.replaceAll(RegExp(r'[^\d+]'), '');
  return n.length >= 6 ? n : null;
}

HutDetails parseHutDetails(Map j) {
  final loc = _locale(j['locales']);
  final phones = <String>{?_str(j['phone_custodian']), ?_str(j['phone'])};
  // Le même numéro, écrit deux fois autrement, n'est montré qu'une fois.
  final seen = <String>{};
  final web = _str(j['url']);
  final uri = web == null ? null : Uri.tryParse(web);
  return HutDetails(
    capacity: _places(j['capacity']),
    capacityStaffed: _places(j['capacity_staffed']),
    access: switch (j['custodianship']) {
      'accessible_when_wardened' => 'Fermé hors gardiennage',
      'always_accessible' => 'Accessible toute l\'année',
      'key_needed' => 'Clé à demander',
      'no_warden' => 'Non gardé',
      _ => null,
    },
    mattress: _bool(j['matress_unstaffed']),
    blankets: _bool(j['blanket_unstaffed']),
    gas: _bool(j['gas_unstaffed']),
    heating: _bool(j['heating_unstaffed']),
    phones: [
      for (final p in phones)
        if (seen.add(dialable(p) ?? p)) p,
    ],
    website: uri != null && (uri.isScheme('http') || uri.isScheme('https'))
        ? web
        : null,
    period: cleanC2cText(_str(loc['access_period'])),
    description: cleanC2cText(_str(loc['description']) ?? _str(loc['summary'])),
    route: cleanC2cText(_str(loc['access'])),
  );
}

class HutsResult {
  const HutsResult(this.huts, {required this.complete, this.missing});
  final List<Hut> huts;

  /// Faux si la zone contient plus de refuges que ceux chargés.
  final bool complete;

  /// Source qui n'a pas répondu (l'autre reste affichée).
  final String? missing;
}

/// Une fiche ([keep]) reste sur l'appareil, pour la relire sans réseau.
Future<http.Response> _fetch(
  http.Client c,
  Uri uri, {
  Map<String, String>? headers,
  required bool keep,
}) {
  Future<http.Response> get() =>
      c.get(uri, headers: headers).timeout(const Duration(seconds: 25));
  return keep ? keptGet(Kept.huts, uri, get) : get();
}

Future<Map> _getRi(http.Client c, String path, Map<String, String> q) async {
  final res = await _fetch(
    c,
    Uri.parse('$_riApi/$path').replace(
      queryParameters: {...q, 'format': 'geojson', 'format_texte': 'texte'},
    ),
    headers: kIsWeb ? null : {'User-Agent': outingsUserAgent},
    keep: path == 'point',
  );
  if (res.statusCode != 200) {
    throw Exception('refuges.info a répondu ${res.statusCode}');
  }
  final j = jsonDecode(utf8.decode(res.bodyBytes));
  if (j is! Map) throw Exception('Réponse de refuges.info illisible');
  return j;
}

Future<Map> _get(http.Client c, String path, Map<String, String> q) async {
  final viaServer = serverHas('huts');
  final res = await _fetch(
    c,
    viaServer
        ? serverUri('c2c', {'path': path, ...q})
        : Uri.parse('$_api$path')
              .replace(queryParameters: q.isEmpty ? null : q),
    headers: viaServer ? null : {'User-Agent': outingsUserAgent},
    keep: path.startsWith('/waypoints/'),
  );
  if (res.statusCode != 200) {
    throw Exception('Camptocamp a répondu ${res.statusCode}');
  }
  final j = jsonDecode(utf8.decode(res.bodyBytes));
  if (j is! Map) throw Exception('Réponse de Camptocamp illisible');
  return j;
}

typedef _Page = ({List<Hut> huts, bool complete});

Future<_Page> _fetchRi(
  http.Client c,
  LatLng sw,
  LatLng ne, {
  required bool water,
}) async {
  final j = await _getRi(c, 'bbox', {
    'bbox': [
      sw.longitude,
      sw.latitude,
      ne.longitude,
      ne.latitude,
    ].map((v) => v.toStringAsFixed(4)).join(','),
    'type_points': water ? '7,9,10,29,23' : '7,9,10,29',
    'detail': 'simple',
    'nb_points': '$_riMax',
  });
  final f = j['features'];
  final list = f is List ? f.whereType<Map>().toList() : const <Map>[];
  return (
    huts: [for (final h in list.map(parseRefugesInfo)) ?h],
    complete: list.length < _riMax,
  );
}

Future<_Page> _fetchC2c(http.Client c, LatLng sw, LatLng ne) async {
  final (x1, y1) = latLngToMercator(sw);
  final (x2, y2) = latLngToMercator(ne);
  Future<Map> page(int n) => _get(c, '/waypoints', {
    'wtyp': 'hut,shelter,bivouac,gite',
    'bbox': [x1, y1, x2, y2].map((v) => v.round()).join(','),
    'limit': '$_pageSize',
    'offset': '${n * _pageSize}',
  });
  final first = await page(0);
  final total = first['total'] is int ? first['total'] as int : 0;
  final pages = (total / _pageSize).ceil().clamp(1, _maxPages);
  final all = [
    first,
    ...await Future.wait([for (var n = 1; n < pages; n++) page(n)]),
  ];
  final byId = <int, Hut>{};
  for (final p in all) {
    final docs = p['documents'];
    if (docs is! List) continue;
    for (final h in docs.whereType<Map>().map(parseHut)) {
      if (h != null) byId[h.c2cId!] = h;
    }
  }
  return (huts: byId.values.toList(), complete: total <= _pageSize * _maxPages);
}

/// Refuges de la zone affichée, avec les points d'eau si [water].
/// Si une source ne répond pas, l'autre suffit.
Future<HutsResult> fetchHuts({
  required LatLng southWest,
  required LatLng northEast,
  bool water = false,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  Future<_Page?> safe(Future<_Page> f) =>
      f.then<_Page?>((v) => v, onError: (_) => null);
  try {
    final [ri, c2c] = await Future.wait([
      safe(_fetchRi(c, southWest, northEast, water: water)),
      if (_c2cAvailable)
        safe(_fetchC2c(c, southWest, northEast))
      else
        Future<_Page?>.value((huts: <Hut>[], complete: true)),
    ]);
    if (ri == null && (c2c == null || !_c2cAvailable)) {
      throw Exception('refuges.info et camptocamp.org injoignables');
    }
    return HutsResult(
      mergeHuts(ri?.huts ?? const [], c2c?.huts ?? const []),
      complete: (ri?.complete ?? true) && (c2c?.complete ?? true),
      missing: ri == null
          ? 'refuges.info'
          : c2c == null
          ? 'camptocamp.org'
          : null,
    );
  } finally {
    if (client == null) c.close();
  }
}

/// Fiches déjà lues : elles restent consultables sans réseau tant que
/// l'appli est ouverte.
final _details = <(int?, int?), HutDetails>{};

Future<HutDetails> fetchHutDetails(Hut h, {http.Client? client}) async {
  final key = (h.riId, h.c2cId);
  if (_details[key] case final d?) return d;
  final c = client ?? http.Client();
  Object? error;
  Future<HutDetails?> safe(Future<HutDetails> f) => f.then<HutDetails?>(
    (v) => v,
    onError: (Object e) {
      error = e;
      return null;
    },
  );
  try {
    final [ri, c2c] = await Future.wait([
      if (h.riId case final id?)
        safe(
          _getRi(c, 'point', {'id': '$id', 'detail': 'complet'}).then((j) {
            final f = j['features'];
            if (f is! List || f.isEmpty) throw Exception('Fiche introuvable');
            return parseRefugesInfoDetails(f.first as Map);
          }),
        )
      else
        Future<HutDetails?>.value(),
      if (h.c2cId case final id?)
        safe(_get(c, '/waypoints/$id', {}).then(parseHutDetails))
      else
        Future<HutDetails?>.value(),
    ]);
    final d = ri != null && c2c != null ? ri.merge(c2c) : ri ?? c2c;
    if (d == null) throw error ?? Exception('Fiche introuvable');
    // Une source en panne : montrée, mais redemandée la prochaine fois.
    if (error != null) return d.asPartial();
    return _details[key] = d;
  } finally {
    if (client == null) c.close();
  }
}
