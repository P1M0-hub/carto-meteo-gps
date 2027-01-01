import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../outings.dart';
import '../skitour.dart';

/// Fiche d'une sortie : détails, trace Skitour, lien et crédit de l'auteur.
class OutingSheet extends StatefulWidget {
  const OutingSheet({
    super.key,
    required this.outing,
    required this.onShowTrack,
  });
  final Outing outing;
  final void Function(List<LatLng>) onShowTrack;

  @override
  State<OutingSheet> createState() => _OutingSheetState();
}

class _OutingSheetState extends State<OutingSheet> {
  late Outing _o = widget.outing;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final id = _o.skitourId;
    if (_o.skitour == null && id != null && skitourApi.enabled) {
      _loading = true;
      skitourApi
          .outing(id)
          .then(
            (s) {
              if (!mounted) return;
              setState(() {
                if (s != null) _o = _o.withSkitour(s);
                _loading = false;
              });
            },
            onError: (_) {
              if (mounted) setState(() => _loading = false);
            },
          );
    }
  }

  Future<void> _open(String url, String what) async {
    final ok = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Impossible d\'ouvrir $what.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final s = o.skitour;
    final fmt = DateFormat('EEEE d MMMM', 'fr_FR');
    const grey = TextStyle(color: Colors.black54, fontSize: 12.5);
    final facts = [
      if (o.heightDiffUp != null) 'D+ ${o.heightDiffUp} m',
      if (o.elevationMax != null) 'Alt. max ${o.elevationMax} m',
      if (o.rating != null) 'Cotation ${o.rating}',
      if (o.orientations.isNotEmpty) o.orientations.join(', '),
      if (s?.skiability != null) 'Skiabilité ${s!.skiability}/5',
    ];
    Widget section(String title, String text, {int? maxLines}) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            text,
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(o.title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                [
                  fmt.format(o.date),
                  if (o.author != null) 'par ${o.author}',
                  o.site,
                ].join(' · '),
                style: grey,
              ),
              if (o.region != null) Text(o.region!, style: grey),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(facts.join(' · ')),
              ],
              if (s != null && s.sommets.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${s.sommets.length > 1 ? 'Sommets' : 'Sommet'} : '
                    '${s.sommets.join(', ')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              if (s?.depart != null)
                Text(
                  'Départ : ${s!.depart}',
                  style: const TextStyle(fontSize: 13),
                ),
              if (s != null && s.topos.isNotEmpty)
                Text(
                  'Topo : ${s.topos.join(' ; ')}',
                  style: const TextStyle(fontSize: 13),
                ),
              if (o.conditions != null)
                section('Conditions', o.conditions!, maxLines: 14),
              if (s?.story != null) section('Récit', s!.story!, maxLines: 8),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (s != null && s.hasTrack) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.route, size: 18),
                      label: const Text('Voir la trace'),
                      onPressed: () => widget.onShowTrack(s.track),
                    ),
                    if (s.gpxUrl != null)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.download, size: 18),
                        label: const Text('Fichier GPX'),
                        onPressed: () => _open(s.gpxUrl!, 'le GPX'),
                      ),
                  ],
                ),
              ] else if (s != null && !_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Pas de trace GPS pour cette sortie.',
                    style: TextStyle(color: Colors.black45, fontSize: 12),
                  ),
                ),
              if (o.approximate && s == null) ...[
                const SizedBox(height: 6),
                const Text(
                  'Position approximative (centre du massif).',
                  style: TextStyle(color: Colors.black45, fontSize: 12),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(
                    s != null && s.photoCount > 0
                        ? 'Lire la sortie et voir les ${s.photoCount} photos'
                        : 'Lire la sortie sur ${o.site}',
                  ),
                  onPressed: () => _open(o.url, 'la sortie'),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                s != null
                    ? '© ${o.author ?? 'l\'auteur'} sur skitour.fr · '
                          'texte et trace sous licence $skitourLicence'
                    : '© ${o.author ?? 'l\'auteur'} sur ${o.site}, '
                          'via camptocamp.org',
                style: const TextStyle(color: Colors.black45, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
