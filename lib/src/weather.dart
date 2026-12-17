import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Météo via Open-Meteo (gratuit, sans clé, usage non commercial).

/// Modèles proposés. L'identifiant est la valeur du paramètre `models`
/// d'Open-Meteo.
class WeatherModel {
  const WeatherModel(this.id, this.name, this.detail);
  final String id;
  final String name;
  final String detail;
}

const weatherModels = <WeatherModel>[
  WeatherModel(
    'best_match',
    'Automatique',
    'Open-Meteo choisit le meilleur modèle selon le lieu',
  ),
  WeatherModel(
    'meteofrance_arome_france',
    'AROME',
    'Météo-France · France et alentours · environ 2 jours',
  ),
  WeatherModel(
    'meteofrance_arome_france_hd',
    'AROME HD',
    'Météo-France · 1,5 km · environ 2 jours · moins de variables',
  ),
  WeatherModel(
    'meteoswiss_icon_ch1',
    'ICON-CH1',
    'MétéoSuisse · 1 km · Suisse et Alpes · environ 33 h',
  ),
  WeatherModel(
    'meteoswiss_icon_ch2',
    'ICON-CH2',
    'MétéoSuisse · 2 km · Suisse et Alpes · environ 5 jours',
  ),
  WeatherModel(
    'icon_d2',
    'ICON-D2',
    'DWD (Allemagne) · 2 km · Alpes et Europe centrale · environ 2 jours',
  ),
  WeatherModel(
    'italia_meteo_arpae_icon_2i',
    'ICON-2I',
    'ItaliaMeteo / ARPAE · 2 km · Italie et Alpes · environ 3 jours',
  ),
  WeatherModel(
    'geosphere_seamless',
    'GeoSphere',
    'GeoSphere Austria · 1 km (C-LAEF) puis ECMWF · Autriche · environ 7 jours',
  ),
  WeatherModel(
    'ecmwf_ifs',
    'ECMWF IFS',
    'Centre européen · 9 km · toute l\'Europe · environ 15 jours',
  ),
];

/// Modèles proposés dans les menus (bandeau, météogramme), choisis dans
/// les paramètres. Tous par défaut.
final enabledModelIds = ValueNotifier<Set<String>>({
  for (final m in weatherModels) m.id,
});

/// Modèles proposés, dans l'ordre de la liste.
List<WeatherModel> get enabledModels => [
  for (final m in weatherModels)
    if (enabledModelIds.value.contains(m.id) || m == selectedModel.value) m,
];

Future<void> setModelEnabled(String id, bool on) async {
  final s = {...enabledModelIds.value};
  on ? s.add(id) : s.remove(id);
  if (s.isEmpty) return; // au moins un modèle
  enabledModelIds.value = s;
  final p = await SharedPreferences.getInstance();
  await p.setStringList('enabledModels', s.toList());
}

/// Modèle choisi, partagé par la fiche du point, le météogramme et les
/// couches météo. Mémorisé entre deux lancements.
final selectedModel = ValueNotifier<WeatherModel>(weatherModels.first);

Future<void> loadSelectedModel() async {
  final p = await SharedPreferences.getInstance();
  if (p.getStringList('enabledModels') case final l?) {
    final known = {for (final m in weatherModels) m.id};
    final s = l.where(known.contains).toSet();
    if (s.isNotEmpty) enabledModelIds.value = s;
  }
  final id = p.getString('model');
  selectedModel.value = weatherModels.firstWhere(
    (m) => m.id == id,
    orElse: () => weatherModels.first,
  );
}

Future<void> setSelectedModel(WeatherModel m) async {
  selectedModel.value = m;
  final p = await SharedPreferences.getInstance();
  await p.setString('model', m.id);
}

class HourlyWeather {
  HourlyWeather({
    required this.time,
    required this.temperature,
    required this.apparentTemperature,
    required this.precipProbability,
    required this.precipitation,
    required this.weatherCode,
    required this.cloudCover,
    required this.windSpeed,
    required this.windDirection,
    required this.windGusts,
    required this.freezingLevel,
    required this.snowDepth,
    this.isDay,
    this.sunshine = double.nan,
    this.cloudLevels = const [],
    this.snowfall = double.nan,
    this.fromFallback = false,
  });
  final DateTime time;
  final double temperature;
  final double apparentTemperature;
  final double precipProbability;
  final double precipitation;
  final int? weatherCode;
  final double cloudCover;
  final double windSpeed;
  final double windDirection;
  final double windGusts;
  final double freezingLevel;
  final double snowDepth; // en mètres

