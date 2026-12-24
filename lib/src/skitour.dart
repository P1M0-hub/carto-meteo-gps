import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'spot_server.dart';

/// Sorties et traces GPS de Skitour (https://skitour.fr/api).
///
/// L'API demande une clé par application (en-tête « cle »), limitée à
/// 1000 requêtes par 24 h et 60 par minute : le flux des derniers jours est
/// donc chargé en une seule requête et gardé en mémoire 30 minutes.
///
/// Ces 1000 requêtes valent pour tous les utilisateurs réunis : l'appli
/// demande donc d'abord au serveur de Spot, dont la réponse sert à tous
/// pendant 30 minutes, et n'appelle Skitour elle-même qu'en secours.
///
/// Licence : les sorties (textes, photos) sont sous CC BY-NC-ND 4.0. Chaque
/// écran qui en montre doit citer l'auteur et renvoyer vers la sortie sur
/// skitour.fr. Les photos ne sont pas reprises (autorisation de l'auteur
/// nécessaire hors contexte).

const skitourSite = 'skitour.fr';
const skitourLicence = 'CC BY-NC-ND 4.0';
const _base = 'https://skitour.fr';

/// Durée de vie du flux en mémoire.
const skitourCacheTtl = Duration(minutes: 30);

class SkitourPlace {
  const SkitourPlace(this.name, {this.altitude, this.position});
  final String name;
  final int? altitude;
  final LatLng? position;

  @override
  String toString() => altitude == null ? name : '$name ($altitude m)';
}

class SkitourOuting {
  SkitourOuting({
    required this.id,
    required this.title,
    required this.date,
    this.author,
    this.massif,
    this.depart,
    this.sommets = const [],
    this.topos = const [],
    this.orientation,
    this.heightDiffUp,
    this.rating,
    this.skiability,
    this.conditions,
    this.story,
    this.track = const [],
    this.gpxPath,
    this.photoCount = 0,
  });

  final String id;
  final String title;
  final DateTime date;
  final String? author;
  final String? massif;
  final SkitourPlace? depart;
  final List<SkitourPlace> sommets;
  final List<String> topos;
  final String? orientation;
  final int? heightDiffUp;
  final String? rating;

  /// Skiabilité notée de 1 à 5 par l'auteur.
  final int? skiability;
  final String? conditions;
  final String? story;

  /// Trace GPS (vide si l'auteur n'en a pas déposé).
  final List<LatLng> track;
  final String? gpxPath;
  final int photoCount;

  String get url => '$_base/sorties/$id';
  String? get gpxUrl => gpxPath == null ? null : '$_base$gpxPath';
  bool get hasTrack => track.length >= 2;

  /// Point affiché : premier sommet, sinon départ, sinon début de trace.
  LatLng? get position =>
      sommets.map((s) => s.position).whereType<LatLng>().firstOrNull ??
      depart?.position ??
      (track.isEmpty ? null : track.first);

  int? get elevationMax {
    final alts = sommets.map((s) => s.altitude).whereType<int>();
    return alts.isEmpty ? null : alts.reduce((a, b) => a > b ? a : b);
  }
}

// ------------------------------------------------------------------ Lecture

String? _str(dynamic v) {
  if (v is! String && v is! num) return null;
  final s = htmlToText('$v');
  return s.isEmpty ? null : s;
}

int? _int(dynamic v) => v is num ? v.round() : int.tryParse('${v ?? ''}');
double? _dbl(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v');

LatLng? _latLng(dynamic lat, dynamic lng) {
  final a = _dbl(lat), b = _dbl(lng);
  if (a == null || b == null || (a == 0 && b == 0)) return null;
  if (a.abs() > 90 || b.abs() > 180) return null;
  return LatLng(a, b);
}

/// Les listes de l'API arrivent soit en tableau, soit en objet {"1": …}.
List<Map> _items(dynamic v) => switch (v) {
  List l => l.whereType<Map>().toList(),
  Map m => m.values.whereType<Map>().toList(),
  _ => const [],
};

/// Texte brut à partir du HTML des récits (<br>, <div>, entités).
String htmlToText(String s) {
  var t = s
      .replaceAll(
        RegExp(
          r'<br\s*/?>|</?div[^>]*>|</?p[^>]*>|</li>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<[^>]*>'), '');
  t = t.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (m) {
    final e = m[1]!;
    if (e.startsWith('#')) {
      final code = e[1] == 'x' || e[1] == 'X'
          ? int.tryParse(e.substring(2), radix: 16)
          : int.tryParse(e.substring(1));
      return code == null ? m[0]! : String.fromCharCode(code);
    }
    return switch (e) {
      'nbsp' => ' ',
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'rsquo' || 'lsquo' => '’',
      'eacute' => 'é',
      'egrave' => 'è',
      'agrave' => 'à',
      'ccedil' => 'ç',
      'hellip' => '…',
      _ => m[0]!,
    };
  });
  return t
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'[ \t ]+'), ' ').trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{2,}'), '\n')
      .trim();
}

