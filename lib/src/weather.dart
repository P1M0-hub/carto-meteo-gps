import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'om_cache.dart';

/// Météo via Open-Meteo (gratuit, sans clé, usage non commercial).

/// Modèles proposés. L'identifiant est la valeur du paramètre `models`
/// d'Open-Meteo.
class WeatherModel {
  const WeatherModel(
    this.id,
    this.name,
    this.detail, {
    this.km = 99,
    this.chain = const [],
  });
  final String id;
  final String name;
  final String detail;

  /// Maille du modèle (km), pour classer du plus précis au moins précis.
  final double km;

  /// Modèles compilés (mode Pimotatique ou Automatique), du plus précis au
  /// moins précis. Vide pour un modèle simple.
  final List<String> chain;

  bool get isCompiled => chain.isNotEmpty;

  /// Modèles à demander à Open-Meteo.
  List<String> get requestModels => isCompiled ? chain : [id];
}

const weatherModels = <WeatherModel>[
  WeatherModel(
    'best_match',
    'Open-Meteo auto',
    'Open-Meteo choisit le meilleur modèle selon le lieu',
    km: 50,
  ),
  WeatherModel(
    'meteofrance_arome_france_hd',
    'AROME HD',
    'Météo-France · 1,3 km · environ 2 jours · moins de variables',
    km: 1.3,
  ),
  WeatherModel(
    'meteofrance_arome_france',
    'AROME',
    'Météo-France · 2,5 km · France et alentours · environ 2 jours',
    km: 2.5,
  ),
  WeatherModel(
    'meteofrance_arpege_europe',
    'ARPEGE',
    'Météo-France · 11 km · Europe · environ 4 jours',
    km: 11,
  ),
  WeatherModel(
    'meteoswiss_icon_ch1',
    'ICON-CH1',
    'MétéoSuisse · 1 km · Suisse et Alpes · environ 33 h',
    km: 1,
  ),
  WeatherModel(
    'meteoswiss_icon_ch2',
    'ICON-CH2',
    'MétéoSuisse · 2 km · Suisse et Alpes · environ 5 jours',
    km: 2,
  ),
  WeatherModel(
    'icon_d2',
    'ICON-D2',
    'DWD (Allemagne) · 2 km · Alpes et Europe centrale · environ 2 jours',
    km: 2.2,
  ),
  WeatherModel(
    'icon_eu',
    'ICON-EU',
    'DWD (Allemagne) · 7 km · Europe · environ 5 jours',
    km: 7,
  ),
  WeatherModel(
    'italia_meteo_arpae_icon_2i',
    'ICON-2I',
    'ItaliaMeteo / ARPAE · 2 km · Italie et Alpes · environ 3 jours',
    km: 2.2,
  ),
  WeatherModel(
    'geosphere_seamless',
    'GeoSphere',
    'GeoSphere Austria · 1 km (C-LAEF) puis ECMWF · Autriche · environ 7 jours',
    km: 1,
  ),
  WeatherModel(
    'metno_nordic',
    'MET Nordic',
    'MET Norway · 1 km · Norvège, Suède, Finlande · environ 2,5 jours',
    km: 1,
  ),
  WeatherModel(
    'ecmwf_ifs',
    'ECMWF IFS',
    'Centre européen · 9 km · toute l\'Europe · environ 15 jours',
    km: 9,
  ),
  WeatherModel(
    'ecmwf_aifs025_single',
    'ECMWF AIFS',
    'Centre européen, modèle IA · 25 km · monde · environ 15 jours',
    km: 25,
  ),
];

// ---------------------------------------------------------------------------
// Modes de choix des modèles.

/// Données brutes : un modèle, complété par Open-Meteo. Automatique : les
/// modèles cochés, compilés du plus précis au moins précis. Pimotatique :
/// les modèles du pays choisi, compilés de la même façon.
enum ModelMode {
  raw('Données brutes', 'Un modèle au choix, complété par Open-Meteo'),
  auto('Automatique', 'Les modèles cochés, du plus précis au moins précis'),
  pimo(
    'Pimotatique',
    'Les modèles du pays choisi, du plus précis au moins précis',
  );

