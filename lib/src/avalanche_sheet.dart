import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'avalanche_bulletin.dart';
import 'snow.dart';
import 'spot_brand.dart';

/// Ouvre la fiche avalanche d'un massif, avec le bulletin complet.
Future<void> showAvalancheSheet(
  BuildContext context, {
  required AvalancheData data,
  required AvalancheRegion region,
  int day = 0,
  VoidCallback? onWeather,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.65,
    minChildSize: 0.35,
    maxChildSize: 0.95,
    builder: (_, controller) => AvalancheSheet(
      data: data,
      region: region,
      day: day,
      onWeather: onWeather,
      controller: controller,
    ),
  ),
);

class AvalancheSheet extends StatefulWidget {
  const AvalancheSheet({
    super.key,
    required this.data,
    required this.region,
    this.day = 0,
    this.onWeather,
    this.controller,
    this.load = fetchAvalancheBulletin,
  });

  final AvalancheData data;
  final AvalancheRegion region;
  final int day;
  final VoidCallback? onWeather;
  final ScrollController? controller;

  /// Remplacé dans les tests.
  final Future<AvalancheBulletin?> Function(String regionId, DateTime day) load;

  @override
  State<AvalancheSheet> createState() => _AvalancheSheetState();
}

class _AvalancheSheetState extends State<AvalancheSheet> {
  late int _day = widget.day.clamp(0, widget.data.days.length - 1);
  late Future<AvalancheBulletin?> _bulletin = _load();

  String get _id => widget.region.id;

  Future<AvalancheBulletin?> _load() =>
      widget.load(_id, widget.data.days[_day].date);

  Future<void> _open(String url) async {
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Impossible d\'ouvrir le bulletin.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pdf = avalanchePdfUrl(_id);
    return Column(
      children: [
        Expanded(
          child: ListView(
            controller: widget.controller,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              _header(context),
              FutureBuilder<AvalancheBulletin?>(
                future: _bulletin,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snap.hasError) {
                    return _message(
                      'Bulletin injoignable. Vérifiez la connexion.',
                      retry: true,
                    );
                  }
                  final b = snap.data;
                  if (b == null) {
                    return _message(
                      'Le texte du bulletin n\'est pas disponible pour ce '
                      'jour. Ouvrez le site officiel ci-dessous.',
                    );
                  }
                  return _content(context, b);
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Source : ${avalancheProvider(_id)}. '
                'Lisez le bulletin officiel avant toute sortie.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: spotYellow,
                    foregroundColor: Colors.black,
                  ),
                  onPressed: () => _open(pdf ?? avalancheBulletinUrl(_id)),
                  icon: Icon(
                    pdf == null ? Icons.open_in_new : Icons.picture_as_pdf,
                  ),
                  label: Text(
                    pdf == null ? 'Site officiel' : 'Dernier BRA (PDF)',
                  ),
                ),
                if (widget.onWeather case final onWeather?)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.pop(context);
                      onWeather();
                    },
                    icon: const Icon(Icons.wb_sunny_outlined),
                    label: const Text('Météo ici'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _message(String text, {bool retry = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        Text(text, textAlign: TextAlign.center),
        if (retry)
          TextButton.icon(
            onPressed: () => setState(() => _bulletin = _load()),
            icon: const Icon(Icons.refresh),
            label: const Text('Réessayer'),
          ),
      ],
    ),
  );

  Widget _square(int level, double size) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: avalancheLevelColors[level] ?? Colors.grey.shade300,
      borderRadius: BorderRadius.circular(size / 5),
    ),
    child: Text(
      level > 0 ? '$level' : '?',
      style: TextStyle(
        fontSize: size * 0.55,
        fontWeight: FontWeight.bold,
        color: level >= 4 ? Colors.white : Colors.black,
      ),
    ),
  );

