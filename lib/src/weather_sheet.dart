import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'avalanche_sheet.dart';
import 'favorites.dart';
import 'geocoding.dart';
import 'info_button.dart';
import 'faces3d.dart';
import 'meteo3d.dart';
import 'logos.dart';
import 'place_actions.dart';
import 'radar_point.dart';
import 'meteogram.dart';
import 'om_cache.dart';
import 'settings.dart';
import 'snow.dart';
import 'snow_day.dart';
import 'snow_logo.dart';
import 'snow_type_sheet.dart';
import 'spot_brand.dart';
import 'weather.dart';
import 'webcam_view.dart';
import 'wind_alert.dart';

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

/// Fiche d'un point, plein écran sur fond noir : nom du lieu, neige au
/// sol, vent, danger d'avalanche, météogramme, jours, webcams proches. Le
/// point jaune (logo) reste à sa place en bas à droite et ramène à la carte.
class WeatherPage extends StatefulWidget {
  const WeatherPage({
    super.key,
    required this.point,
    required this.mode,
    this.title,
    this.avalanche,
    this.debugWeather,
    this.debugSnowDensity = double.nan,
    this.debugSnowType,
  });
  final LatLng point;

  /// Mode de Spot : choisit le météogramme, neige ou vent.
  final SpotMode mode;

  /// Pour les aperçus : prévision donnée au lieu d'être chargée.
  final PointWeather? debugWeather;

  /// Pour les aperçus : densité de la neige (kg/m³), avec [debugWeather].
  final double debugSnowDensity;

  /// Pour les aperçus : type de neige, avec [debugWeather].
  final SnowTypeForecast? debugSnowType;

  /// Nom du lieu (ville cherchée), affiché à la place des coordonnées.
  final String? title;

  /// Bulletins d'avalanche déjà chargés par la carte, s'il y en a.
  final AvalancheData? avalanche;

  @override
  State<WeatherPage> createState() => _WeatherPageState();
}