  const ModelMode(this.label, this.detail);
  final String label;
  final String detail;
}

/// Pays du mode Pimotatique : modèles du plus précis au moins précis.
class ModelCountry {
  const ModelCountry(this.code, this.name, this.chain);
  final String code;
  final String name;
  final List<String> chain;

  WeatherModel get model => WeatherModel(
    'pimo_$code',
    'Pimotatique $name',
    chain.map((id) => modelById(id).name).join(' → '),
    km: modelById(chain.first).km,
    chain: chain,
  );
}

const modelCountries = <ModelCountry>[
  ModelCountry('fr', 'France', [
    'meteofrance_arome_france_hd',
    'meteofrance_arome_france',
    'meteofrance_arpege_europe',
    'ecmwf_ifs',
  ]),
  ModelCountry('ch', 'Suisse', [
    'meteoswiss_icon_ch1',
    'meteoswiss_icon_ch2',
    'ecmwf_ifs',
  ]),
  ModelCountry('it', 'Italie', [
    'italia_meteo_arpae_icon_2i',
    'icon_eu',
    'ecmwf_ifs',
  ]),
  ModelCountry('at', 'Autriche', [
    'geosphere_seamless',
    'icon_d2',
    'icon_eu',
    'ecmwf_ifs',
  ]),
  ModelCountry('no', 'Norvège', ['metno_nordic', 'icon_eu', 'ecmwf_ifs']),
];

/// Modèle simple ou compilé d'après son identifiant (Open-Meteo auto si
/// inconnu).
WeatherModel modelById(String id) {
  for (final m in weatherModels) {
    if (m.id == id) return m;
  }
  for (final c in modelCountries) {
    if ('pimo_${c.code}' == id) return c.model;
  }
  if (id == autoModelId) return autoModel;
  return weatherModels.first;
}

const autoModelId = 'auto_compiled';

/// Mode Automatique : les modèles cochés, du plus précis au moins précis,
/// Open-Meteo auto en dernier pour combler ce qui manque.
WeatherModel get autoModel {
  final ids = [
    for (final m in weatherModels)
      if (m.id != 'best_match' && enabledModelIds.value.contains(m.id)) m,
  ]..sort((a, b) => a.km.compareTo(b.km));
  final chain = [for (final m in ids) m.id, 'best_match'];
  return WeatherModel(
    autoModelId,
    'Automatique',
    '${ids.length} modèles cochés, du plus précis au moins précis',
    km: ids.isEmpty ? 50 : ids.first.km,
    chain: chain,
  );
}

final modelMode = ValueNotifier<ModelMode>(ModelMode.pimo);

/// Pays proposés en mode Pimotatique (cochés dans les paramètres).
final enabledCountries = ValueNotifier<Set<String>>({
  for (final c in modelCountries) c.code,
});

/// Modèles (simples) cochés : proposés en mode Données brutes, compilés en
/// mode Automatique. Tous par défaut.
final enabledModelIds = ValueNotifier<Set<String>>({
  for (final m in weatherModels) m.id,
});

/// Choix proposés dans les menus (bandeau, météogramme) selon le mode.
List<WeatherModel> get enabledModels => switch (modelMode.value) {
  ModelMode.pimo => [
    for (final c in modelCountries)
      if (enabledCountries.value.contains(c.code) ||
          selectedModel.value.id == 'pimo_${c.code}')
        c.model,
  ],
  ModelMode.auto => [autoModel],
  ModelMode.raw => [
    for (final m in weatherModels)
      if (enabledModelIds.value.contains(m.id) ||
          m.id == selectedModel.value.id)
        m,
  ],
};

