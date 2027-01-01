import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'huts.dart';

Color hutColor(HutKind k) => switch (k) {
  HutKind.warden => const Color(0xFFB3261E),
  HutKind.free => const Color(0xFF1B7F3B),
  HutKind.hut => const Color(0xFF7A4A21),
  HutKind.shelter => const Color(0xFFE07B00),
  HutKind.bivouac => const Color(0xFF3B5BA9),
  HutKind.gite => const Color(0xFF7B4397),
  HutKind.water => const Color(0xFF0288D1),
};

IconData hutIcon(HutKind k) => switch (k) {
  HutKind.warden || HutKind.free || HutKind.hut => Icons.cabin,
  HutKind.shelter => Icons.roofing,
  HutKind.bivouac => Icons.nights_stay,
  HutKind.gite => Icons.hotel,
  HutKind.water => Icons.water_drop,
};

/// Pastille d'un refuge, sur la carte et dans la légende.
class HutBadge extends StatelessWidget {
  const HutBadge(this.kind, {super.key, this.size = 28, this.closed = false});
  final HutKind kind;

  /// Fermé ou détruit : pastille grise.
  final bool closed;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: closed ? const Color(0xFF8A8A8A) : hutColor(kind),
      borderRadius: BorderRadius.circular(size * 0.28),
      border: Border.all(color: Colors.white, width: size < 20 ? 1 : 2),
      boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black38)],
    ),
    child: Icon(
      closed ? Icons.block : hutIcon(kind),
      size: size * 0.6,
      color: Colors.white,
    ),
  );
}

/// Légende des refuges : une pastille par type.
class HutLegend extends StatelessWidget {
  const HutLegend({super.key, this.water = false});

  /// Points d'eau affichés (de près seulement).
  final bool water;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      for (final (k, label) in [
        (HutKind.warden, 'Gardé'),
        (HutKind.free, 'Non gardé'),
        (HutKind.hut, 'Refuge'),
        (HutKind.shelter, 'Abri'),
        (HutKind.bivouac, 'Bivouac'),
        (HutKind.gite, 'Gîte'),
        if (water) (HutKind.water, 'Eau'),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HutBadge(k, size: 13),
            const SizedBox(width: 2),
            Text(label, style: const TextStyle(fontSize: 10.5)),
          ],
        ),
    ],
  );
}

/// Fiche d'un refuge : places, gardiennage, équipement, téléphone, météo.
class HutSheet extends StatefulWidget {
  const HutSheet({
    super.key,
    required this.hut,
    required this.onWeather,
    this.load = fetchHutDetails,
  });
  final Hut hut;
  final VoidCallback onWeather;
  final Future<HutDetails> Function(Hut hut) load;

  @override
  State<HutSheet> createState() => _HutSheetState();
}

class _HutSheetState extends State<HutSheet> {
  late Future<HutDetails> _details = widget.load(widget.hut);

  Future<void> _open(Uri uri, String what) async {
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Pas d'application pour ce lien (tablette sans téléphone…).
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Impossible d\'ouvrir $what.')));
    }
  }

  Widget _line(IconData icon, String text) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: Colors.black54),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
      ],
    ),
  );

  Widget _section(String title, String text) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
        const SizedBox(height: 2),
        Text(text, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );

  List<Widget> _facts(HutDetails d) {
    final water = widget.hut.kind == HutKind.water;
    final gear = [
      for (final (v, label) in [
        (d.mattress, 'matelas'),
        (d.blankets, 'couvertures'),
        (d.gas, 'gaz'),
        (d.heating, 'chauffage'),
      ])
        if (v != null) '$label ${v ? 'oui' : 'non'}',
    ];
    final facts = [
      if (d.capacityStaffed != null)
        _line(Icons.bed, '${d.capacityStaffed} places pendant le gardiennage'),
      if (d.capacity != null)
        _line(
          Icons.bed_outlined,
          widget.hut.kind == HutKind.warden
              ? '${d.capacity} places hors gardiennage'
              : '${d.capacity} places',
        ),
      if (d.access != null && widget.hut.kind != HutKind.free)
        _line(Icons.key, d.access!),
      if (d.period != null) _line(Icons.event, 'Période : ${d.period}'),
      if (d.gear.isNotEmpty)
        _line(
          Icons.checklist,
          'Sur place : ${[for (final (label, v) in d.gear)
            if (v) label].join(', ').ifEmpty('aucun équipement signalé')}',
        ),
      if ([
            for (final (label, v) in d.gear)
              if (!v) label,
          ]
          case final no when no.isNotEmpty)
        _line(Icons.not_interested, 'Pas de : ${no.join(', ')}'),
      if (gear.isNotEmpty)
        _line(Icons.fireplace, 'Hors gardiennage : ${gear.join(', ')}'),
    ];
    return [
      if (facts.isEmpty && !water)
        _line(Icons.info_outline, 'Places et équipement non renseignés.')
      else
        ...facts,
      if (d.phones.isNotEmpty || d.website != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final p in d.phones)
                if (dialable(p) case final n?)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.phone, size: 18),
                    label: Text(p),
                    onPressed: () =>
                        _open(Uri(scheme: 'tel', path: n), 'le téléphone'),
                  ),
              if (d.website != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.public, size: 18),
                  label: const Text('Site du refuge'),
                  onPressed: () => _open(Uri.parse(d.website!), 'le site'),
                ),
            ],
          ),
        ),
      if (d.description != null) _section('Description', d.description!),
      if (d.route != null) _section('Accès', d.route!),
      if (d.contact != null) _section('Renseignements', d.contact!),
      if (d.partial)
        _line(Icons.cloud_off, 'Une des deux sources n\'a pas répondu.'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.hut;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  HutBadge(h.kind, size: 34, closed: h.closed != null),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          h.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          [
                            h.kind.label,
                            if (h.elevation != null) '${h.elevation} m',
                            ?h.region,
                          ].join(' · '),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (h.closed != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    h.closed!,
                    style: const TextStyle(
                      color: Color(0xFFB3261E),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              FutureBuilder<HutDetails>(
                future: _details,
                builder: (context, s) {
                  if (s.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: LinearProgressIndicator(minHeight: 2),
                    );
                  }
                  if (s.hasError) {
                    return Row(
                      children: [
                        Expanded(
                          child: _line(
                            Icons.cloud_off,
                            'Fiche indisponible (réseau ?).',
                          ),
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _details = widget.load(h);
                          }),
                          child: const Text('Réessayer'),
                        ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _facts(s.data!),
                  );
                },
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.show_chart, size: 18),
                    label: Text(
                      h.kind == HutKind.water ? 'Météo ici' : 'Météo du refuge',
                    ),
                    onPressed: widget.onWeather,
                  ),
                  for (final (site, url) in [
                    ('refuges.info', h.riUrl),
                    ('camptocamp.org', h.c2cUrl),
                  ])
                    if (url != null)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: Text('Voir sur $site'),
                        onPressed: () => _open(Uri.parse(url), 'la fiche'),
                      ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Fiche rédigée par les contributeurs de '
                '${[if (h.riId != null) 'refuges.info (CC BY-SA 2.0)', if (h.c2cId != null) 'camptocamp.org (CC BY-SA 3.0)'].join(' et ')}. '
                '${h.kind == HutKind.water ? 'Une source peut être à sec.' : 'Vérifiez l\'ouverture avant de partir.'}',
                style: const TextStyle(color: Colors.black45, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