/// Explications du bouton « i » de la fiche d'un point.
const pointInfo = <(String, String)>[
  (
    'Hauteur de neige',
    'Neige au sol prévue maintenant par le premier modèle choisi qui la donne '
        '(1 à 9 km de maille). C\'est un calcul, pas une mesure : l\'écart avec '
        'le terrain peut être important.',
  ),
  (
    'Neige fraîche',
    'Total des chutes prévues par les modèles sur les 72 heures passées et '
        'sur les 72 heures à venir, sans tenir compte du tassement ni de la '
        'fonte.',
  ),
  (
    'Eau dans la neige',
    'Eau obtenue si toute la neige au sol fondait : 1 mm = 1 litre par m². '
        'Calcul : hauteur de neige × densité donnée par le modèle ECMWF '
        '(25 km).\n'
        'Échelle de Spot : faible sous 100 mm, modérée jusqu\'à 250, '
        'importante jusqu\'à 500, très importante au-delà.',
  ),
  (
    'Type de neige',
    'Estimation d\'après 7 jours de météo ECMWF (9 km), et évolution '
        'd\'ici 17 h. Toucher la case donne les heures et le lendemain :\n'
        '• Poudre, selon la neige tombée en 3 jours, sans dégel ni vent fort '
        'depuis : petite poudre de 5 à 10 cm, poudreuse de 10 à 20 cm, super '
        'powder de 20 à 40 cm, super canadian powder à partir de 40 cm. Sous '
        '5 cm, le type de la neige en dessous est affiché.\n'
        '• Travaillée par le vent : neige froide, avec au moins 3 heures de '
        'rafales à 60 km/h ou plus en 3 jours.\n'
        '• Vieille neige froide : aucun dégel en 7 jours, air resté sous '
        '-2 °C.\n'
        '• Tassée : il y a eu un réchauffement (-2 °C ou plus), mais pas '
        'de dégel.\n'
        '• Béton : neige transformée (12 h de dégel ou 5 mm de pluie), '
        'regelée depuis 4 h ou plus.\n'
        '• Moquette : béton qui dégèle depuis 2 h au plus.\n'
        '• Soupe : dégel depuis 3 h ou plus, ou pluie récente.\n'
        '• Croûte : fine couche regelée après un dégel court, ou regel de '
        'moins de 4 h.\n'
        'La neige fraîche comptée ici vient d\'ECMWF : elle peut différer '
        'de la case « Neige fraîche ».\n'
        'Neige damée ou trafolée : la météo ne permet pas de la reconnaître.',
  ),
  (
    'Limites',
    'L\'orientation et l\'ombre des pentes sont ignorées : une face sud dégèle '
        'bien avant une face nord. Les crêtes soufflées et les combes ne sont '
        'pas vues non plus.\n'
        'Ces cases ne disent rien du danger d\'avalanche : consultez le '
        'bulletin officiel.\n'
        '« — » : donnée absente, réseau coupé ou limite d\'appels atteinte.',
  ),
  (
    'Limite pluie-neige',
    'Trait orange du météogramme : altitude estimée où les flocons deviennent '
        'pluie, sous l\'isotherme 0 °C. Elle suit la neige prévue par le '
        'modèle et descend lors de fortes pluies sans vent. La vue 3D la '
        'calcule avec plus de détails : elle peut différer d\'une centaine '
        'de mètres, davantage dans une vallée étroite.',
  ),
  (
    'Vent et avalanche',
    'Attention vent fort : plus de 25 nœuds (46 km/h) de vent moyen.\n'
        'Vent moyen et rafales à 10 m, prévus par le modèle choisi. Danger '
        'd\'avalanche : bulletins officiels ; toucher la case ouvre le '
        'bulletin du massif.',
  ),
  (
    'Sources',
    'Open-Meteo.com (CC BY 4.0) : Météo-France, MétéoSuisse, ECMWF et les '
        'autres modèles affichés sous le météogramme. Bulletins : '
        'Météo-France, SLF et services membres de l\'EAWS.',
  ),
];

/// Bouton « i » de la fiche hors du mode Neige.
const pointInfoNoSnow = <(String, String)>[
  (
    'Température et vent',
    'Prévus pour l\'heure en cours par le modèle choisi : température à 2 m et '
        'température ressentie, vent moyen et rafales à 10 m.',
  ),
  (
    'Neige',
    'Le météogramme montre la neige qui tombe. La neige au sol, l\'isotherme '
        '0 °C et le danger d\'avalanche sont dans Spot Neige (Menu).',
  ),
  (
    'Sources',
    'Open-Meteo.com (CC BY 4.0) : Météo-France, MétéoSuisse, ECMWF et les '
        'autres modèles affichés sous le météogramme.\n'
        '« — » : donnée absente du modèle.',
  ),
];

/// Bulletins d'avalanche gardés pour les fiches suivantes.
Future<AvalancheData>? _avalancheFuture;

class _WeatherPageState extends State<WeatherPage> {
  late Future<PointWeather> _future = widget.debugWeather != null
      ? Future.value(widget.debugWeather!)
      : fetchWeather(widget.point);

  /// Densité de la neige (kg/m³), NaN si elle est inconnue ou refusée.
  late Future<double> _density = _loadDensity();

  Future<double> _loadDensity() => widget.debugWeather != null
      ? Future.value(widget.debugSnowDensity)
      : fetchSnowDensity(widget.point).catchError((Object _) => double.nan);

  /// Type de neige probable, null s'il manque des données ou si la demande a
  /// échoué (réseau, quota).
  late Future<SnowTypeForecast?> _snowType = _loadSnowType();

  Future<SnowTypeForecast?> _loadSnowType() async {
    if (widget.debugWeather != null) return widget.debugSnowType;
    try {
      return await fetchSnowForecast(widget.point);
    } catch (_) {
      return null;
    }
  }