Future<void> setModelEnabled(String id, bool on) async {
  final s = {...enabledModelIds.value};
  on ? s.add(id) : s.remove(id);
  if (s.isEmpty) return; // au moins un modèle
  enabledModelIds.value = s;
  final p = await SharedPreferences.getInstance();
  await p.setStringList('enabledModels', s.toList());
  if (modelMode.value == ModelMode.auto) selectedModel.value = autoModel;
}

Future<void> setCountryEnabled(String code, bool on) async {
  final s = {...enabledCountries.value};
  on ? s.add(code) : s.remove(code);
  if (s.isEmpty) return; // au moins un pays
  enabledCountries.value = s;
  final p = await SharedPreferences.getInstance();
  await p.setStringList('enabledCountries', s.toList());
  final cur = selectedModel.value.id;
  if (modelMode.value == ModelMode.pimo &&
      cur.startsWith('pimo_') &&
      !s.contains(cur.substring(5))) {
    await setSelectedModel(enabledModels.first);
  }
}

/// Change de mode et choisit un modèle cohérent avec ce mode.
Future<void> setModelMode(ModelMode mode) async {
  modelMode.value = mode;
  final p = await SharedPreferences.getInstance();
  await p.setString('modelMode', mode.name);
  final last = p.getString('model_${mode.name}');
  final choices = enabledModels;
  final m = choices.firstWhere(
    (m) => m.id == last,
    orElse: () => choices.first,
  );
  await setSelectedModel(m);
}

/// Modèle choisi, partagé par la fiche du point, le météogramme et les
/// couches météo. Mémorisé entre deux lancements.
final selectedModel = ValueNotifier<WeatherModel>(modelCountries.first.model);

Future<void> loadSelectedModel() async {
  final p = await SharedPreferences.getInstance();
  if (p.getStringList('enabledModels') case final l?) {
    final known = {for (final m in weatherModels) m.id};
    final s = l.where(known.contains).toSet();
    // Les nouveaux modèles sont cochés d'office.
    for (final m in const [
      'meteofrance_arpege_europe',
      'icon_eu',
      'ecmwf_aifs025_single',
      'metno_nordic',
    ]) {
      if (!(p.getBool('seen_$m') ?? false)) {
        s.add(m);
        await p.setBool('seen_$m', true);
      }
    }
    if (s.isNotEmpty) enabledModelIds.value = s;
  }
  if (p.getStringList('enabledCountries') case final l?) {
    final known = {for (final c in modelCountries) c.code};
    final s = l.where(known.contains).toSet();
    if (s.isNotEmpty) enabledCountries.value = s;
  }
  modelMode.value = ModelMode.values.firstWhere(
    (m) => m.name == p.getString('modelMode'),
    orElse: () => ModelMode.pimo,
  );
  final id = p.getString('model_${modelMode.value.name}');
  final choices = enabledModels;
  selectedModel.value = choices.firstWhere(
    (m) => m.id == id,
    orElse: () => choices.first,
  );
}

