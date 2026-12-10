import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'weather.dart';

class WeatherSheet extends StatefulWidget {
  const WeatherSheet({super.key, required this.point});
  final LatLng point;

  @override
  State<WeatherSheet> createState() => _WeatherSheetState();
}

class _WeatherSheetState extends State<WeatherSheet> {
  late Future<PointWeather> _future = fetchWeather(widget.point);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: FutureBuilder<PointWeather>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return SizedBox(
                height: 160,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Météo indisponible : ${snap.error}'),
                    TextButton(
                      onPressed: () => setState(
                          () => _future = fetchWeather(widget.point)),
                      child: const Text('Réessayer'),
                    ),
                  ]),
                ),
              );
            }
            final w = snap.data!;
            final (icon, label) = describeWeatherCode(w.weatherCode);
            final hour = DateFormat('HH', 'fr_FR');
            final day = DateFormat('EEE d', 'fr_FR');
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.point.latitude.toStringAsFixed(4)}, '
                  '${widget.point.longitude.toStringAsFixed(4)}'
                  '${w.elevation != null ? ' · ${w.elevation!.round()} m' : ''}',
                  style: t.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Text(icon, style: const TextStyle(fontSize: 44)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${w.temperature.toStringAsFixed(1)} °C',
                            style: t.headlineMedium),
                        Text('$label · ressenti '
                            '${w.apparentTemperature.round()} °C'),
                      ],
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 16, runSpacing: 4, children: [
                  Text('💨 ${w.windSpeed.round()} km/h '
                      '${windDirectionName(w.windDirection)}'
                      ' (rafales ${w.windGusts.round()})'),
                  Text('☁️ ${w.cloudCover.round()} %'),
                  Text('💧 ${w.precipitation.toStringAsFixed(1)} mm'),
                ]),
                const SizedBox(height: 12),
                Text('Prochaines heures', style: t.titleSmall),
                SizedBox(
                  height: 96,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final h in w.hourly)
                        Container(
                          width: 56,
                          margin: const EdgeInsets.only(right: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${hour.format(h.time)} h',
                                  style: t.bodySmall),
                              Text(describeWeatherCode(h.weatherCode).$1,
                                  style: const TextStyle(fontSize: 20)),
                              Text('${h.temperature.round()}°'),
                              Text(
                                  h.precipProbability.isNaN
                                      ? ''
                                      : '${h.precipProbability.round()} %',
                                  style: t.bodySmall
                                      ?.copyWith(color: Colors.blue)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text('Prochains jours', style: t.titleSmall),
                for (final d in w.daily)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Text(describeWeatherCode(d.weatherCode).$1,
                        style: const TextStyle(fontSize: 22)),
                    title: Text(day.format(d.date)),
                    subtitle: d.freezingLevel == null
                        ? null
                        : Text('Isotherme 0 °C ≈ '
                            '${(d.freezingLevel! / 50).round() * 50} m'),
                    trailing: Text('${d.tMin.round()}° / ${d.tMax.round()}°'
                        ' · ${d.precipitation.toStringAsFixed(1)} mm'),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('Données : Open-Meteo.com (CC BY 4.0)',
                      style: t.labelSmall),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
