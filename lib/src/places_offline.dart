import 'dart:convert';
import 'dart:math' as math;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart';

/// Base des lieux embarquée dans l'appli, pour chercher un lieu sans réseau.
///
/// Construite par `tool/build_places.py` : France détaillée (communes,
/// hameaux et quartiers de l'IGN), reste de l'Europe, dont la Suisse et
/// l'Italie, pour les localités de 500 habitants ou plus (GeoNames).
const placesAsset = 'assets/places/places.tsv.gz';

/// Sommets de Camptocamp, construits par `tool/build_summits.py`. Fichier à
/// part, car sa licence (CC BY-SA 3.0) diffère de celle des autres lieux.
const summitsAsset = 'assets/places/sommets.tsv.gz';
const summitsAttribution = 'Sommets : camptocamp.org (CC BY-SA 3.0)';

/// Pays de la base, en français.
const countryNames = {
  'AD': 'Andorre',
  'AL': 'Albanie',
  'AT': 'Autriche',
  'AX': 'Åland',
  'BA': 'Bosnie-Herzégovine',
  'BE': 'Belgique',
  'BG': 'Bulgarie',
  'BY': 'Biélorussie',
  'CH': 'Suisse',
  'CY': 'Chypre',
  'CZ': 'Tchéquie',
  'DE': 'Allemagne',
  'DK': 'Danemark',
  'EE': 'Estonie',
  'ES': 'Espagne',
  'FI': 'Finlande',
  'FO': 'Îles Féroé',
  'FR': 'France',
  'GB': 'Royaume-Uni',
  'GG': 'Guernesey',
  'GI': 'Gibraltar',
  'GR': 'Grèce',
  'HR': 'Croatie',
  'HU': 'Hongrie',
  'IE': 'Irlande',
  'IM': 'Île de Man',
  'IS': 'Islande',
  'IT': 'Italie',
  'JE': 'Jersey',
  'LI': 'Liechtenstein',
  'LT': 'Lituanie',
  'LU': 'Luxembourg',
  'LV': 'Lettonie',
  'MC': 'Monaco',
  'MD': 'Moldavie',
  'ME': 'Monténégro',
  'MK': 'Macédoine du Nord',
  'MT': 'Malte',
  'NL': 'Pays-Bas',
  'NO': 'Norvège',
  'PL': 'Pologne',
  'PT': 'Portugal',
  'RO': 'Roumanie',
  'RS': 'Serbie',
  'SE': 'Suède',
  'SI': 'Slovénie',
  'SJ': 'Svalbard',
  'SK': 'Slovaquie',
  'SM': 'Saint-Marin',
  'UA': 'Ukraine',
  'VA': 'Vatican',
  'XK': 'Kosovo',
};

/// Un lieu de la base.
class OfflinePlace {
  OfflinePlace({
    required this.name,
    required this.point,
    required this.countryCode,
    required this.region,
    required this.population,
    required this.keys,
    this.summit = false,
    this.elevation,
    this._country,
  });
  final String name;
  final LatLng point;
  final String countryCode;
  final String region;
  final int population;

  /// Nom puis autres noms, simplifiés par [foldName].
  final List<String> keys;

  /// Sommet de Camptocamp ; son pays est écrit en toutes lettres.
  final bool summit;
  final double? elevation;
  final String? _country;

  String get country => _country ?? countryNames[countryCode] ?? countryCode;
}

/// Lettres accentuées, par lettre simple.
const _accents = {
  'a': 'àáâãäåāăą',
  'c': 'çćĉċč',
  'd': 'ďđ',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįı',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņň',
  'o': 'òóôõöøōŏő',
  'r': 'ŕŗř',
  's': 'śŝşšș',
  't': 'ţťŧț',
  'u': 'ùúûüũūŭůűų',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
  'ae': 'æ',
  'oe': 'œ',
  'ss': 'ß',
};
final _fold = {
  for (final MapEntry(:key, :value) in _accents.entries)
    for (final c in value.codeUnits) c: key,
};
final _sep = RegExp(r"[\s\-'’.,/()]+");

/// Nom simplifié pour comparer : minuscules, sans accents, mots séparés
/// par une espace ; « St » et « Ste » deviennent « saint » et « sainte ».
String foldName(String s) {
  final b = StringBuffer();
  for (final c in s.toLowerCase().codeUnits) {
    final r = _fold[c];
    if (r != null) {
      b.write(r);
    } else {
      b.writeCharCode(c);
    }
  }
  final words = b.toString().split(_sep).where((w) => w.isNotEmpty);
  return [
    for (final w in words)
      switch (w) {
        'st' => 'saint',
        'ste' => 'sainte',
        _ => w,
      },
  ].join(' ');
}