Future<void> setSelectedModel(WeatherModel m) async {
  selectedModel.value = m;
  final p = await SharedPreferences.getInstance();
  await p.setString('model_${modelMode.value.name}', m.id);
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
    this.modelSnowShare = double.nan,
    this.rain = double.nan,
    this.showers = double.nan,
    this.fromFallback = false,
    this.source,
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

  /// Part de neige déjà calculée (prévision compilée de plusieurs modèles),
  /// NaN si elle se déduit de [snowfall] et [precipitation].
  final double modelSnowShare;

  /// Pluie continue et averses de l'heure (mm), si le modèle les sépare.
  final double rain;
  final double showers;

  /// Heure prise dans un autre modèle que le premier (prévision complétée).
  final bool fromFallback;

  /// Nom du modèle qui fournit cette heure (sa température).
  final String? source;

  /// Vrai si le modèle donne au moins la température à cette heure.
  bool get hasData => !temperature.isNaN;

  /// Part des précipitations de l'heure tombée en neige (0 à 1).
  /// D'après la neige fraîche du modèle ([snowCmPerMm]) ; à défaut,
  /// d'après le code météo, puis la température.
  double get snowShare {
    final p = precipitation;
    if (p.isNaN || p <= 0) return 0;
    if (!modelSnowShare.isNaN) return modelSnowShare;
    if (!snowfall.isNaN) return precipSnowShare(p, snowfall);
    final c = weatherCode;
    if (c != null) {
      if ((c >= 71 && c <= 77) || c == 85 || c == 86) return 1;
      if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82) || c >= 95) return 0;
    }
    return snowShareFromTemperature(temperature);
  }

  /// Précipitations de l'heure tombées en neige (mm d'eau).
  double get snowWater =>
      precipitation.isNaN ? double.nan : precipitation * snowShare;

  /// Pluie continue (mm) : la pluie du modèle, ou à défaut les
  /// précipitations qui ne sont ni neige ni averses.
  double get rainWater {
    if (precipitation.isNaN) return double.nan;
    if (!rain.isNaN) return rain;
    final sh = showers.isNaN ? 0.0 : showers;
    final sn = snowWater.isNaN ? 0.0 : snowWater;
    return math.max(0, precipitation - sh - sn);
  }

  /// Averses (mm), 0 si le modèle ne les donne pas à part.
  double get showerWater => showers.isNaN ? 0 : showers;

  HourlyWeather copyWith({
    double? freezingLevel,
    bool? fromFallback,
    String? source,
  }) => HourlyWeather(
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
    modelSnowShare: modelSnowShare,
    rain: rain,
    showers: showers,
    fromFallback: fromFallback ?? this.fromFallback,
    source: source ?? this.source,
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
    this.freshSnow3d = double.nan,
  });

  /// Neige fraîche tombée sur les 72 dernières heures (cm), NaN si inconnue.
  final double freshSnow3d;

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

  /// Neige fraîche prévue sur les 72 prochaines heures (cm), NaN si la
  /// prévision couvre moins de 2 jours. Sans neige fraîche du modèle, elle
  /// est déduite des précipitations ([snowCmPerMm]).
  double freshSnowNext3d({DateTime? now}) {
    final t0 = now ?? DateTime.now();
    final end = t0.add(const Duration(hours: 72));
    var cm = 0.0;
    var n = 0;
    for (final x in hours) {
      if (!x.time.isAfter(t0) || x.time.isAfter(end)) continue;
      final v = x.snowfall.isNaN ? x.snowWater * snowCmPerMm : x.snowfall;
      if (v.isNaN) continue;
      cm += v;
      n++;
    }
    return n >= 48 ? cm : double.nan;
  }

  /// Modèles utilisés, dans l'ordre : (première heure, nom du modèle).
  List<(DateTime, String)> get segments {
    final out = <(DateTime, String)>[];
    for (final x in hours) {
      final s = x.source ?? model.name;
      if (out.isEmpty || out.last.$2 != s) out.add((x.time, s));
    }
    return out;
  }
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
  'rain',
  'showers',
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
  final rn = _col(h, 'rain', _d, n);
  final sh = _col(h, 'showers', _d, n);
  final day = _col(h, 'is_day', (v) => v is num ? v != 0 : null, n);
  final sun = _col(h, 'sunshine_duration', _d, n);
  final low = _col(h, 'cloud_cover_low', _d, n);
  final mid = _col(h, 'cloud_cover_mid', _d, n);
  final high = _col(h, 'cloud_cover_high', _d, n);
  final levels = [
    for (final l in cloudPressureLevels) _col(h, 'cloud_cover_${l}hPa', _d, n),
  ];

  final t0 = now ?? DateTime.now();
  final start = t0.subtract(const Duration(hours: 1));
  final from3d = t0.subtract(const Duration(hours: 72));
  var fresh = 0.0;
  var freshHours = 0;
  final hours = <HourlyWeather>[];
  for (var i = 0; i < n; i++) {
    final t = DateTime.parse(times[i]);
    // Cumul de neige fraîche des 3 derniers jours (heures passées).
    if (t.isAfter(from3d) && !t.isAfter(t0) && !sf[i].isNaN) {
      fresh += sf[i];
      freshHours++;
    }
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
      rain: rn[i],
      showers: sh[i],
      source: model.name,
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
    // Au moins 2 jours d'heures passées pour que le cumul ait un sens.
    freshSnow3d: freshHours >= 48 ? fresh : double.nan,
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
    freshSnow3d: main.freshSnow3d.isNaN ? fb.freshSnow3d : main.freshSnow3d,
  );
}