/// Polyligne encodée (format Google, précision 1e-5) → points.
List<LatLng> decodePolyline(String s) {
  final out = <LatLng>[];
  var i = 0, lat = 0, lng = 0;
  int? next() {
    var shift = 0, result = 0;
    while (true) {
      if (i >= s.length) return null;
      final b = s.codeUnitAt(i++) - 63;
      result |= (b & 0x1f) << shift;
      shift += 5;
      if (b < 0x20) break;
    }
    return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
  }

  while (i < s.length) {
    final dLat = next(), dLng = next();
    if (dLat == null || dLng == null) break;
    lat += dLat;
    lng += dLng;
    out.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return out;
}

/// Date d'une sortie : horodatage Unix de minuit, heure de Paris.
DateTime? _date(dynamic ts) {
  final t = _int(ts);
  if (t == null || t <= 0) return null;
  // +12 h : on retombe sur le bon jour quelle que soit l'heure d'été.
  final d = DateTime.fromMillisecondsSinceEpoch(
    t * 1000,
    isUtc: true,
  ).add(const Duration(hours: 12));
  return DateTime(d.year, d.month, d.day);
}

SkitourPlace? _depart(dynamic d) {
  if (d is! Map) return null;
  final name = _str(d['nom'] ?? d['depart']);
  if (name == null) return null;
  final ll = d['latlon'];
  return SkitourPlace(
    name,
    altitude: _int(d['altitude'] ?? d['altitude_dep']),
    position: ll is List && ll.length >= 2
        ? _latLng(ll[0], ll[1])
        : _latLng(d['lat'], d['lng']),
  );
}

/// Une sortie de /api/sorties?c=1 ou de /api/sortie/{id}.
SkitourOuting? parseSkitourOuting(Map j) {
  final id = _str(j['id']);
  final date = _date(j['date']);
  if (id == null || date == null) return null;
  final auteur = j['auteur'];
  final massif = j['massif'];
  final enc = j['encoded'];
  final gpx = j['gpx'];
  return SkitourOuting(
    id: id,
    title: _str(j['titre']) ?? 'Sortie',
    date: date,
    author: auteur is Map ? _str(auteur['pseudo']) : null,
    massif: massif is Map ? _str(massif['nom']) : null,
    depart: _depart(j['depart']),
    sommets: [
      for (final s in _items(j['sommets']))
        if (_str(s['sommet'] ?? s['nom']) case final n?)
          SkitourPlace(
            n,
            altitude: _int(s['altitude']),
            position: _latLng(s['lat'], s['lng']),
          ),
    ],
    topos: [for (final t in _items(j['topos'])) ?_str(t['nom'])],
    orientation: _str(j['orientation']),
    heightDiffUp: _int(j['denivele']),
    rating: _str(j['dif_ski']),
    skiability: _int(j['skiabilite']),
    conditions: _str(j['cond'] ?? j['conditions']),
    story: _str(j['recit']),
    track: enc is String && enc.isNotEmpty ? decodePolyline(enc) : const [],
    gpxPath: gpx is String && gpx.startsWith('/') ? gpx : null,
    photoCount: _items(j['photos']).length,
  );
}

// ------------------------------------------------------------------- Réseau

class SkitourApi {
  SkitourApi(
    this.key, {
    this.relay,
    http.Client? client,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  final String key;

  /// Serveur de Spot essayé avant Skitour (null : appel direct).
  final Uri? relay;
  final http.Client _client;
  final DateTime Function() _now;

  /// Sans clé (version web), les appels passent par le serveur Spot s'il
  /// a la sienne.
  bool get enabled => key.isNotEmpty || serverHas('skitour');

  List<SkitourOuting>? _feed;
  int _feedDays = 0;
  DateTime? _feedAt;
  Future<List<SkitourOuting>>? _pending;
  final _details = <String, SkitourOuting>{};

  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    if (key.isEmpty) {
      return _load(serverUri('skitour', {'path': path, ...?q}));
    }
    final r = relay;
    if (r != null) {
      try {
        return await _load(
          r.replace(queryParameters: {'r': 'skitour', 'path': path, ...?q}),
          timeout: const Duration(seconds: 12),
        );
      } catch (_) {
        // Serveur de Spot en panne ou trop lent : Skitour directement.
      }
    }
    return _load(
      Uri.parse('$_base/api$path').replace(queryParameters: q),
      headers: {'cle': key},
    );
  }

  Future<dynamic> _load(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final res = await _client.get(uri, headers: headers).timeout(timeout);
    if (res.statusCode != 200) {
      throw Exception('Skitour a répondu ${res.statusCode}');
    }
    final body = utf8.decode(res.bodyBytes).trim();
    // Pas de résultat : réponse vide.
    if (body.isEmpty) return const [];
    final j = jsonDecode(body);
    if (j is Map && j['ERROR'] != null) {
      throw Exception('Skitour : ${j['ERROR']}');
    }
    return j;
  }

  /// Sorties des [days] derniers jours, avec détails et traces, toutes
  /// zones confondues (une seule requête, gardée [skitourCacheTtl]).
  Future<List<SkitourOuting>> recent({int days = 7}) {
    final at = _feedAt;
    if (_feed != null &&
        _feedDays >= days &&
        at != null &&
        _now().difference(at) < skitourCacheTtl) {
      return Future.value(_feed);
    }
    return _pending ??= () async {
      try {
        final j = await _get('/sorties', {'j': '$days', 'c': '1', 'l': '1000'});
        final list = [for (final it in _items(j)) ?parseSkitourOuting(it)];
        _feed = list;
        _feedDays = days;
        _feedAt = _now();
        for (final o in list) {
          _details[o.id] = o;
        }
        return list;
      } finally {
        _pending = null;
      }
    }();
  }

  /// Une sortie précise (identifiant Skitour, sans préfixe).
  Future<SkitourOuting?> outing(String id) async {
    final known = _details[id];
    if (known != null) return known;
    final j = await _get('/sortie/$id');
    final o = j is Map ? parseSkitourOuting(j) : null;
    if (o != null) _details[id] = o;
    return o;
  }
}