/// Lieux du fichier de la base (TSV décompressé).
List<OfflinePlace> parseOfflinePlaces(String tsv) {
  final out = <OfflinePlace>[];
  for (final line in const LineSplitter().convert(tsv)) {
    final f = line.split('\t');
    if (f.length < 6) continue;
    final lat = double.tryParse(f[1]);
    final lon = double.tryParse(f[2]);
    if (lat == null || lon == null) continue;
    final name = f[0];
    out.add(
      OfflinePlace(
        name: name,
        point: LatLng(lat, lon),
        countryCode: f[3],
        region: f[4],
        population: int.tryParse(f[5]) ?? 0,
        keys: [
          foldName(name),
          if (f.length > 6 && f[6].isNotEmpty)
            for (final a in f[6].split('|')) foldName(a),
        ],
      ),
    );
  }
  return out;
}

/// Sommets du fichier de Camptocamp (TSV décompressé).
List<OfflinePlace> parseSummits(String tsv) {
  final out = <OfflinePlace>[];
  for (final line in const LineSplitter().convert(tsv)) {
    final f = line.split('\t');
    if (f.length < 7) continue;
    final lat = double.tryParse(f[1]);
    final lon = double.tryParse(f[2]);
    if (lat == null || lon == null) continue;
    out.add(
      OfflinePlace(
        name: f[0],
        point: LatLng(lat, lon),
        countryCode: '',
        country: f[3],
        region: f[4],
        population: 0,
        summit: true,
        elevation: double.tryParse(f[5]),
        keys: [
          foldName(f[0]),
          if (f[6].isNotEmpty)
            for (final a in f[6].split('|')) foldName(a),
        ],
      ),
    );
  }
  return out;
}

String _gunzip(Uint8List gz) =>
    utf8.decode(const GZipDecoder().decodeBytes(gz));

List<OfflinePlace> _decode((Uint8List, Uint8List) gz) => [
  ...parseOfflinePlaces(_gunzip(gz.$1)),
  ...parseSummits(_gunzip(gz.$2)),
];

Future<Uint8List> _asset(String name) async {
  final data = await rootBundle.load(name);
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

Future<List<OfflinePlace>>? _loading;

/// Charge la base une seule fois (en tâche de fond sur téléphone).
Future<List<OfflinePlace>> loadOfflinePlaces() => _loading ??= () async {
  return compute(_decode, (
    await _asset(placesAsset),
    await _asset(summitsAsset),
  ));
}();

/// Qualité de la correspondance (0 : nom exact … 3 : début d'un mot),
/// ou null si le lieu ne correspond pas.
int? _tier(OfflinePlace p, String q) {
  int? best;
  for (var i = 0; i < p.keys.length; i++) {
    final k = p.keys[i];
    int? t;
    if (k == q) {
      t = 0;
    } else if (k.startsWith(q)) {
      t = 1;
    } else if (k.contains(' $q')) {
      t = 2;
    }
    // Un autre nom (Turin pour Torino) compte un peu moins que le nom.
    if (t != null && i > 0) t++;
    if (t != null && (best == null || t < best)) best = t;
    if (best == 0) break;
  }
  return best;
}

/// Lieux de [places] dont le nom commence par [query] (ou l'un de ses
/// mots), du plus pertinent au moins pertinent : nom exact d'abord, puis
/// les lieux les plus peuplés et les plus proches de [near]. Un sommet compte
/// d'autant plus qu'il est haut : 4 000 m valent un bourg de 1 000 habitants.
List<OfflinePlace> searchOffline(
  List<OfflinePlace> places,
  String query, {
  LatLng? near,
  int limit = 10,
}) {
  final q = foldName(query);
  if (q.length < 2) return const [];
  final hits = <(int, double, OfflinePlace)>[];
  for (final p in places) {
    final t = _tier(p, q);
    if (t == null) continue;
    var score = p.summit
        ? 1 + (p.elevation ?? 0) / 2000
        : math.log(p.population + 10) / math.ln10;
    if (near != null) {
      score -= _km(near, p.point) / 150;
    }
    hits.add((t, score, p));
  }
  hits.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : b.$2.compareTo(a.$2);
  });
  return [for (final h in hits.take(limit)) h.$3];
}

double _km(LatLng a, LatLng b) {
  final dy = (a.latitude - b.latitude) * 111.2;
  final dx =
      (a.longitude - b.longitude) *
      111.2 *
      math.cos(a.latitude * math.pi / 180);
  return math.sqrt(dx * dx + dy * dy);
}
