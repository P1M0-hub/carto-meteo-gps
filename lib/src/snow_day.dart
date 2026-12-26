import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'om_cache.dart';
import 'snow_type.dart';

/// Rappel affiché près du type de neige : l'estimation vaut pour le plat.
const snowAspectNote =
    'Neige à adapter selon l\'orientation : le sud dégèle plus tôt, le nord '
    'reste froid.';

/// Une période de la journée avec le même type de neige : de [from] h à
/// [to] h (non comprise).
class SnowSpan {
  const SnowSpan(this.type, this.from, this.to);
  final SnowType type;
  final int from;
  final int to;
}

/// Heures de sortie prises en compte : de 8 h à 17 h.
const snowDayStart = 8;
const snowDayEnd = 17;

/// Évolution de la neige le jour [day], de [from] h à [snowDayEnd] h. Une
/// période d'une seule heure est ignorée, sauf la moquette, qui est courte.
List<SnowSpan> snowDay(
  List<SnowHour> hours,
  DateTime day, {
  int from = snowDayStart,
}) {
  final raw = <SnowSpan>[];
  void add(List<SnowSpan> out, SnowSpan s) {
    // Une poudre ne baisse pas de niveau dans la journée parce qu'une chute
    // sort des 3 derniers jours : seul un nouveau niveau plus haut compte.
    final rank = powderRank(s.type);
    if (out.isNotEmpty &&
        (out.last.type == s.type ||
            (rank > 0 && rank <= powderRank(out.last.type)))) {
      out.last = SnowSpan(out.last.type, out.last.from, s.to);
    } else {
      out.add(s);
    }
  }

  for (var h = from; h < snowDayEnd; h++) {
    final type = snowTypeAt(
      hours,
      now: DateTime(day.year, day.month, day.day, h),
    );
    if (type != null) add(raw, SnowSpan(type, h, h + 1));
  }
  final out = <SnowSpan>[];
  for (final s in raw) {
    if (raw.length > 1 && s.to - s.from < 2 && s.type != SnowType.moquette) {
      continue;
    }
    add(out, s);
  }
  return out.isEmpty ? raw : out;
}

/// « Béton puis moquette puis soupe » ; avec [times], « Béton, puis moquette
/// vers 11 h, puis soupe vers 13 h ».
String describeSnowDay(List<SnowSpan> spans, {bool times = false}) => [
  for (final (i, s) in spans.indexed)
    if (i == 0)
      s.type.label
    else
      '${times ? ', ' : ' '}puis ${s.type.label.toLowerCase()}'
          '${times ? ' vers ${s.from} h' : ''}',
].join();

/// Type de neige en un point : maintenant, puis évolution d'aujourd'hui et de
/// demain.
class SnowTypeForecast {
  const SnowTypeForecast({
    required this.now,
    this.today = const [],
    this.tomorrow = const [],
  });
  final SnowType now;

  /// D'ici à la fin de la journée ; vide le soir.
  final List<SnowSpan> today;
  final List<SnowSpan> tomorrow;

  /// Périodes montrées dans la case : 3 au plus, aucune si la neige ne change
  /// pas dans la journée.
  List<SnowSpan> get changes =>
      today.length > 1 ? today.take(3).toList() : const [];

  /// Texte court de la case : évolution du jour, sinon type actuel.
  String get summary => changes.isEmpty ? now.label : describeSnowDay(changes);

  /// Types de [summary], dans l'ordre.
  List<SnowType> get summaryTypes =>
      changes.isEmpty ? [now] : [for (final s in changes) s.type];
}

/// Type de neige d'après une réponse d'Open-Meteo, null s'il manque des
/// données.
SnowTypeForecast? parseSnowForecast(Map<String, dynamic> j, {DateTime? now}) {
  final t0 = now ?? DateTime.now();
  final hours = parseSnowHours(j);
  final type = snowTypeAt(hours, now: t0);
  if (type == null) return null;
  return SnowTypeForecast(
    now: type,
    today: snowDay(hours, t0, from: math.max(snowDayStart, t0.hour)),
    tomorrow: snowDay(hours, DateTime(t0.year, t0.month, t0.day + 1)),
  );
}

/// Type de neige probable en [p], null s'il manque des données. Demande à
/// part de celle du météogramme (un appel), au modèle ECMWF à 9 km : ceux de
/// Météo-France ne donnent pas la température de la surface.
Future<SnowTypeForecast?> fetchSnowForecast(
  LatLng p, {
  http.Client? client,
}) async => parseSnowForecast(
  (await omFetch(
    points: [p],
    params: const {
      'hourly':
          'surface_temperature,temperature_2m,snowfall,rain,wind_gusts_10m',
      'timezone': 'auto',
      'past_days': '$snowTypeDays',
      'forecast_days': '2',
    },
    models: const ['ecmwf_ifs'],
    client: client,
  )).first,
);
