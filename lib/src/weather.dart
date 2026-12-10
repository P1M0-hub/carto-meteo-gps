import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// Météo en un point via Open-Meteo (gratuit, sans clé, usage non commercial).
/// Le modèle "best_match" choisit automatiquement les modèles à haute
/// résolution disponibles (MeteoSwiss ICON-CH en Suisse, Météo-France AROME
/// en France).
class PointWeather {
  PointWeather({
    required this.elevation,
    required this.temperature,
    required this.apparentTemperature,
    required this.precipitation,
    required this.weatherCode,
    required this.windSpeed,
    required this.windGusts,
    required this.windDirection,
    required this.cloudCover,
    required this.hourly,
    required this.daily,
  });

  final double? elevation;
  final double temperature;
  final double apparentTemperature;
  final double precipitation;
  final int weatherCode;
  final double windSpeed;
  final double windGusts;
  final double windDirection;
  final double cloudCover;
  final List<HourlyWeather> hourly;
  final List<DailyWeather> daily;
}

class HourlyWeather {
  HourlyWeather(this.time, this.temperature, this.precipProbability,
      this.precipitation, this.weatherCode, this.windSpeed);
  final DateTime time;
  final double temperature;
  final double precipProbability;
  final double precipitation;
  final int weatherCode;
  final double windSpeed;
}

class DailyWeather {
  DailyWeather(this.date, this.tMin, this.tMax, this.precipitation,
      this.weatherCode, this.freezingLevel);
  final DateTime date;
  final double tMin;
  final double tMax;
  final double precipitation;
  final int weatherCode;
  final double? freezingLevel;
}

double _d(dynamic v) => (v as num?)?.toDouble() ?? double.nan;

Future<PointWeather> fetchWeather(LatLng p, {http.Client? client}) async {
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': p.latitude.toStringAsFixed(4),
    'longitude': p.longitude.toStringAsFixed(4),
    'current': 'temperature_2m,apparent_temperature,precipitation,weather_code,'
        'cloud_cover,wind_speed_10m,wind_direction_10m,wind_gusts_10m',
    'hourly': 'temperature_2m,precipitation_probability,precipitation,'
        'weather_code,wind_speed_10m,freezing_level_height',
    'daily': 'weather_code,temperature_2m_max,temperature_2m_min,'
        'precipitation_sum',
    'timezone': 'auto',
    'forecast_days': '4',
  });
  final c = client ?? http.Client();
  try {
    final res = await c.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Open-Meteo a répondu ${res.statusCode}');
    }
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    final cur = j['current'] as Map<String, dynamic>;
    final h = j['hourly'] as Map<String, dynamic>;
    final d = j['daily'] as Map<String, dynamic>;

    final now = DateTime.now();
    final hTimes = (h['time'] as List).cast<String>();
    final hourly = <HourlyWeather>[];
    // Niveau de l'isotherme 0 °C : moyenne des heures de 12 h à 15 h par jour.
    final freezingByDay = <String, List<double>>{};
    for (var i = 0; i < hTimes.length; i++) {
      final t = DateTime.parse(hTimes[i]);
      final fl = _d((h['freezing_level_height'] as List)[i]);
      if (t.hour >= 12 && t.hour <= 15 && !fl.isNaN) {
        freezingByDay.putIfAbsent(hTimes[i].substring(0, 10), () => []).add(fl);
      }
      if (t.isBefore(now.subtract(const Duration(hours: 1)))) continue;
      if (hourly.length >= 24) continue;
      hourly.add(HourlyWeather(
        t,
        _d((h['temperature_2m'] as List)[i]),
        _d((h['precipitation_probability'] as List)[i]),
        _d((h['precipitation'] as List)[i]),
        ((h['weather_code'] as List)[i] as num?)?.toInt() ?? 0,
        _d((h['wind_speed_10m'] as List)[i]),
      ));
    }

    final dTimes = (d['time'] as List).cast<String>();
    final daily = <DailyWeather>[
      for (var i = 0; i < dTimes.length; i++)
        DailyWeather(
          DateTime.parse(dTimes[i]),
          _d((d['temperature_2m_min'] as List)[i]),
          _d((d['temperature_2m_max'] as List)[i]),
          _d((d['precipitation_sum'] as List)[i]),
          ((d['weather_code'] as List)[i] as num?)?.toInt() ?? 0,
          freezingByDay[dTimes[i]] == null
              ? null
              : freezingByDay[dTimes[i]]!.reduce((a, b) => a + b) /
                  freezingByDay[dTimes[i]]!.length,
        ),
    ];

    return PointWeather(
      elevation: (j['elevation'] as num?)?.toDouble(),
      temperature: _d(cur['temperature_2m']),
      apparentTemperature: _d(cur['apparent_temperature']),
      precipitation: _d(cur['precipitation']),
      weatherCode: (cur['weather_code'] as num?)?.toInt() ?? 0,
      windSpeed: _d(cur['wind_speed_10m']),
      windGusts: _d(cur['wind_gusts_10m']),
      windDirection: _d(cur['wind_direction_10m']),
      cloudCover: _d(cur['cloud_cover']),
      hourly: hourly,
      daily: daily,
    );
  } finally {
    if (client == null) c.close();
  }
}

/// Codes météo WMO -> (emoji, libellé).
(String, String) describeWeatherCode(int code) => switch (code) {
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
      _ => ('❔', 'Inconnu'),
    };

String windDirectionName(double deg) {
  if (deg.isNaN) return '';
  const names = ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO'];
  return names[((deg % 360) / 45).round() % 8];
}