  Widget _header(BuildContext context) {
    final days = widget.data.days;
    final d = days[_day];
    final level = [
      d.level(_id),
      for (final s in const ['high', 'low', 'am', 'pm']) d.level('$_id:$s'),
    ].reduce(math.max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _square(level, 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.data.names[_id] ?? _id,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    'Risque ${avalancheLevelNames[level] ?? 'non évalué'} · '
                    '${DateFormat('EEEE d MMMM', 'fr_FR').format(d.date)}',
                  ),
                ],
              ),
            ),
          ],
        ),
        if (days.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < days.length; i++)
                  ChoiceChip(
                    label: Text(
                      DateFormat('EEE d MMM', 'fr_FR').format(days[i].date),
                    ),
                    selected: i == _day,
                    onSelected: (_) {
                      if (i == _day) return;
                      setState(() {
                        _day = i;
                        _bulletin = _load();
                      });
                    },
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _content(BuildContext context, AvalancheBulletin b) {
    final text = Theme.of(context).textTheme;
    final bold = text.bodyMedium?.copyWith(fontWeight: FontWeight.bold);
    Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.titleMedium),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
    Widget labelled(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label : ', style: bold),
            TextSpan(text: value),
          ],
        ),
      ),
    );
    String join(Iterable<String> parts) =>
        parts.where((p) => p.isNotEmpty).join(' · ');
    final day = DateFormat('EEE d', 'fr_FR');
    final hour = DateFormat('EEE HH\'h\'', 'fr_FR');
    final published = b.published;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (b.highlights.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(b.highlights, style: bold),
          ),
        for (final d in b.dangers)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                _square(d.level, 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    join([avalancheLevelNames[d.level] ?? '', d.where, d.when]),
                  ),
                ),
              ],
            ),
          ),
        if (b.aspects.isNotEmpty)
          labelled(
            'Pentes les plus dangereuses',
            b.aspects.length == _allAspects
                ? 'toutes les orientations'
                : b.aspects.join(', '),
          ),
        if (b.natural.isNotEmpty) labelled('Départs spontanés', b.natural),
        if (b.triggered.isNotEmpty)
          labelled('Déclenchements provoqués', b.triggered),
        if (b.problems.isNotEmpty)
          section('Situation avalancheuse', [
            for (final p in b.problems)
              Text(join([p.name, p.where, p.aspects.join(', ')])),
          ]),
        if (b.stability.isNotEmpty)
          section('Stabilité du manteau neigeux', [Text(b.stability)]),
        if (b.snowpack.isNotEmpty)
          section('Qualité de la neige', [Text(b.snowpack)]),
        if (b.snowDepths.isNotEmpty)
          section('Épaisseur hors piste', [
            _table([
              const ['Altitude', 'Nord', 'Sud'],
              for (final s in b.snowDepths)
                ['${s.elevation} m', _cm(s.north), _cm(s.south)],
              if (b.snowLimitNorth != null || b.snowLimitSouth != null)
                [
                  'Neige continue dès',
                  _m(b.snowLimitNorth),
                  _m(b.snowLimitSouth),
                ],
            ]),
          ]),
        if (b.freshSnow.isNotEmpty)
          section(
            b.freshSnowElevation == null
                ? 'Neige fraîche'
                : 'Neige fraîche à ${b.freshSnowElevation} m',
            [
              _table([
                [for (final f in b.freshSnow) day.format(f.date)],
                [
                  for (final f in b.freshSnow)
                    f.min == f.max ? '${f.max}' : '${f.min}-${f.max}',
                ],
              ]),
              Text('En cm sur 24 heures.', style: text.bodySmall),
            ],
          ),
        if (b.weatherText.isNotEmpty || b.weather.isNotEmpty)
          section('Météo en montagne', [
            if (b.weatherText.isNotEmpty) Text(b.weatherText),
            if (b.weather.isNotEmpty) ...[
              const SizedBox(height: 4),
              _table([
                ['', for (final w in b.weather) hour.format(w.time)],
                ['Iso 0 °C', for (final w in b.weather) _m(w.freezingLevel)],
                for (var i = 0; i < b.windElevations.length; i++)
                  [
                    'Vent ${b.windElevations[i]} m',
                    for (final w in b.weather)
                      i < w.wind.length ? w.wind[i] : '—',
                  ],
              ]),
              Text('Vent en km/h.', style: text.bodySmall),
            ],
          ]),
        if (b.tendency.isNotEmpty) section('Tendance', [Text(b.tendency)]),
        if (published != null || b.lang != 'fr')
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              join([
                if (published != null)
                  'Rédigé le '
                      '${DateFormat('EEEE d MMMM à HH:mm', 'fr_FR').format(published)}',
                if (b.lang == 'en') 'texte fourni en anglais',
              ]),
              style: text.bodySmall,
            ),
          ),
      ],
    );
  }

  static const _allAspects = 8;
  static String _cm(int? v) => v == null ? '—' : '$v cm';
  static String _m(int? v) => v == null ? '—' : '$v m';

  /// Petit tableau : première ligne en gras.
  Widget _table(List<List<String>> rows) => Table(
    defaultVerticalAlignment: TableCellVerticalAlignment.middle,
    columnWidths: rows.first.length <= 5
        ? const {0: FlexColumnWidth(1.5)}
        : null,
    children: [
      for (var r = 0; r < rows.length; r++)
        TableRow(
          children: [
            for (final c in rows[r])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  c,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: r == 0 ? FontWeight.bold : null,
                  ),
                ),
              ),
          ],
        ),
    ],
  );
}
