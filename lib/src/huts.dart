import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'outings.dart';
import 'spot_server.dart';

/// Refuges, cabanes, abris, bivouacs et gîtes.
///
/// Source : points de passage de Camptocamp (API publique, sans clé,
/// CC BY-SA 3.0), en France, en Suisse, en Italie, en Autriche… La liste
/// donne le nom, l'altitude et le gardiennage ; les places, le téléphone et
/// l'équipement viennent de la fiche, lue quand on touche un refuge.

const hutsAttribution = 'Refuges : camptocamp.org (CC BY-SA)';
const _api = 'https://api.camptocamp.org';

/// Camptocamp donne au plus 100 points par page.
const _pageSize = 100;
const _maxPages = 5;

/// Dans l'appli toujours ; sur le web, avec un serveur Spot qui les relaie.
bool get hutsAvailable => !kIsWeb || serverHas('huts');

enum HutKind {
  warden('Refuge gardé'),
  free('Cabane non gardée'),
  hut('Refuge (gardiennage non précisé)'),
  shelter('Abri'),
  bivouac('Emplacement de bivouac'),
  gite('Gîte');

  const HutKind(this.label);
  final String label;
}

class Hut {
  const Hut({
    required this.id,
    required this.name,
    required this.kind,
    required this.position,
    this.elevation,
    this.region,
  });

  final int id;
  final String name;
  final HutKind kind;
  final LatLng position;
  final int? elevation;

  /// Massif.
  final String? region;

  String get url => 'https://www.camptocamp.org/waypoints/$id';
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
    id: id,
    name: name,
    kind: _kind(j),
    position: pos,
    elevation: alt is num ? alt.round() : null,
    region: region,
  );
}

/// Enlève les balises de Camptocamp (images, liens, titres, gras).
String? cleanC2cText(String? s) {
  if (s == null) return null;
  final t = s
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
  return t.isEmpty ? null : t;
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
  const HutsResult(this.huts, this.total);
  final List<Hut> huts;

  /// Nombre de refuges dans la zone (peut dépasser ceux chargés).
  final int total;
}

Future<Map> _get(http.Client c, String path, Map<String, String> q) async {
  final viaServer = serverHas('huts');
  final res = await c
      .get(
        viaServer
            ? serverUri('c2c', {'path': path, ...q})
            : Uri.parse('$_api$path')
                  .replace(queryParameters: q.isEmpty ? null : q),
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

/// Refuges de la zone affichée.
Future<HutsResult> fetchHuts({
  required LatLng southWest,
  required LatLng northEast,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final (x1, y1) = latLngToMercator(southWest);
    final (x2, y2) = latLngToMercator(northEast);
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
        if (h != null) byId[h.id] = h;
      }
    }
    return HutsResult(byId.values.toList(), total);
  } finally {
    if (client == null) c.close();
  }
}

/// Fiches déjà lues : elles restent consultables sans réseau tant que
/// l'appli est ouverte.
final _details = <int, HutDetails>{};

Future<HutDetails> fetchHutDetails(int id, {http.Client? client}) async {
  if (_details[id] case final d?) return d;
  final c = client ?? http.Client();
  try {
    return _details[id] = parseHutDetails(await _get(c, '/waypoints/$id', {}));
  } finally {
    if (client == null) c.close();
  }
}