  late final Future<String?> _name = widget.title != null
      ? Future.value(widget.title)
      : reverseGeocode(widget.point);
  late final Future<AvalancheData> _ava = widget.avalanche != null
      ? Future.value(widget.avalanche!)
      : (_avalancheFuture ??= fetchAvalanche().catchError((Object e) {
          _avalancheFuture = null;
          throw e;
        }));
  late final Future<List<(Webcam, double)>> _cams = _nearbyWebcams();

  /// Radar mesuré puis prolongé au point (vide pour les aperçus, hors de
  /// portée ou sans réseau : le météogramme garde alors la prévision).
  late final Future<List<RadarSample>> _radar = widget.debugWeather != null
      ? Future.value(const <RadarSample>[])
      : radarTimeline([widget.point]).catchError((Object _) => <RadarSample>[]);

  void _reload() => setState(() {
    _future = fetchWeather(widget.point);
    // Demandées seulement par les cases du mode Neige.
    if (widget.mode.showsSnow) {
      _density = _loadDensity();
      _snowType = _loadSnowType();
    }
  });

  /// Webcams à moins de 20 km, les plus proches d'abord.
  Future<List<(Webcam, double)>> _nearbyWebcams() async {
    if (windyKeyNeeded) return const [];
    const d = Distance();
    final p = widget.point;
    final cams = await fetchWebcams(
      southWest: d.offset(d.offset(p, 20000, 180), 20000, 270),
      northEast: d.offset(d.offset(p, 20000, 0), 20000, 90),
      apiKey: windyKey.value,
    );
    final out = [
      for (final w in cams)
        if (d.as(LengthUnit.Meter, p, w.position) <= 20000)
          (w, d.as(LengthUnit.Meter, p, w.position) / 1000),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final spot = handLayout(size);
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
                        child: FutureBuilder<String?>(
                          future: _name,
                          builder: (_, snap) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                snap.data ??
                                    (snap.connectionState ==
                                            ConnectionState.done
                                        ? 'Point choisi'
                                        : '…'),
                                style: t.titleLarge,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${widget.point.latitude.toStringAsFixed(4)}, '
                                '${widget.point.longitude.toStringAsFixed(4)}',
                                style: t.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Étoile : mémorise ce lieu dans les favoris.
                      FutureBuilder<String?>(
                        future: _name,
                        builder: (_, snap) => FavoriteStar(
                          size: 30,
                          place: snap.connectionState == ConnectionState.done
                              ? Place(
                                  name:
                                      snap.data ??
                                      '${widget.point.latitude.toStringAsFixed(3)}, '
                                          '${widget.point.longitude.toStringAsFixed(3)}',
                                  point: widget.point,
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      ModelChip(onChanged: _reload),
                      // Météo en 3D autour du point (Android et iOS).
                      if (meteo3dAvailable)
                        ActionChip(
                          avatar: const RoundBadge(
                            size: 24,
                            child: LogoIcon(ViewLogo.meteo3d, size: 17),
                          ),
                          label: const Text('Météo en 3D'),
                          onPressed: () async {
                            final name = await _name;
                            if (!context.mounted) return;
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => Meteo3dPage(
                                  point: widget.point,
                                  mode: widget.mode,
                                  name: name,
                                ),
                              ),
                            );
                          },
                        ),
                      // Relief précis autour du point (Spot V3 test).
                      if (faces3dAvailable)
                        ActionChip(
                          avatar: const RoundBadge(
                            size: 24,
                            child: LogoIcon(ViewLogo.face, size: 16),
                          ),
                          label: const Text('Face en 3D'),
                          onPressed: () async {
                            final name = await _name;
                            if (!context.mounted) return;
                            openFaces3d(context, widget.point, name);
                          },
                        ),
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
                                  snap.error is OmQuotaExceeded
                                      ? '${snap.error}'
                                      : 'Météo indisponible : ${snap.error}',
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
                      final content = _content(context, snap.data!);
                      final at = widget.debugWeather == null
                          ? weatherFetchedAt(widget.point)
                          : null;
                      // Le plus long délai normal entre deux mises à jour ;
                      // au-delà, la prévision est relue sans réseau.
                      if (at == null ||
                          DateTime.now().difference(at) < omMaxAge) {
                        return content;
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'Prévision chargée '
                              '${DateFormat('EEEE d MMMM à HH:mm', 'fr_FR').format(at)}, '
                              'pas mise à jour depuis.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: spotYellow,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          content,
                        ],
                      );
                    },
                  ),
                  _webcams(context),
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

  Widget _tile(
    BuildContext context,
    String label,
    Widget value, {
    VoidCallback? onTap,
  }) => Expanded(child: _tileBox(context, label, value, onTap: onTap));

  Widget _tileBox(
    BuildContext context,
    String label,
    Widget value, {
    VoidCallback? onTap,
  }) {
    final t = Theme.of(context).textTheme;
    return Material(
      color: const Color(0xFF1C1C1E),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: t.labelSmall?.copyWith(color: Colors.white60),
                    ),
                  ),
                  if (onTap != null)
                    const Icon(
                      Icons.open_in_new,
                      size: 14,
                      color: Colors.white60,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              value,
            ],
          ),
        ),
      ),
    );
  }

  /// Rangée de cases de même hauteur.
  Widget _tileRow(List<Widget> tiles) => IntrinsicHeight(
    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: tiles),
  );

  /// Type de neige : évolution du jour. Touchée, la case donne les heures et
  /// le lendemain.
  Widget _snowTypeTile(BuildContext context, double depth) {
    final t = Theme.of(context).textTheme;
    final big = t.titleLarge?.copyWith(fontWeight: FontWeight.bold);
    return Expanded(
      child: FutureBuilder<SnowTypeForecast?>(
        future: _snowType,
        builder: (context, snap) {
          const label = 'Type de neige';
          if (depth < 0.05) {
            return _tileBox(
              context,
              label,
              Text('peu de neige', style: t.bodyMedium),
            );
          }
          final f = snap.data;
          if (f == null) {
            final done = snap.connectionState == ConnectionState.done;
            return _tileBox(
              context,
              label,
              Text(done ? '—' : '…', style: done ? big : t.bodyMedium),
            );
          }
          return _tileBox(
            context,
            label,
            onTap: () => showSnowTypeSheet(context, f),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SnowLogoRow(f.summaryTypes),
                const SizedBox(height: 4),
                if (f.summary.length <= 10)
                  // « Poudreuse » tient en entier sur un petit écran.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(f.summary, style: big),
                  )
                else
                  Text(
                    f.summary,
                    style: t.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                Text('estimation', style: t.bodySmall),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Cumul de neige fraîche avec sa période.
  Widget _freshSnow(BuildContext context, String period, double cm) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(period, style: t.labelSmall?.copyWith(color: Colors.white60)),
        Text(
          cm.isNaN ? '—' : '${cm.round()} cm',
          style: t.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  Widget _avalancheTile(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const label = 'Danger d\'avalanche';
    // Touchée, la case ouvre le bulletin complet du massif.
    return Expanded(
      child: FutureBuilder<AvalancheData>(
        future: _ava,
        builder: (_, snap) {
          final a = snap.data;
          if (a == null) {
            return _tileBox(
              context,
              label,
              Text(snap.hasError ? 'indisponible' : '…', style: t.bodyMedium),
            );
          }
          final r = a.regionAt(widget.point);
          if (r == null || a.days.isEmpty) {
            return _tileBox(
              context,
              label,
              Text('hors bulletin', style: t.bodyMedium),
            );
          }
          final d = a.days.first;
          final lvl = [
            d.level(r.id),
            d.level('${r.id}:high'),
            d.level('${r.id}:low'),
            d.level('${r.id}:am'),
            d.level('${r.id}:pm'),
          ].reduce(math.max);
          return _tileBox(
            context,
            label,
            onTap: () => showAvalancheSheet(context, data: a, region: r),
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: avalancheLevelColors[lvl] ?? Colors.grey.shade600,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    lvl > 0 ? '$lvl' : '?',
                    style: const TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${lvl > 0 ? avalancheLevelNames[lvl] : 'pas de niveau'}\n'
                    '${a.names[r.id] ?? r.id}',
                    style: t.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _content(BuildContext context, PointWeather w) {
    final t = Theme.of(context).textTheme;
    final n = w.now!;
    final big = t.titleLarge?.copyWith(fontWeight: FontWeight.bold);
    final snowCm = n.snowDepth.isNaN ? null : (n.snowDepth * 100).round();
    final segs = w.segments;
    final hm = DateFormat('EEE d à HH', 'fr_FR');
    final windTile = _tile(
      context,
      'Vent',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n.windSpeed.isNaN
                ? '—'
                : '${(n.windSpeed / kmhPerKnot).round()} nds '
                      '${windDirectionName(n.windDirection)}',
            style: big,
          ),
          if (!n.windGusts.isNaN)
            Text(
              'rafales ${(n.windGusts / kmhPerKnot).round()} nds',
              style: t.bodySmall,
            ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // La météo jour par jour en premier (demande de François).
        const SizedBox(height: 8),
        Text('Jour par jour', style: t.titleSmall),
        const SizedBox(height: 4),
        for (final d in _days(w)) _dayRow(context, d),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                w.elevation == null
                    ? ''
                    : 'Altitude du modèle : ${w.elevation!.round()} m',
                style: t.bodySmall,
              ),
            ),
            widget.mode.showsSnow
                ? const InfoButton(title: 'Neige et vent', sections: pointInfo)
                : const InfoButton(
                    title: 'Température et vent',
                    sections: pointInfoNoSnow,
                  ),
          ],
        ),
        if (widget.mode.showsSnow) ...[
          _tileRow([
            _tile(
              context,
              'Hauteur de neige',
              Text(snowCm == null ? '—' : '$snowCm cm', style: big),
            ),
            const SizedBox(width: 8),
            _tile(
              context,
              'Neige fraîche',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _freshSnow(context, '3 jours passés', w.freshSnow3d),
                  const SizedBox(height: 6),
                  _freshSnow(context, '3 jours à venir', w.freshSnowNext3d()),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _tile(
              context,
              'Eau dans la neige',
              FutureBuilder<double>(
                future: _density,
                builder: (_, snap) =>
                    snap.connectionState != ConnectionState.done
                    ? Text('…', style: t.bodyMedium)
                    : SnowWaterGauge(
                        mm: snowWaterMm(n.snowDepth, snap.data ?? double.nan),
                      ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          _tileRow([
            windTile,
            const SizedBox(width: 8),
            _snowTypeTile(context, n.snowDepth),
            const SizedBox(width: 8),
            _avalancheTile(context),
          ]),
          if (n.snowDepth >= 0.05) ...[
            const SizedBox(height: 6),
            Text(snowAspectNote, style: t.bodySmall),
          ],
        ] else
          _tileRow([
            _tile(
              context,
              'Température',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n.temperature.isNaN ? '—' : '${n.temperature.round()} °C',
                    style: big,
                  ),
                  if (!n.apparentTemperature.isNaN)
                    Text(
                      'ressentie ${n.apparentTemperature.round()} °C',
                      style: t.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            windTile,
          ]),
        const SizedBox(height: 14),
        Text(
          'Météogramme '
          '${(w.hours.length / 24).round()} jours',
          style: t.titleSmall,
        ),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Text(
            segs.length <= 1
                ? 'Modèle : ${segs.isEmpty ? w.model.name : segs.first.$2}'
                : 'Modèles : ${[for (final (i, s) in segs.indexed) i == 0 ? s.$2 : '${s.$2} dès ${hm.format(s.$1)} h'].join(', puis ')}',
            style: t.bodySmall?.copyWith(color: Colors.purple.shade200),
          ),
        ),
        FutureBuilder<List<RadarSample>>(
          future: _radar,
          builder: (context, snap) {
            final samples = snap.data ?? const <RadarSample>[];
            return Meteogram(
              hours: w.hours,
              mode: widget.mode,
              sunrises: w.sunrises,
              sunsets: w.sunsets,
              fallbackName: w.fallbackModel?.name,
              radar: samples.isEmpty
                  ? const []
                  : [
                      for (final e in w.hours)
                        radarHourAt(samples, 0, e.time.toUtc()),
                    ],
            );
          },
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            'Données : Open-Meteo.com (CC BY 4.0) · '
            '${segs.isEmpty ? w.model.name : segs.map((s) => s.$2).toSet().join(', ')}',
            style: t.labelSmall,
          ),
        ),
      ],
    );
  }

  Widget _dayRow(BuildContext context, _Day d) {
    final t = Theme.of(context).textTheme;
    final day = DateFormat('EEE d', 'fr_FR');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(day.format(d.date), style: t.bodyMedium),
          ),
          Text(
            describeWeatherCode(d.code).$1,
            style: const TextStyle(fontSize: 24),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 70,
            child: Text(
              '${d.tMin.round()}° / ${d.tMax.round()}°',
              style: t.bodyMedium,
            ),
          ),
          Expanded(
            child: Row(
              children: [
                const Icon(Icons.wb_sunny, size: 16, color: Color(0xFFF2B800)),
                const SizedBox(width: 3),
                Text(
                  d.sunMin.isNaN ? '—' : formatSunDuration(d.sunMin),
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                if (!d.windDir.isNaN)
                  Transform.rotate(
                    angle: (d.windDir + 180) * math.pi / 180,
                    child: const Icon(
                      Icons.navigation,
                      size: 16,
                      color: Color(0xFF4FB3F7),
                    ),
                  ),
                const SizedBox(width: 3),
                Text(
                  d.windMax.isNaN
                      ? '—'
                      : '${(d.windMax / kmhPerKnot).round()} nds'
                            '${d.gustMax.isNaN ? '' : ' (${(d.gustMax / kmhPerKnot).round()})'}',
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          if (widget.mode.showsSnow && d.snowCm >= 0.5)
            Text(
              '❄ ${d.snowCm.round()} cm',
              style: t.bodySmall?.copyWith(color: const Color(0xFFFF4FB0)),
            ),
        ],
      ),
    );
  }

  Widget _webcams(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return FutureBuilder<List<(Webcam, double)>>(
      future: _cams,
      builder: (_, snap) {
        final cams = snap.data ?? const [];
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 14),
            Text('Webcams à moins de 20 km', style: t.titleSmall),
            const SizedBox(height: 6),
            if (cams.isEmpty)
              Text(
                windyKeyNeeded
                    ? 'Clé Windy manquante (Paramètres).'
                    : snap.hasError
                    ? 'Webcams indisponibles.'
                    : 'Aucune webcam à moins de 20 km.',
                style: t.bodySmall,
              )
            else
              SizedBox(
                height: 130,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: cams.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (ctx, i) {
                    final (w, km) = cams[i];
                    return GestureDetector(
                      onTap: () => showWebcamDialog(ctx, w),
                      child: SizedBox(
                        width: 160,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                width: 160,
                                height: 90,
                                child: (w.thumbnail ?? w.preview) == null
                                    ? const ColoredBox(color: Colors.white10)
                                    : Image.network(
                                        (w.thumbnail ?? w.preview)!,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const ColoredBox(
                                              color: Colors.white10,
                                            ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${w.title} · ${km.toStringAsFixed(km < 10 ? 1 : 0)} km',
                              style: t.labelSmall,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (cams.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Webcams : Windy.com', style: t.labelSmall),
              ),
          ],
        );
      },
    );
  }
}

/// Quantité d'eau contenue dans la neige au sol : valeur, échelle à quatre
/// niveaux (faible à très importante) et nom du niveau.
class SnowWaterGauge extends StatelessWidget {
  const SnowWaterGauge({super.key, required this.mm});

  /// Eau en mm (ou kg/m²), NaN si inconnue.
  final double mm;

  static const _colors = [
    Color(0xFFB4CCF0),
    Color(0xFF6FA8F5),
    Color(0xFF2F6FE0),
    Color(0xFF7E57E8),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final level = mm.isNaN ? -1 : snowWaterLevel(mm);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          mm.isNaN ? '—' : '${mm.round()} mm',
          style: t.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < _colors.length; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              Expanded(
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: i <= level ? _colors[i] : Colors.white12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          level < 0 ? 'inconnue' : snowWaterLevels[level].$2,
          style: t.bodySmall,
        ),
      ],
    );
  }
}

/// Résumé d'une journée pour la fiche.
class _Day {
  _Day(this.date);
  final DateTime date;
  double tMin = double.nan, tMax = double.nan;
  double sunMin = double.nan;
  double windMax = double.nan, gustMax = double.nan, windDir = double.nan;
  double snowCm = 0;
  int? code;
}

List<_Day> _days(PointWeather w) {
  final out = <_Day>[];
  final byDay = <String, List<HourlyWeather>>{};
  for (final x in w.hours) {
    final k = '${x.time.year}-${x.time.month}-${x.time.day}';
    byDay.putIfAbsent(k, () => []).add(x);
  }
  double mx(Iterable<double> v) {
    final l = v.where((x) => !x.isNaN);
    return l.isEmpty ? double.nan : l.reduce(math.max);
  }

  for (final list in byDay.values) {
    if (list.length < 6) continue;
    final d = _Day(
      DateTime(
        list.first.time.year,
        list.first.time.month,
        list.first.time.day,
      ),
    );
    final temps = list.map((e) => e.temperature).where((v) => !v.isNaN);
    if (temps.isNotEmpty) {
      d.tMin = temps.reduce(math.min);
      d.tMax = temps.reduce(math.max);
    }
    final sun = list.map((e) => e.sunshine).where((v) => !v.isNaN);
    if (sun.isNotEmpty) d.sunMin = sun.fold(0.0, (a, b) => a + b);
    d.windMax = mx(list.map((e) => e.windSpeed));
    d.gustMax = mx(list.map((e) => e.windGusts));
    final strongest = list
        .where((e) => !e.windSpeed.isNaN && !e.windDirection.isNaN)
        .fold<HourlyWeather?>(
          null,
          (a, b) => a == null || b.windSpeed > a.windSpeed ? b : a,
        );
    d.windDir = strongest?.windDirection ?? double.nan;
    for (final e in list) {
      if (!e.snowfall.isNaN) {
        d.snowCm += e.snowfall;
      } else if (!e.snowWater.isNaN) {
        d.snowCm += e.snowWater * snowCmPerMm;
      }
    }
    final codes = list
        .where((e) => e.time.hour >= 6 && e.time.hour <= 21)
        .map((e) => e.weatherCode)
        .whereType<int>();
    d.code = codes.isEmpty ? null : codes.reduce(math.max);
    out.add(d);
  }
  return out;
}

/// Durée d'ensoleillement : « 9 h 00 » pour 539,7 min (arrondie à la minute
/// avant de séparer heures et minutes, jamais « 8 h 60 »).
String formatSunDuration(double minutes) {
  final m = minutes.round();
  return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
}