  /// Jour (vrai) ou nuit, si le modèle le donne.
  final bool? isDay;

  /// Minutes de soleil dans l'heure (0 à 60).
  final double sunshine;

  /// Nébulosité (%) par niveau d'altitude, dans l'ordre de [cloudLevelsKm].
  final List<double> cloudLevels;

  /// Neige tombée dans l'heure (cm de neige fraîche), si le modèle la donne.
  final double snowfall;

  /// Heure prise dans la prévision Open-Meteo (« Automatique ») pour
  /// compléter un modèle plus court que 5 jours.
  final bool fromFallback;

  /// Vrai si le modèle donne au moins la température à cette heure.
  bool get hasData => !temperature.isNaN;

  /// Part des précipitations de l'heure tombée en neige (0 à 1).
  /// D'après la neige fraîche du modèle (1 cm ≈ 0,7 mm d'eau) ; à défaut,
  /// d'après le code météo, puis la température.
  double get snowShare {
    final p = precipitation;
    if (p.isNaN || p <= 0) return 0;
    if (!snowfall.isNaN) return math.min(1, snowfall * 0.7 / p);
    final c = weatherCode;
    if (c != null) {
      if ((c >= 71 && c <= 77) || c == 85 || c == 86) return 1;
      if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82) || c >= 95) return 0;
    }
    if (temperature.isNaN) return 0;
    return temperature <= 0 ? 1 : (temperature >= 2 ? 0 : 1 - temperature / 2);
  }

  /// Précipitations de l'heure tombées en neige (mm d'eau).
  double get snowWater =>
      precipitation.isNaN ? double.nan : precipitation * snowShare;

  HourlyWeather copyWith({double? freezingLevel, bool? fromFallback}) =>
      HourlyWeather(
        time: time,
        temperature: temperature,
        apparentTemperature: apparentTemperature,
        precipProbability: precipProbability,
        precipitation: precipitation,
        weatherCode: weatherCode,
        cloudCover: cloudCover,
        windSpeed: windSpeed,
        windDirection: windDirection,
        windGusts: windGusts,
        freezingLevel: freezingLevel ?? this.freezingLevel,
        snowDepth: snowDepth,
        isDay: isDay,
        sunshine: sunshine,
        cloudLevels: cloudLevels,
        snowfall: snowfall,
        fromFallback: fromFallback ?? this.fromFallback,
      );
}

class DailyWeather {
  DailyWeather(
    this.date,
    this.tMin,
    this.tMax,
    this.precipitation,
    this.weatherCode,
    this.freezingLevel,
  );
  final DateTime date;
  final double tMin;
  final double tMax;
  final double precipitation;
  final int? weatherCode;
  final double? freezingLevel;
}

class PointWeather {
  PointWeather({
    required this.model,
    required this.elevation,
    required this.hours,
    required this.daily,
    this.sunrises = const [],
    this.sunsets = const [],
    this.fallbackModel,
  });

  /// Modèle qui complète la prévision au-delà de l'échéance de [model]
  /// (ou qui fournit l'isotherme 0 °C quand [model] ne la donne pas).
  final WeatherModel? fallbackModel;

  /// Première heure prise dans [fallbackModel], s'il y en a.
  DateTime? get fallbackFrom {
    for (final x in hours) {
      if (x.fromFallback) return x.time;
    }
    return null;
  }

  /// Heures de lever et de coucher du soleil, jour par jour.
  final List<DateTime> sunrises;
  final List<DateTime> sunsets;

  final WeatherModel model;
  final double? elevation;

  /// Toutes les heures à partir de maintenant pour lesquelles le modèle
  /// donne des valeurs.
  final List<HourlyWeather> hours;
  final List<DailyWeather> daily;

  HourlyWeather? get now => hours.isEmpty ? null : hours.first;
}

double _d(dynamic v) => (v as num?)?.toDouble() ?? double.nan;

List<T> _col<T>(
  Map<String, dynamic> h,
  String k,
  T Function(dynamic) f,
  int n,
) => h[k] is List
    ? (h[k] as List).map(f).toList()
    : List<T>.generate(n, (_) => f(null));

