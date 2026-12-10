import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'meteogram.dart';
import 'weather.dart';

/// Fenêtre de choix du modèle météo. Renvoie vrai si le modèle a changé.
Future<bool> showModelPicker(BuildContext context) async {
  final before = selectedModel.value;
  await showDialog<void>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Modèle météo'),
      children: [
        RadioGroup<String>(
          groupValue: selectedModel.value.id,
          onChanged: (id) {
            setSelectedModel(weatherModels.firstWhere((m) => m.id == id));
            Navigator.pop(ctx);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in weatherModels)
                RadioListTile<String>(
                  value: m.id,
                  title: Text(m.name),
                  subtitle: Text(m.detail),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  return selectedModel.value != before;
}

/// Bouton compact qui affiche le modèle courant et ouvre le choix.
class ModelChip extends StatelessWidget {
  const ModelChip({super.key, this.onChanged});
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<WeatherModel>(
      valueListenable: selectedModel,
      builder: (context, m, _) => ActionChip(
        avatar: const Icon(Icons.tune, size: 18),
        label: Text('Modèle : ${m.name}'),
        onPressed: () async {
          if (await showModelPicker(context)) onChanged?.call();
        },
      ),
    );
  }
}

class WeatherSheet extends StatefulWidget {
  const WeatherSheet({super.key, required this.point});
  final LatLng point;

  @override
  State<WeatherSheet> createState() => _WeatherSheetState();
}

class _WeatherSheetState extends State<WeatherSheet> {
  late Future<PointWeather> _future = fetchWeather(widget.point);

  void _reload() => setState(() => _future = fetchWeather(widget.point));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${widget.point.latitude.toStringAsFixed(4)}, '
                    '${widget.point.longitude.toStringAsFixed(4)}',
                    style: t.bodySmall,
                  ),
                ),
                ModelChip(onChanged: _reload),
              ],
            ),
            FutureBuilder<PointWeather>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 160,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snap.hasError) {
                  return SizedBox(
                    height: 160,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Météo indisponible : ${snap.error}',
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: _reload,
                            child: const Text('Réessayer'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                return _content(context, snap.data!);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, PointWeather w) {
    final t = Theme.of(context).textTheme;
    final n = w.now!;
    final (icon, label) = describeWeatherCode(n.weatherCode);
    final day = DateFormat('EEE d', 'fr_FR');
    String v(double x, String unit, {int dec = 0}) =>
        x.isNaN ? '—' : '${x.toStringAsFixed(dec)} $unit';
    final missing = <String>[
      if (n.precipitation.isNaN) 'précipitations',
      if (n.cloudCover.isNaN) 'nuages',
      if (n.weatherCode == null) 'temps sensible',
      if (n.snowDepth.isNaN) 'neige au sol',
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (w.elevation != null)
          Text(
            'Altitude du modèle : ${w.elevation!.round()} m',
            style: t.bodySmall,
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(icon, style: const TextStyle(fontSize: 44)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(v(n.temperature, '°C', dec: 1), style: t.headlineMedium),
                  Text(
                    '$label'
                    '${n.apparentTemperature.isNaN ? '' : ' · ressenti ${n.apparentTemperature.round()} °C'}',
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            Text(
              '💨 ${v(n.windSpeed, 'km/h')} '
              '${windDirectionName(n.windDirection)}'
              '${n.windGusts.isNaN ? '' : ' (rafales ${n.windGusts.round()})'}',
            ),
            Text('☁️ ${v(n.cloudCover, '%')}'),
            Text('💧 ${v(n.precipitation, 'mm', dec: 1)}'),
            if (!n.snowDepth.isNaN && n.snowDepth > 0)
              Text('❄️ ${(n.snowDepth * 100).round()} cm au sol'),
          ],
        ),
        if (missing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${w.model.name} ne fournit pas : ${missing.join(', ')}.',
              style: t.bodySmall?.copyWith(color: Colors.orange.shade800),
            ),
          ),
        const SizedBox(height: 12),
        Text('Météogramme (${w.hours.length} h)', style: t.titleSmall),
        const SizedBox(height: 4),
        Meteogram(hours: w.hours),
        const SizedBox(height: 8),
        Text('Prochains jours', style: t.titleSmall),
        for (final d in w.daily)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Text(
              describeWeatherCode(d.weatherCode).$1,
              style: const TextStyle(fontSize: 22),
            ),
            title: Text(day.format(d.date)),
            subtitle: d.freezingLevel == null
                ? null
                : Text(
                    'Isotherme 0 °C ≈ '
                    '${(d.freezingLevel! / 50).round() * 50} m',
                  ),
            trailing: Text(
              '${d.tMin.round()}° / ${d.tMax.round()}°'
              '${d.precipitation.isNaN ? '' : ' · ${d.precipitation.toStringAsFixed(1)} mm'}',
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            'Données : Open-Meteo.com (CC BY 4.0) · ${w.model.name}',
            style: t.labelSmall,
          ),
        ),
      ],
    );
  }
}
