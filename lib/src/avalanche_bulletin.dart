import 'dart:convert';

import 'package:http/http.dart' as http;

import 'kept_files.dart';
import 'snow.dart';

/// Texte complet du bulletin d'avalanche d'un massif, au format CAAML v6 :
/// - France : BRA de Météo-France relayé par Camptocamp (avec météo, neige
///   fraîche, épaisseurs et tendance), sans clé ;
/// - Suisse : SLF, en français ;
/// - Tyrol, Haut-Adige, Trentin, Carinthie : avalanche.report, en français ;
/// - ailleurs, et en secours : fichiers communs EAWS du jour demandé.

const _camptocamp = 'https://api.camptocamp.org/avalanche/bulletins';

bool _in(String regionId, String c) =>
    regionId == c || regionId.startsWith('$c-');

/// PDF officiel du dernier BRA du massif (France), sinon null.
String? avalanchePdfUrl(String regionId) =>
    _in(regionId, 'FR') ? '$_camptocamp/$regionId/pdf' : null;

/// Niveau de danger d'une tranche d'altitude ou d'une partie de la journée.
class BulletinDanger {
  const BulletinDanger(this.level, {this.where = '', this.when = ''});
  final int level;
  final String where;
  final String when;
}

class BulletinProblem {
  const BulletinProblem(this.name, {this.where = '', this.aspects = const []});
  final String name;
  final String where;
  final List<String> aspects;
}

/// Épaisseur de neige (cm) hors piste à une altitude, versants nord et sud.
class BulletinSnowDepth {
  const BulletinSnowDepth(this.elevation, this.north, this.south);
  final int elevation;
  final int? north;
  final int? south;
}

/// Neige fraîche d'un jour (cm).
class BulletinFreshSnow {
  const BulletinFreshSnow(this.date, this.min, this.max);
  final DateTime date;
  final int min;
  final int max;
}

/// Météo en montagne à une échéance ; [wind] suit les altitudes du bulletin.
class BulletinWeather {
  const BulletinWeather(this.time, this.freezingLevel, this.wind);
  final DateTime time;
  final int? freezingLevel;
  final List<String> wind;
}

class AvalancheBulletin {
  const AvalancheBulletin({
    required this.day,
    this.published,
    this.lang = 'fr',
    this.highlights = '',
    this.natural = '',
    this.triggered = '',
    this.dangers = const [],
    this.problems = const [],
    this.aspects = const [],
    this.stability = '',
    this.snowpack = '',
    this.weatherText = '',
    this.weather = const [],
    this.windElevations = const [],
    this.freshSnow = const [],
    this.freshSnowElevation,
    this.snowDepths = const [],
    this.snowLimitNorth,
    this.snowLimitSouth,
    this.tendency = '',
  });

  /// Jour pour lequel le risque est estimé.
  final DateTime day;
  final DateTime? published;
  final String lang;
  final String highlights;
  final String natural;
  final String triggered;
  final List<BulletinDanger> dangers;
  final List<BulletinProblem> problems;
  final List<String> aspects;
  final String stability;
  final String snowpack;
  final String weatherText;
  final List<BulletinWeather> weather;
  final List<int> windElevations;
  final List<BulletinFreshSnow> freshSnow;
  final int? freshSnowElevation;
  final List<BulletinSnowDepth> snowDepths;
  final int? snowLimitNorth;
  final int? snowLimitSouth;
  final String tendency;
}

const _levels = {
  'low': 1,
  'moderate': 2,
  'considerable': 3,
  'high': 4,
  'very_high': 5,
};

const _problemNames = {
  'new_snow': 'Neige fraîche',
  'wind_slab': 'Neige ventée',
  'persistent_weak_layers': 'Couches fragiles persistantes',
  'wet_snow': 'Neige humide',
  'gliding_snow': 'Avalanches de glissement',
  'cornices': 'Corniches',
  'no_distinct_avalanche_problem': 'Pas de problème particulier',
  'favourable_situation': 'Situation favorable',
};

const _aspectNames = {
  'N': 'N',
  'NE': 'NE',
  'E': 'E',
  'SE': 'SE',
  'S': 'S',
  'SW': 'SO',
  'W': 'O',
  'NW': 'NO',
};