/// Niveaux de pression du météogramme et leur altitude moyenne (km).
const cloudPressureLevels = [1000, 925, 850, 700, 600, 500, 400, 300];
const cloudLevelsKm = [0.1, 0.8, 1.5, 3.0, 4.2, 5.6, 7.2, 9.2];

final _hourlyVars = [
  'temperature_2m',
  'apparent_temperature',
  'precipitation_probability',
  'precipitation',
  'weather_code',
  'cloud_cover',
  'cloud_cover_low',
  'cloud_cover_mid',
  'cloud_cover_high',
  for (final l in cloudPressureLevels) 'cloud_cover_${l}hPa',
  'wind_speed_10m',
  'wind_direction_10m',
  'wind_gusts_10m',
  'freezing_level_height',
  'snow_depth',
  'snowfall',
  'is_day',
  'sunshine_duration',
].join(',');

/// Nébulosité par altitude : niveaux de pression si le modèle les donne,
/// sinon nuages bas (0-2 km), moyens (2-6 km) et hauts (6-10 km).
List<double> _cloudLevelsAt(
  List<List<double>> levels,
  List<double> low,
  List<double> mid,
  List<double> high,
  int i,
) {
  final byLevel = [for (final l in levels) l[i]];
  if (byLevel.any((v) => !v.isNaN)) return byLevel;
  if (low[i].isNaN && mid[i].isNaN && high[i].isNaN) return const [];
  return [
    for (final km in cloudLevelsKm)
      km < 2 ? low[i] : (km < 6 ? mid[i] : high[i]),
  ];
}

Future<Map<String, dynamic>> _get(Uri uri, http.Client? client) async {
  final c = client ?? http.Client();
  try {
    final res = await c.get(uri).timeout(const Duration(seconds: 20));
    if (res.statusCode == 429) {
      throw Exception('Open-Meteo : trop de demandes, réessayez plus tard');
    }
    if (res.statusCode != 200) {
      String reason = '';
      try {
        reason = (jsonDecode(res.body) as Map)['reason']?.toString() ?? '';
      } catch (_) {}
      throw Exception('Open-Meteo a répondu ${res.statusCode} $reason');
    }
    return {'_': jsonDecode(res.body)};
  } finally {
    if (client == null) c.close();
  }
}

/// Transforme la réponse JSON d'Open-Meteo pour un point.
PointWeather parsePointWeather(
  Map<String, dynamic> j,
  WeatherModel model, {
  DateTime? now,
}) {
  final h = j['hourly'] as Map<String, dynamic>;
  final times = (h['time'] as List).cast<String>();
  final n = times.length;
  final temp = _col(h, 'temperature_2m', _d, n);
  final app = _col(h, 'apparent_temperature', _d, n);
  final pp = _col(h, 'precipitation_probability', _d, n);
  final pr = _col(h, 'precipitation', _d, n);
  final wc = _col(h, 'weather_code', (v) => (v as num?)?.toInt(), n);
  final cc = _col(h, 'cloud_cover', _d, n);
  final ws = _col(h, 'wind_speed_10m', _d, n);
  final wd = _col(h, 'wind_direction_10m', _d, n);
  final wg = _col(h, 'wind_gusts_10m', _d, n);
  final fl = _col(h, 'freezing_level_height', _d, n);
  final sd = _col(h, 'snow_depth', _d, n);
  final sf = _col(h, 'snowfall', _d, n);
  final day = _col(h, 'is_day', (v) => v is num ? v != 0 : null, n);
  final sun = _col(h, 'sunshine_duration', _d, n);
  final low = _col(h, 'cloud_cover_low', _d, n);
  final mid = _col(h, 'cloud_cover_mid', _d, n);
  final high = _col(h, 'cloud_cover_high', _d, n);
  final levels = [
    for (final l in cloudPressureLevels) _col(h, 'cloud_cover_${l}hPa', _d, n),
  ];

  final start = (now ?? DateTime.now()).subtract(const Duration(hours: 1));
  final hours = <HourlyWeather>[];
  for (var i = 0; i < n; i++) {
    final t = DateTime.parse(times[i]);
    if (t.isBefore(start)) continue;
    final hw = HourlyWeather(
      time: t,
      temperature: temp[i],
      apparentTemperature: app[i],
      precipProbability: pp[i],
      precipitation: pr[i],
      weatherCode: wc[i],
      cloudCover: cc[i],
      windSpeed: ws[i],
      windDirection: wd[i],
      windGusts: wg[i],
      freezingLevel: fl[i],
      snowDepth: sd[i],
      isDay: day[i],
      sunshine: sun[i].isNaN ? double.nan : sun[i] / 60,
      cloudLevels: _cloudLevelsAt(levels, low, mid, high, i),
      snowfall: sf[i],
    );
    if (hw.hasData) hours.add(hw);
  }

  final d = j['daily'] as Map<String, dynamic>? ?? const {};
  List<DateTime> times0(String k) => [
    for (final v in (d[k] as List?) ?? const [])
      if (v is String) ?DateTime.tryParse(v),
  ];

  return PointWeather(
    model: model,
    elevation: (j['elevation'] as num?)?.toDouble(),
    hours: hours,
    daily: dailyFromHours(hours),
    sunrises: times0('sunrise'),
    sunsets: times0('sunset'),
  );
}