/// Paramètres de la requête d'un point (météogramme, fiche).
Map<String, String> get _pointParams => {
  'hourly': _hourlyVars,
  'daily': 'sunrise,sunset',
  'timezone': 'auto',
  'forecast_days': '5',
  // 3 jours passés : cumul de neige fraîche (fiche du point).
  'past_days': '3',
};

/// Réponse Open-Meteo à plusieurs modèles : chaque variable porte le
/// suffixe `_<modèle>`. Renvoie une réponse par modèle, sans suffixe.
Map<String, Map<String, dynamic>> splitModels(
  Map<String, dynamic> j,
  List<String> models,
) {
  if (models.length == 1) return {models.first: j};
  // Les identifiants les plus longs d'abord (arome_france_hd avant
  // arome_france).
  final byLength = [...models]..sort((a, b) => b.length.compareTo(a.length));
  Map<String, Map<String, dynamic>> part(Map<String, dynamic>? src) {
    final out = {
      for (final m in models) m: <String, dynamic>{'time': src?['time']},
    };
    if (src == null) return out;
    for (final e in src.entries) {
      if (e.key == 'time') continue;
      final m = byLength.where((m) => e.key.endsWith('_$m')).firstOrNull;
      if (m == null) {
        // Variable commune à tous les modèles.
        for (final o in out.values) {
          o.putIfAbsent(e.key, () => e.value);
        }
      } else {
        out[m]![e.key.substring(0, e.key.length - m.length - 1)] = e.value;
      }
    }
    return out;
  }

  final hourly = part(j['hourly'] as Map<String, dynamic>?);
  final daily = part(j['daily'] as Map<String, dynamic>?);
  return {
    for (final m in models)
      m: {'elevation': j['elevation'], 'hourly': hourly[m], 'daily': daily[m]},
  };
}

double _first(Iterable<double> vs) =>
    vs.firstWhere((v) => !v.isNaN, orElse: () => double.nan);