Map _map(dynamic v) => v is Map ? v : const {};
List<Map> _maps(dynamic v) =>
    v is List ? v.whereType<Map>().toList() : const [];
DateTime? _time(dynamic v) => DateTime.tryParse('$v')?.toLocal();

/// Entier du bulletin ; les valeurs négatives y signifient « inconnu ».
int? _int(dynamic v) {
  final n = v is num ? v : num.tryParse('$v');
  return n == null || !n.isFinite || n < 0 ? null : n.round();
}

/// Orientations en français, dans l'ordre de la rose des vents.
List<String> _aspects(dynamic v) => [
  if (v is List)
    for (final e in _aspectNames.entries)
      if (v.contains(e.key)) e.value,
];

String _elevation(dynamic v) {
  String? bound(dynamic b) => switch ('${b ?? ''}') {
    '' => null,
    'treeline' => 'la limite de la forêt',
    final s => '$s m',
  };
  final lo = bound(_map(v)['lowerBound']), hi = bound(_map(v)['upperBound']);
  if (lo != null && hi != null) return 'entre $lo et $hi';
  if (lo != null) return 'au-dessus de $lo';
  if (hi != null) return 'au-dessous de $hi';
  return '';
}

/// Texte d'un bulletin sans balises HTML, avec des puces uniformes.
String bulletinText(dynamic v) {
  if (v is! String) return '';
  const entities = {
    '&nbsp;': ' ',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&#39;': '\'',
    '&deg;': '°',
    '&ndash;': '–',
    '&amp;': '&',
  };
  var s = v
      .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n• ')
      .replaceAll(
        RegExp(r'<br\s*/?>|</(p|h\d|ul|ol|div)>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'</?[a-zA-Z][^>]*>'), '');
  for (final e in entities.entries) {
    s = s.replaceAll(e.key, e.value);
  }
  return s
      .replaceAll(RegExp('[\u200b\ufeff\r]'), '')
      .replaceAll(RegExp(r'[ \t\u00a0]+'), ' ')
      .replaceAll(RegExp(r' ?\n ?'), '\n')
      .replaceAll(RegExp(r'^[*-] ?(?=\S)', multiLine: true), '• ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

AvalancheBulletin? _parse(Map b) {
  final end = _time(_map(b['validTime'])['endTime']);
  if (end == null) return null;
  // Certains bulletins finissent à minuit pile : ils valent pour la veille.
  final last = end.subtract(const Duration(minutes: 1));
  final mf = _map(_map(b['customData'])['MeteoFrance']);
  final activity = _map(b['avalancheActivity']);
  final weather = _map(mf['weather']);
  final fresh = _map(mf['newSnow']);
  final cover = _map(mf['snowCover']);
  final problems = _maps(b['avalancheProblems']);

  String wind(Map w) {
    final speed = _int(w['speed']);
    if (speed == null) return '—';
    final dir = _aspectNames['${w['direction']}'];
    return dir == null ? '$speed' : '$dir $speed';
  }

  // Le SLF décrit chaque problème à part, sans texte général de stabilité.
  final details = {
    for (final p in problems)
      if (bulletinText(p['comment']) case final t when t.isNotEmpty) t,
  };
  return AvalancheBulletin(
    day: DateTime(last.year, last.month, last.day),
    published: _time(b['publicationTime']),
    lang: '${b['lang'] ?? 'fr'}',
    highlights: bulletinText(activity['highlights'] ?? b['highlights']),
    natural: bulletinText(mf['naturalAvalanches']),
    triggered: bulletinText(mf['triggeredAvalanches']),
    dangers: [
      for (final d in _maps(b['dangerRatings']))
        if (_levels['${d['mainValue']}'] case final level?)
          BulletinDanger(
            level,
            where: _elevation(d['elevation']),
            when: switch ('${d['validTimePeriod']}') {
              'earlier' => 'en début de journée',
              'later' => 'plus tard dans la journée',
              _ => '',
            },
          ),
    ],
    problems: [
      for (final p in problems)
        BulletinProblem(
          _problemNames['${p['problemType']}'] ?? 'Autre problème',
          where: _elevation(p['elevation']),
          aspects: _aspects(p['aspects']),
        ),
    ],
    aspects: _aspects(_map(mf['avalancheProneLocation'])['aspects']),
    stability: [
      bulletinText(activity['comment']),
      ...details,
    ].where((t) => t.isNotEmpty).join('\n\n'),
    snowpack: bulletinText(_map(b['snowpackStructure'])['comment']),
    weatherText: bulletinText(_map(b['weatherForecast'])['comment']),
    weather: [
      for (final f in _maps(weather['forecasts']))
        if (_time(f['time']) case final t?)
          BulletinWeather(t, _int(f['freezingLevel']), [
            for (final w in _maps(f['wind'])) wind(w),
          ]),
    ],
    windElevations: [
      if (weather['windElevations'] case final List l)
        for (final e in l) _int(e) ?? 0,
    ],
    freshSnow: [
      for (final d in _maps(fresh['days']))
        if ((_time(d['date']), _int(d['min']), _int(d['max'])) case (
          final t?,
          final lo,
          final hi?,
        ))
          BulletinFreshSnow(t, lo ?? hi, hi),
    ],
    freshSnowElevation: _int(fresh['elevation']),
    snowDepths: [
      for (final l in _maps(cover['levels']))
        if (_int(l['elevation']) case final e?)
          BulletinSnowDepth(e, _int(l['north']), _int(l['south'])),
    ],
    snowLimitNorth: _int(cover['limitNorth']),
    snowLimitSouth: _int(cover['limitSouth']),
    tendency: [
      for (final t in _maps(b['tendency'])) ...[
        bulletinText(t['highlights']),
        bulletinText(t['comment']),
      ],
    ].where((t) => t.isNotEmpty).join('\n'),
  );
}

/// Bulletin du massif [regionId] valable le [day], ou null s'il n'y est pas.
AvalancheBulletin? parseAvalancheBulletin(
  dynamic j,
  String regionId,
  DateTime day,
) {
  for (final b in _maps(_map(j)['bulletins'])) {
    if (!_maps(b['regions']).any((r) => r['regionID'] == regionId)) continue;
    final out = _parse(b);
    if (out != null && out.day == DateTime(day.year, day.month, day.day)) {
      return out;
    }
  }
  return null;
}

/// Adresses à essayer dans l'ordre : le bulletin le plus complet d'abord,
/// puis le fichier commun EAWS du jour.
List<Uri> avalancheBulletinSources(String regionId, DateTime day) {
  final d =
      '${day.year}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
  final file = avalancheRegionFile(regionId);
  return [
    if (_in(regionId, 'FR'))
      Uri.parse('$_camptocamp?region=$regionId&date=$d&lang=fr'),
    if (_in(regionId, 'CH'))
      Uri.https('aws.slf.ch', '/api/bulletin/caaml/fr/json'),
    if (avalancheEuregio(regionId))
      Uri.https(
        'avalanche.report',
        '/bulletins/latest/EUREGIO_fr_CAAMLv6.json',
      ),
    if (file != null)
      Uri.https('static.avalanche.report', '/eaws_bulletins/$d/$d-$file.json'),
  ];
}

final _cache = <Uri, (DateTime, dynamic)>{};

Future<dynamic> _get(Uri uri, http.Client? client) async {
  final hit = _cache[uri];
  if (hit != null &&
      DateTime.now().difference(hit.$1) < const Duration(minutes: 20)) {
    return hit.$2;
  }
  final res = await keptGet(
    Kept.avalanche,
    uri,
    () => (client?.get(uri) ?? http.get(uri)).timeout(
      const Duration(seconds: 15),
    ),
  );
  if (res.statusCode != 200) {
    throw Exception('${uri.host} a répondu ${res.statusCode}');
  }
  final j = jsonDecode(utf8.decode(res.bodyBytes));
  _cache[uri] = (DateTime.now(), j);
  return j;
}

/// Bulletin complet du massif pour ce jour. Null si aucun service ne l'a
/// publié ; une erreur si aucun n'a pu être joint.
Future<AvalancheBulletin?> fetchAvalancheBulletin(
  String regionId,
  DateTime day, {
  http.Client? client,
}) async {
  Object? error;
  var answered = false;
  for (final uri in avalancheBulletinSources(regionId, day)) {
    try {
      final b = parseAvalancheBulletin(await _get(uri, client), regionId, day);
      answered = true;
      if (b != null) return b;
    } catch (e) {
      error = e;
    }
  }
  if (!answered && error != null) throw error;
  return null;
}
