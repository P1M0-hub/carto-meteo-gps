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
};

IconData hutIcon(HutKind k) => switch (k) {
  HutKind.warden || HutKind.free || HutKind.hut => Icons.cabin,
  HutKind.shelter => Icons.roofing,
  HutKind.bivouac => Icons.nights_stay,
  HutKind.gite => Icons.hotel,
};

/// Pastille d'un refuge, sur la carte et dans la légende.
class HutBadge extends StatelessWidget {
  const HutBadge(this.kind, {super.key, this.size = 28});
  final HutKind kind;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: hutColor(kind),
      borderRadius: BorderRadius.circular(size * 0.28),
      border: Border.all(color: Colors.white, width: size < 20 ? 1 : 2),
      boxShadow: const [BoxShadow(blurRadius: 3, color: Colors.black38)],
    ),
    child: Icon(hutIcon(kind), size: size * 0.6, color: Colors.white),
  );
}

/// Légende du bandeau : une pastille par type.
class HutLegend extends StatelessWidget {
  const HutLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 4,
    children: [
      for (final (k, label) in const [
        (HutKind.warden, 'Gardé'),
        (HutKind.free, 'Non gardé'),
        (HutKind.hut, 'Non précisé'),
        (HutKind.shelter, 'Abri'),
        (HutKind.bivouac, 'Bivouac'),
        (HutKind.gite, 'Gîte'),
      ])
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HutBadge(k, size: 16),
            const SizedBox(width: 4),
            Text(label, style: const TextStyle(fontSize: 11.5)),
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
  final Future<HutDetails> Function(int id) load;

  @override
  State<HutSheet> createState() => _HutSheetState();
}

class _HutSheetState extends State<HutSheet> {
  late Future<HutDetails> _details = widget.load(widget.hut.id);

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
      if (gear.isNotEmpty)
        _line(Icons.fireplace, 'Hors gardiennage : ${gear.join(', ')}'),
    ];
    return [
      if (facts.isEmpty)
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
                  HutBadge(h.kind, size: 34),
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
                            _details = widget.load(h.id);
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
                    label: const Text('Météo du refuge'),
                    onPressed: widget.onWeather,
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Voir sur camptocamp.org'),
                    onPressed: () => _open(Uri.parse(h.url), 'la fiche'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Fiche rédigée par les contributeurs de camptocamp.org '
                '(CC BY-SA 3.0). Vérifiez l\'ouverture auprès du gardien.',
                style: TextStyle(color: Colors.black45, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