/// Compile plusieurs prévisions, de la plus précise à la moins précise :
/// pour chaque heure et chaque variable, la valeur du premier modèle qui la
/// donne.
PointWeather mergeChain(WeatherModel model, List<PointWeather> ws) {
  final times = <DateTime>{
    for (final w in ws)
      for (final x in w.hours) x.time,
  }.toList()..sort();
  final byTime = [
    for (final w in ws) {for (final x in w.hours) x.time: x},
  ];
  final first = ws.isEmpty ? null : ws.first.model.name;
  final hours = <HourlyWeather>[];
  for (final t in times) {
    final xs = [for (final m in byTime) ?m[t]];
    double f(double Function(HourlyWeather) g) => _first(xs.map(g));
    final src = xs.firstWhere(
      (x) => !x.temperature.isNaN,
      orElse: () => xs.first,
    );
    hours.add(
      HourlyWeather(
        time: t,
        temperature: f((x) => x.temperature),
        apparentTemperature: f((x) => x.apparentTemperature),
        precipProbability: f((x) => x.precipProbability),
        precipitation: f((x) => x.precipitation),
        weatherCode: xs.map((x) => x.weatherCode).nonNulls.firstOrNull,
        cloudCover: f((x) => x.cloudCover),
        windSpeed: f((x) => x.windSpeed),
        windDirection: f((x) => x.windDirection),
        windGusts: f((x) => x.windGusts),
        freezingLevel: f((x) => x.freezingLevel),
        snowDepth: f((x) => x.snowDepth),
        isDay: xs.map((x) => x.isDay).nonNulls.firstOrNull,
        sunshine: f((x) => x.sunshine),
        cloudLevels: xs
            .map((x) => x.cloudLevels)
            .firstWhere((l) => l.any((v) => !v.isNaN), orElse: () => const []),
        snowfall: f((x) => x.snowfall),
        // Neige et précipitations du même modèle : AROME HD donne les
        // précipitations sans la neige, et celle d'un autre modèle ne
        // correspond pas à la même quantité d'eau.
        modelSnowShare: f(
          (x) => x.precipitation > 0 && !x.snowfall.isNaN
              ? x.snowShare
              : double.nan,
        ),
        // Pluie et averses du même modèle que les précipitations.
        rain: xs
            .firstWhere((x) => !x.precipitation.isNaN, orElse: () => src)
            .rain,
        showers: xs
            .firstWhere((x) => !x.precipitation.isNaN, orElse: () => src)
            .showers,
        source: src.source,
        fromFallback: src.source != first,
      ),
    );
  }
  final sr = ws
      .map((w) => w.sunrises)
      .fold<List<DateTime>>(const [], (a, b) => b.length > a.length ? b : a);
  final ss = ws
      .map((w) => w.sunsets)
      .fold<List<DateTime>>(const [], (a, b) => b.length > a.length ? b : a);
  return PointWeather(
    model: model,
    elevation: ws.map((w) => w.elevation).nonNulls.firstOrNull,
    hours: [
      for (final x in hours)
        if (x.hasData) x,
    ],
    daily: dailyFromHours(hours.where((x) => x.hasData).toList()),
    sunrises: sr,
    sunsets: ss,
    freshSnow3d: _first(ws.map((w) => w.freshSnow3d)),
  );
}

Future<PointWeather> fetchWeather(
  LatLng p, {
  WeatherModel? model,
  http.Client? client,
}) async {
  final m = model ?? selectedModel.value;
  if (m.isCompiled) {
    final j = (await omFetch(
      points: [p],
      params: _pointParams,
      models: m.chain,
      client: client,
    )).first;
    final parts = splitModels(j, m.chain);
    final w = mergeChain(m, [
      for (final id in m.chain) parsePointWeather(parts[id]!, modelById(id)),
    ]);
    if (w.hours.isEmpty) {
      throw Exception('Aucun modèle de ${m.name} ne couvre ce lieu.');
    }
    return w;
  }
  final j = (await omFetch(
    points: [p],
    params: _pointParams,
    models: [m.id],
    client: client,
  )).first;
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
// Quantité d'eau contenue dans la neige au sol.

/// Modèle qui donne l'eau contenue dans la neige (le modèle ECMWF à 9 km ne la
/// publie plus depuis octobre 2025, ceux de Météo-France et MétéoSuisse non plus).
const snowWaterModel = 'ecmwf_ifs025';

/// Densité de la neige au sol (kg/m³) à l'heure [now], d'après la réponse
/// d'Open-Meteo : eau (mm) / hauteur (m). NaN si le modèle n'a presque pas de
/// neige (moins de 2 cm) ou donne une valeur impossible.
double parseSnowDensity(Map<String, dynamic> j, {DateTime? now}) {
  final h = j['hourly'] as Map<String, dynamic>? ?? const {};
  final times = (h['time'] as List? ?? const []).cast<String>();
  final water = _col(h, 'snow_depth_water_equivalent', _d, times.length);
  final depth = _col(h, 'snow_depth', _d, times.length);
  final t0 = now ?? DateTime.now();
  var out = double.nan;
  for (var i = 0; i < times.length; i++) {
    if (DateTime.parse(times[i]).isAfter(t0)) break;
    if (water[i].isNaN || depth[i].isNaN) continue;
    out = depth[i] < 0.02 ? double.nan : water[i] / depth[i];
  }
  return out >= 30 && out <= 917 ? out : double.nan;
}

/// Densité de la neige au sol en [p] (kg/m³). Demande à part de celle du
/// météogramme (un appel) : si elle échoue, la prévision s'affiche quand même.
Future<double> fetchSnowDensity(LatLng p, {http.Client? client}) async =>
    parseSnowDensity(
      (await omFetch(
        points: [p],
        params: const {
          'hourly': 'snow_depth,snow_depth_water_equivalent',
          'timezone': 'auto',
          'forecast_days': '2',
        },
        models: const [snowWaterModel],
        client: client,
      )).first,
    );

/// Eau contenue dans la neige au sol (mm, ou kg/m²) : hauteur affichée (m)
/// × densité, pour rester cohérente avec la hauteur de neige de la fiche.
double snowWaterMm(double depthM, double density) =>
    depthM.isNaN ? double.nan : (depthM <= 0 ? 0 : depthM * density);

/// Échelle de la quantité d'eau : limite haute (mm) et nom de chaque niveau.
const snowWaterLevels = <(double, String)>[
  (100, 'faible'),
  (250, 'modérée'),
  (500, 'importante'),
  (double.infinity, 'très importante'),
];

/// Niveau (0 à 3) d'une quantité d'eau dans [snowWaterLevels].
int snowWaterLevel(double mm) => snowWaterLevels.indexWhere((l) => mm < l.$1);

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
  /// Précipitations : une seule liste, la part tombée en neige (0 à 1).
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
  WeatherField.precipitation => 'precipitation,snowfall,temperature_2m',
  WeatherField.cloudCover =>
    'cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high',
  WeatherField.snowDepth => 'snow_depth',
  WeatherField.wind => 'wind_speed_10m,wind_direction_10m',
  WeatherField.sunshine => 'sunshine_duration',
  WeatherField.freshSnow => 'snowfall_sum',
  WeatherField.pressure => 'pressure_msl',
  WeatherField.thunder => 'cape,weather_code',
};

