import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'spot_server.dart';

/// Stations automatiques IMIS du SLF (Suisse) : hauteur de neige mesurée.
/// API publique measurement-api.slf.ch, données CC BY 4.0.

const slfAttribution = 'Stations : SLF (CC BY 4.0)';
const _api = 'https://measurement-api.slf.ch/public/api/imis';

class SlfStation {
  SlfStation({
    required this.code,
    required this.label,
    required this.position,
    required this.elevation,
    required this.days,
  });
  final String code;
  final String label;
  final LatLng position;
  final double elevation;

  /// Mesures journalières, la plus récente en dernier.
  final List<SlfDay> days;

  SlfDay? get last => days.isEmpty ? null : days.last;
}

class SlfDay {
  SlfDay(this.date, this.snowHeight, this.newSnow);
  final DateTime date;

  /// Hauteur de neige (cm) et neige fraîche sur 24 h (cm), NaN si absentes.
  final double snowHeight;
  final double newSnow;
}

double _n(dynamic v) => v is num ? v.toDouble() : double.nan;

/// Assemble les stations (liste du SLF) et les mesures journalières.
List<SlfStation> parseSlf(List<dynamic> stations, List<dynamic> daily) {
  final byCode = <String, List<SlfDay>>{};
  for (final d in daily) {
    if (d is! Map) continue;
    final code = d['station_code'];
    final date = DateTime.tryParse('${d['measure_date']}');
    if (code is! String || date == null) continue;
    byCode
        .putIfAbsent(code, () => [])
        .add(SlfDay(date, _n(d['HS']), _n(d['HN_1D'])));
  }
  final out = <SlfStation>[];
  for (final s in stations) {
    if (s is! Map) continue;
    final code = s['code'];
    final lat = s['lat'], lon = s['lon'];
    if (code is! String || lat is! num || lon is! num) continue;
    // Seules les stations de neige mesurent une hauteur sur terrain plat.
    if (s['type'] != 'SNOW_FLAT') continue;
    final days = (byCode[code] ?? [])..sort((a, b) => a.date.compareTo(b.date));
    if (days.isEmpty) continue;
    out.add(
      SlfStation(
        code: code,
        label: '${s['label'] ?? code}',
        position: LatLng(lat.toDouble(), lon.toDouble()),
        elevation: _n(s['elevation']),
        days: days,
      ),
    );
  }
  return out;
}

List<SlfStation>? _cache;
DateTime? _cacheAt;

/// Vrai si les stations peuvent être chargées : toujours dans l'appli, et
/// dans la version web seulement via le serveur Spot (l'API du SLF n'envoie
/// pas d'en-têtes CORS).
bool get slfAvailable => !kIsWeb || serverHas('slf');

/// Stations avec leurs 7 derniers jours (gardées 1 h en mémoire).
Future<List<SlfStation>> fetchSlfStations({http.Client? client}) async {
  if (_cache != null &&
      DateTime.now().difference(_cacheAt!) < const Duration(hours: 1)) {
    return _cache!;
  }
  final c = client ?? http.Client();
  Future<List<dynamic>> get(String path, [Map<String, String>? q]) async {
    final uri = serverHas('slf')
        ? serverUri('slf', {'path': path, ...?q})
        : Uri.parse('$_api/$path').replace(queryParameters: q);
    final res = await c.get(uri).timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) {
      throw Exception('SLF a répondu ${res.statusCode}');
    }
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    return j is List ? j : const [];
  }

  final r = await Future.wait([
    get('stations'),
    get('daily-snow', {'period_in_days': '7'}),
  ]);
  _cache = parseSlf(r[0], r[1]);
  _cacheAt = DateTime.now();
  return _cache!;
}

/// Petit drapeau suisse, aux proportions officielles de la croix.
class SwissFlag extends StatelessWidget {
  const SwissFlag({super.key, this.size = 14});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    color: const Color(0xFFDA291C),
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (final (w, h) in const [(20 / 32, 6 / 32), (6 / 32, 20 / 32)])
          Container(width: size * w, height: size * h, color: Colors.white),
      ],
    ),
  );
}