/// Résumé par jour, calculé à partir des heures.
List<DailyWeather> dailyFromHours(List<HourlyWeather> hours) {
  final byDay = <String, List<HourlyWeather>>{};
  for (final x in hours) {
    final k = '${x.time.year}-${x.time.month}-${x.time.day}';
    byDay.putIfAbsent(k, () => []).add(x);
  }
  final daily = <DailyWeather>[];
  for (final list in byDay.values) {
    if (list.length < 6) continue; // jour trop incomplet
    final temps = list.map((e) => e.temperature);
    final rs = list.map((e) => e.precipitation).where((v) => !v.isNaN);
    final rain = rs.isEmpty ? double.nan : rs.fold<double>(0, (a, b) => a + b);
    // Code le plus "fort" de la journée (6 h - 21 h).
    final codes = list
        .where((e) => e.time.hour >= 6 && e.time.hour <= 21)
        .map((e) => e.weatherCode)
        .whereType<int>();
    final fls = list
        .where((e) => e.time.hour >= 12 && e.time.hour <= 15)
        .map((e) => e.freezingLevel)
        .where((v) => !v.isNaN)
        .toList();
    daily.add(
      DailyWeather(
        DateTime(
          list.first.time.year,
          list.first.time.month,
          list.first.time.day,
        ),
        temps.reduce(math.min),
        temps.reduce(math.max),
        rain,
        codes.isEmpty ? null : codes.reduce(math.max),
        fls.isEmpty ? null : fls.reduce((a, b) => a + b) / fls.length,
      ),
    );
  }
  return daily;
}

/// Modèle qui complète les prévisions trop courtes : le choix automatique
/// d'Open-Meteo, qui va toujours à 5 jours.
WeatherModel get fallbackWeatherModel => weatherModels.first;

/// Vrai si [w] ne couvre pas 5 jours ou ne donne pas l'isotherme 0 °C.
bool needsFallback(PointWeather w, {DateTime? now}) {
  if (w.model.id == fallbackWeatherModel.id || w.hours.isEmpty) return false;
  final t0 = now ?? DateTime.now();
  final end = DateTime(t0.year, t0.month, t0.day + 5);
  return w.hours.last.time.isBefore(end.subtract(const Duration(hours: 2))) ||
      w.hours.any((x) => x.freezingLevel.isNaN);
}

/// Complète [main] avec [fb] : les heures après la fin de [main], et
/// l'isotherme 0 °C quand [main] ne la donne pas.
PointWeather mergeWithFallback(PointWeather main, PointWeather fb) {
  final byTime = {for (final x in fb.hours) x.time: x};
  final hours = [
    for (final x in main.hours)
      x.freezingLevel.isNaN && byTime[x.time] != null
          ? x.copyWith(freezingLevel: byTime[x.time]!.freezingLevel)
          : x,
  ];
  final last = main.hours.isEmpty ? null : main.hours.last.time;
  var added = false;
  for (final x in fb.hours) {
    if (last == null || x.time.isAfter(last)) {
      hours.add(x.copyWith(fromFallback: true));
      added = true;
    }
  }
  final usedFl =
      main.hours.any((x) => x.freezingLevel.isNaN) &&
      fb.hours.any((x) => !x.freezingLevel.isNaN);
  return PointWeather(
    model: main.model,
    elevation: main.elevation,
    hours: hours,
    daily: dailyFromHours(hours),
    sunrises: main.sunrises.length >= fb.sunrises.length
        ? main.sunrises
        : fb.sunrises,
    sunsets: main.sunsets.length >= fb.sunsets.length
        ? main.sunsets
        : fb.sunsets,
    fallbackModel: added || usedFl ? fb.model : null,
  );
}