/// Pas possibles d'une grille (degrés) : les points tombent toujours aux
/// mêmes endroits, ce qui permet de les garder en mémoire d'un
/// déplacement de la carte à l'autre.
const _gridSteps = [
  0.01, 0.02, 0.05, 0.1, 0.2, 0.25, 0.5, 1.0, 2.0, 2.5, 5.0, 10.0, //
];

double _stepAtLeast(double v) =>
    _gridSteps.firstWhere((s) => s >= v - 1e-9, orElse: () => _gridSteps.last);

/// Points d'une grille fixe couvrant la zone, avec au plus environ
/// [cols] x [rows] points.
({List<LatLng> centers, double dLat, double dLon}) gridLattice(
  LatLng sw,
  LatLng ne, {
  int cols = 10,
  int rows = 8,
}) {
  final dLat = _stepAtLeast((ne.latitude - sw.latitude) / rows);
  final dLon = _stepAtLeast((ne.longitude - sw.longitude) / cols);
  final i0 = (sw.latitude / dLat).floor(), i1 = (ne.latitude / dLat).floor();
  final j0 = (sw.longitude / dLon).floor(), j1 = (ne.longitude / dLon).floor();
  return (
    centers: [
      for (var i = i0; i <= i1; i++)
        for (var j = j0; j <= j1; j++)
          LatLng((i + 0.5) * dLat, (j + 0.5) * dLon),
    ],
    dLat: dLat,
    dLon: dLon,
  );
}

/// Série d'une variable : avec plusieurs modèles, pour chaque heure la
/// valeur du premier (le plus précis) qui la donne.
List<double> pickSeries(
  Map<String, dynamic> h,
  String key,
  List<String> models,
) {
  if (models.length == 1) {
    return [for (final v in (h[key] as List?) ?? const []) _d(v)];
  }
  final series = [
    for (final m in models) (h['${key}_$m'] as List?) ?? const [],
  ];
  final n = series.fold<int>(0, (a, s) => math.max(a, s.length));
  return [
    for (var k = 0; k < n; k++)
      _first([for (final s in series) k < s.length ? _d(s[k]) : double.nan]),
  ];
}

