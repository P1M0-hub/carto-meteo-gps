import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'meteogram.dart';
import 'spot_brand.dart';
import 'weather.dart';

/// Fenêtre de choix du modèle météo. Renvoie vrai si le modèle a changé.
Future<bool> showModelPicker(BuildContext context) async {
  final before = selectedModel.value;
  await showDialog<void>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(
        modelMode.value == ModelMode.pimo
            ? 'Pays (Pimotatique)'
            : 'Modèle météo',
      ),
      children: [
        RadioGroup<String>(
          groupValue: selectedModel.value.id,
          onChanged: (id) {
            setSelectedModel(modelById(id!));
            Navigator.pop(ctx);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in enabledModels)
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

/// Fenêtre de choix du mode : Données brutes, Automatique, Pimotatique.
/// Renvoie vrai si le modèle courant a changé.
Future<bool> showModelModePicker(BuildContext context) async {
  final before = selectedModel.value.id;
  await showDialog<void>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Choix des modèles'),
      children: [
        RadioGroup<ModelMode>(
          groupValue: modelMode.value,
          onChanged: (m) async {
            if (m != null) await setModelMode(m);
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in ModelMode.values)
                RadioListTile<ModelMode>(
                  value: m,
                  title: Text(m.label),
                  subtitle: Text(m.detail),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  return selectedModel.value.id != before;
}

/// Fenêtre de choix des pays proposés en mode Pimotatique.
Future<void> showCountriesPicker(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: const Text('Pays utilisés'),
    contentPadding: const EdgeInsets.only(top: 12),
    content: SizedBox(
      width: double.maxFinite,
      child: ValueListenableBuilder<Set<String>>(
        valueListenable: enabledCountries,
        builder: (_, on, _) => ListView(
          shrinkWrap: true,
          children: [
            for (final c in modelCountries)
              CheckboxListTile(
                value: on.contains(c.code),
                title: Text(c.name),
                subtitle: Text(c.model.detail),
                onChanged: (v) => setCountryEnabled(c.code, v ?? false),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
    ],
  ),
);

/// Fenêtre de choix des modèles proposés dans les menus.
Future<void> showEnabledModelsPicker(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    title: Text(
      modelMode.value == ModelMode.auto
          ? 'Modèles compilés'
          : 'Modèles proposés',
    ),
    contentPadding: const EdgeInsets.only(top: 12),
    content: SizedBox(
      width: double.maxFinite,
      child: ValueListenableBuilder<Set<String>>(
        valueListenable: enabledModelIds,
        builder: (_, on, _) => ListView(
          shrinkWrap: true,
          children: [
            for (final m in weatherModels)
              CheckboxListTile(
                value: on.contains(m.id),
                title: Text(m.name),
                subtitle: Text(m.detail),
                onChanged: (v) => setModelEnabled(m.id, v ?? false),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
    ],
  ),
);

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

/// Page météo d'un point, plein écran sur fond noir. Le point jaune (logo)
/// reste à sa place en bas à droite et ramène à la carte.
class WeatherPage extends StatefulWidget {
  const WeatherPage({super.key, required this.point, this.title});
  final LatLng point;

  /// Nom du lieu (ville cherchée), affiché à la place des coordonnées.
  final String? title;

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

class _WeatherPageState extends State<WeatherPage> {
  late Future<PointWeather> _future = fetchWeather(widget.point);

  void _reload() => setState(() => _future = fetchWeather(widget.point));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final spot = spotLayout(size);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                12,
                12,
                12,
                size.height - spot.dot.top + 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const SpotSmall(size: 26),
                      const SizedBox(width: 12),
                      Expanded(
                        child: widget.title != null
                            ? Text(
                                widget.title!,
                                style: t.titleMedium,
                                overflow: TextOverflow.ellipsis,
                              )
                            : Text(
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
                          height: 200,
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snap.hasError) {
                        return SizedBox(
                          height: 200,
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
          ),
          SpotDot(
            layout: spot,
            outlined: true,
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ],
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
              '💨 ${v(n.windSpeed / 1.852, 'nœuds')} '
              '${windDirectionName(n.windDirection)}'
              '${n.windGusts.isNaN ? '' : ' (rafales ${(n.windGusts / 1.852).round()})'}',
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
              style: t.bodySmall?.copyWith(color: Colors.orange.shade300),
            ),
          ),
        const SizedBox(height: 12),
        Text(
          'Météogramme ${(w.hours.length / 24).round()} jours',
          style: t.titleSmall,
        ),
        const SizedBox(height: 6),
        if (w.fallbackFrom != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${w.model.name} s\'arrête le '
              '${DateFormat('EEE d à HH', 'fr_FR').format(w.fallbackFrom!)} h : '
              'la suite vient de ${w.fallbackModel!.name} (Open-Meteo).',
              style: t.bodySmall?.copyWith(color: Colors.purple.shade200),
            ),
          ),
        Meteogram(
          hours: w.hours,
          sunrises: w.sunrises,
          sunsets: w.sunsets,
          fallbackName: w.fallbackModel?.name,
        ),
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
            'Données : Open-Meteo.com (CC BY 4.0) · ${w.model.name}'
            '${w.fallbackModel == null ? '' : ' + ${w.fallbackModel!.name}'}',
            style: t.labelSmall,
          ),
        ),
      ],
    );
  }
}