Future<PointWeather> fetchWeather(
  LatLng p, {
  WeatherModel? model,
  http.Client? client,
}) async {
  final m = model ?? selectedModel.value;
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': p.latitude.toStringAsFixed(4),
    'longitude': p.longitude.toStringAsFixed(4),
    'hourly': _hourlyVars,
    'daily': 'sunrise,sunset',
    'models': m.id,
    'timezone': 'auto',
    'forecast_days': '5',
  });
  final j = (await _get(uri, client))['_'] as Map<String, dynamic>;
  final w = parsePointWeather(j, m);
  if (w.hours.isEmpty) {
    throw Exception(
      'Le modèle ${m.name} ne couvre pas ce lieu. '
      'Choisissez un autre modèle.',
    );
  }
  if (!needsFallback(w)) return w;
  // Modèle trop court (AROME, ICON-CH1…) : on complète jusqu'à 5 jours.
  try {
    final fb = await fetchWeather(
      p,
      model: fallbackWeatherModel,
      client: client,
    );
    return mergeWithFallback(w, fb);
  } catch (_) {
    return w; // sans réseau ou refus : la prévision du modèle seule
  }
}

// ---------------------------------------------------------------------------
// Grille pour les couches météo de la carte.

enum WeatherField {
  temperature('Température', '°C'),
  precipitation('Précipitations', 'mm/h'),
  cloudCover('Nébulosité', '%'),
  snowDepth('Hauteur de neige', 'cm'),
  wind('Vent', 'km/h'),
  sunshine('Ensoleillement journalier', '%'),
  freshSnow('Neige fraîche', 'cm/jour'),
  relativeSnow('Neige relative', '%'),
  pressure('Isobares', 'hPa'),
  thunder('Orages', 'J/kg');

  const WeatherField(this.label, this.unit);
  final String label;
  final String unit;
}

class GridCell {
  GridCell(this.center, this.values, this.windDir, {this.layers = const []});
  final LatLng center;

  /// Valeur par heure (NaN si absente).
  final List<double> values;
  final List<double> windDir;

  /// Nébulosité : nuages bas, moyens et hauts (%), heure par heure.
  /// Orages : une seule liste, le code météo WMO (95 à 99 = orage prévu).
  final List<List<double>> layers;
}

class WeatherGrid {
  WeatherGrid({
    required this.field,
    required this.model,
    required this.times,
    required this.cells,
    required this.dLat,
    required this.dLon,
  });
  final WeatherField field;
  final WeatherModel model;
  final List<DateTime> times;
  final List<GridCell> cells;
  final double dLat;
  final double dLon;
}

String _varFor(WeatherField f) => switch (f) {
  WeatherField.temperature => 'temperature_2m',
  WeatherField.precipitation => 'precipitation',
  WeatherField.cloudCover =>
    'cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high',
  WeatherField.snowDepth => 'snow_depth',
  WeatherField.wind => 'wind_speed_10m,wind_direction_10m',
  WeatherField.sunshine => 'sunshine_duration',
  WeatherField.freshSnow => 'snowfall_sum',
  WeatherField.relativeSnow => 'snow_depth',
  WeatherField.pressure => 'pressure_msl',
  WeatherField.thunder => 'cape,weather_code',
};