/// Récupère une grille d'environ [cols] x [rows] points couvrant la zone
/// visible.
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
  final g = gridLattice(southWest, northEast, cols: cols, rows: rows);
  final centers = g.centers;
  final models = m.requestModels;
  final list = await omFetch(
    points: centers,
    params: {
      'hourly': _varFor(field),
      'timezone': 'auto',
      'forecast_days': '3',
    },
    models: models,
    digits: 3,
    client: client,
  );

  final now = DateTime.now().subtract(const Duration(hours: 1));
  List<DateTime>? times;
  List<int>? keep;
  final cells = <GridCell>[];
  for (var i = 0; i < list.length && i < centers.length; i++) {
    final h = (list[i]['hourly'] as Map?)?.cast<String, dynamic>() ?? const {};
    final t = ((h['time'] as List?) ?? const []).cast<String>();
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
      WeatherField.precipitation => 'precipitation',
      _ => _varFor(field),
    };
    final raw = pickSeries(h, key, models);
    final dir = pickSeries(h, 'wind_direction_10m', models);
    double at(List<double> l, int k) => k < l.length ? l[k] : double.nan;
    var values = [for (final k in keep!) at(raw, k)];
    if (field == WeatherField.snowDepth) {
      values = values.map((v) => v * 100).toList(); // m -> cm
    }
    final share = field == WeatherField.precipitation
        ? snowShareSeries(h, models)
        : const <double>[];
    final layers = field == WeatherField.precipitation
        ? [
            // Part tombée en neige (0 à 1).
            [for (final k in keep) at(share, k)],
          ]
        : field == WeatherField.thunder
        ? [
            [
              for (final k in keep)
                at(pickSeries(h, 'weather_code', models), k),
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
              [for (final k in keep) at(pickSeries(h, v, models), k)],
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
    dLat: g.dLat,
    dLon: g.dLon,
  );
}

/// Neige fraîche d'Open-Meteo : 1 mm d'eau donne 0,7 cm de neige (7 cm pour
/// 10 mm).
const snowCmPerMm = 0.7;

/// Part de neige d'après la température (°C) : tout en neige jusqu'à 0 °C,
/// tout en pluie à partir de 2 °C. 0 si elle est inconnue.
double snowShareFromTemperature(double t) =>
    t.isNaN ? 0 : ((2 - t) / 2).clamp(0.0, 1.0);

/// Part de neige de chaque heure : celle du premier modèle qui donne à la fois
/// des précipitations et la neige (les deux doivent venir du même modèle), à
/// défaut d'après la température.
List<double> snowShareSeries(Map<String, dynamic> h, List<String> models) {
  final mm = pickSeries(h, 'precipitation', models);
  final temp = pickSeries(h, 'temperature_2m', models);
  double at(List? l, int k) => l != null && k < l.length ? _d(l[k]) : double.nan;
  final byModel = [
    for (final s in models.length == 1 ? [''] : [for (final m in models) '_$m'])
      (h['precipitation$s'] as List?, h['snowfall$s'] as List?),
  ];
  return [
    for (var k = 0; k < mm.length; k++)
      if (!(mm[k] > 0))
        0
      else
        _first([
          for (final (p, s) in byModel)
            at(p, k) > 0 && !at(s, k).isNaN
                ? precipSnowShare(at(p, k), at(s, k))
                : double.nan,
          snowShareFromTemperature(at(temp, k)),
        ]),
  ];
}

/// Part des précipitations [mm] tombée en neige, d'après la neige
/// fraîche [snowCm] du même modèle ([snowCmPerMm]). 0 si rien ne tombe ou
/// si le modèle ne donne pas la neige.
double precipSnowShare(double mm, double snowCm) {
  if (mm.isNaN || mm <= 0 || snowCm.isNaN || snowCm <= 0) return 0;
  return math.min(1, snowCm / snowCmPerMm / mm);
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
