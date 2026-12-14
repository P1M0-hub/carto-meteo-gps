import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'gpx.dart';
import 'map_screen.dart' show formatDuration;
import 'tracking.dart';

/// Liste des traces GPX enregistrées : afficher, partager, supprimer.
class TracksScreen extends StatefulWidget {
  const TracksScreen({super.key});

  @override
  State<TracksScreen> createState() => _TracksScreenState();
}

class _TrackEntry {
  _TrackEntry(this.file, this.points) : stats = TrackStats(points);
  final File file;
  final List<TrackPoint> points;
  final TrackStats stats;
}

class _TracksScreenState extends State<TracksScreen> {
  late Future<List<_TrackEntry>> _future = _load();
  String? _dir;

  Future<List<_TrackEntry>> _load() async {
    _dir = (await TrackRecorder.tracksDirectory()).path;
    final files = await TrackRecorder.listTracks();
    return [
      for (final f in files) _TrackEntry(f, parseGpx(await f.readAsString())),
    ];
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _share(File f) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(f.path, mimeType: 'application/gpx+xml')],
          subject: f.uri.pathSegments.last,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Partage indisponible ici. Fichier : ${f.path}'),
        ),
      );
    }
  }

  Future<void> _delete(File f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer cette trace ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await f.delete();
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('EEE d MMM yyyy, HH:mm', 'fr_FR');
    return Scaffold(
      appBar: AppBar(title: const Text('Mes traces')),
      body: FutureBuilder<List<_TrackEntry>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return snap.hasError
                ? Center(child: Text('Erreur : ${snap.error}'))
                : const Center(child: CircularProgressIndicator());
          }
          final items = snap.data!;
          return Column(
            children: [
              if (_dir != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    'Dossier : $_dir',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (items.isEmpty)
                const Expanded(
                  child: Center(child: Text('Aucune trace pour l\'instant.')),
                ),
              Expanded(
                child: ListView(
                  children: [
                    for (final e in items)
                      ListTile(
                        leading: const Icon(Icons.route),
                        title: Text(
                          e.points.isEmpty
                              ? e.file.uri.pathSegments.last
                              : df.format(e.points.first.time.toLocal()),
                        ),
                        subtitle: Text(
                          '${(e.stats.distanceMeters / 1000).toStringAsFixed(2)} km · '
                          '${formatDuration(e.stats.duration)} · '
                          '+${e.stats.ascent.round()} m · ${e.points.length} pts',
                        ),
                        onTap: () => Navigator.pop(context, e.points),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) =>
                              v == 'share' ? _share(e.file) : _delete(e.file),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'share',
                              child: Text('Partager le GPX'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Supprimer'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