/// Récupère une grille de [cols] x [rows] points couvrant la zone visible.
Future<WeatherGrid> fetchWeatherGrid({
  required LatLng southWest,
  required LatLng northEast,
  required WeatherField field,
  WeatherModel? model,
  int cols = 10,
  int rows = 8,
  http.Client? client,
}) async {
  final m = model ?? selectedModel.value;
  final dLat = (northEast.latitude - southWest.latitude) / rows;
  final dLon = (northEast.longitude - southWest.longitude) / cols;
  final centers = <LatLng>[
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < cols; c++)
        LatLng(
          southWest.latitude + dLat * (r + 0.5),
          southWest.longitude + dLon * (c + 0.5),
        ),
  ];
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': centers.map((p) => p.latitude.toStringAsFixed(3)).join(','),
    'longitude': centers.map((p) => p.longitude.toStringAsFixed(3)).join(','),
    'hourly': _varFor(field),
    'models': m.id,
    'timezone': 'auto',
    'forecast_days': '3',
  });
  final body = (await _get(uri, client))['_'];
  final list = body is List ? body : [body];

  final now = DateTime.now().subtract(const Duration(hours: 1));
  List<DateTime>? times;
  List<int>? keep;
  final cells = <GridCell>[];
  for (var i = 0; i < list.length && i < centers.length; i++) {
    final h =
        (list[i] as Map<String, dynamic>)['hourly'] as Map<String, dynamic>;
    final t = (h['time'] as List).cast<String>();
    if (times == null) {
      keep = [
        for (var k = 0; k < t.length; k++)
          if (!DateTime.parse(t[k]).isBefore(now)) k,
      ];
      times = [for (final k in keep) DateTime.parse(t[k])];
    }
    final key = switch (field) {
      WeatherField.wind => 'wind_speed_10m',
      WeatherField.cloudCover => 'cloud_cover',
      WeatherField.thunder => 'cape',
      _ => _varFor(field),
    };
    final raw = (h[key] as List?) ?? const [];
    final dir = (h['wind_direction_10m'] as List?) ?? const [];
    double at(List l, int k) => k < l.length ? _d(l[k]) : double.nan;
    var values = [for (final k in keep!) at(raw, k)];
    if (field == WeatherField.snowDepth) {
      values = values.map((v) => v * 100).toList(); // m -> cm
    }
    final layers = field == WeatherField.thunder
        ? [
            [
              for (final k in keep)
                at((h['weather_code'] as List?) ?? const [], k),
            ],
          ]
        : field != WeatherField.cloudCover
        ? const <List<double>>[]
        : [
            for (final v in [
              'cloud_cover_low',
              'cloud_cover_mid',
              'cloud_cover_high',
            ])
              [for (final k in keep) at((h[v] as List?) ?? const [], k)],
          ];
    cells.add(
      GridCell(centers[i], values, [
        for (final k in keep) at(dir, k),
      ], layers: layers),
    );
  }
  // Retire les heures finales sans aucune donnée (fin de l'échéance du modèle).
  var last = (times ?? const []).length;
  while (last > 0 && cells.every((c) => c.values[last - 1].isNaN)) {
    last--;
  }
  return WeatherGrid(
    field: field,
    model: m,
    times: (times ?? const <DateTime>[]).sublist(0, last),
    cells: [
      for (final c in cells)
        GridCell(
          c.center,
          c.values.sublist(0, last),
          c.windDir.sublist(0, last),
          layers: [for (final l in c.layers) l.sublist(0, last)],
        ),
    ],
    dLat: dLat,
    dLon: dLon,
  );
}

/// Codes météo WMO -> (emoji, libellé).
(String, String) describeWeatherCode(int? code) => switch (code) {
  0 => ('☀️', 'Ciel clair'),
  1 => ('🌤️', 'Peu nuageux'),
  2 => ('⛅', 'Partiellement nuageux'),
  3 => ('☁️', 'Couvert'),
  45 || 48 => ('🌫️', 'Brouillard'),
  51 || 53 || 55 => ('🌦️', 'Bruine'),
  56 || 57 => ('🌧️', 'Bruine verglaçante'),
  61 => ('🌧️', 'Pluie faible'),
  63 => ('🌧️', 'Pluie'),
  65 => ('🌧️', 'Pluie forte'),
  66 || 67 => ('🌧️', 'Pluie verglaçante'),
  71 => ('🌨️', 'Neige faible'),
  73 => ('🌨️', 'Neige'),
  75 => ('❄️', 'Neige forte'),
  77 => ('🌨️', 'Grains de neige'),
  80 || 81 || 82 => ('🌦️', 'Averses'),
  85 || 86 => ('🌨️', 'Averses de neige'),
  95 => ('⛈️', 'Orage'),
  96 || 99 => ('⛈️', 'Orage avec grêle'),
  _ => ('❔', 'Non fourni par ce modèle'),
};

String windDirectionName(double deg) {
  if (deg.isNaN) return '';
  const names = ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO'];
  return names[((deg % 360) / 45).round() % 8];
}
