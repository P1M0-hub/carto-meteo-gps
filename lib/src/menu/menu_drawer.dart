import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../app_only.dart';
import '../layers.dart';
import '../ma_sortie.dart';
import '../ma_sortie_ui.dart';
import '../map_download.dart';
import '../settings.dart';
import '../spot_brand.dart';
import '../tracking.dart';
import 'flux.dart';
import 'map_settings.dart';
import 'menu_theme.dart';

/// Volet de droite : flux du mode, puis Paramètres, Position, Trace.
/// [persistent] : panneau fixe des grands écrans, qui ne se ferme pas seul.
///
/// Le volet ne connaît pas la carte : il montre ce qu'on lui donne et prévient
/// par ses fonctions « on… ».
class MenuDrawer extends StatefulWidget {
  const MenuDrawer({
    super.key,
    this.persistent = false,
    required this.settings,
    required this.flux,
    required this.isOn,
    required this.onToggle,
    required this.recorder,
    required this.showRecord,
    required this.following,
    required this.onSortie,
    required this.onRecord,
    required this.onLocate,
    required this.onDownload,
    required this.onMapSettings,
    required this.onSettings,
  });

  /// Largeur du panneau fixe, et au plus celle du volet.
  static const panelWidth = 320.0;

  final bool persistent;
  final MapSettings settings;

  /// Couches proposées, dans l'ordre, et celles qui sont affichées.
  final List<String> flux;
  final bool Function(String id) isOn;
  final Future<void> Function(String id, BuildContext ctx) onToggle;

  final TrackRecorder recorder;

  /// Bouton « Ma sortie » ou « Trace » proposé.
  final bool showRecord;

  /// La carte suit la position.
  final bool following;
  final Future<void> Function() onSortie;
  final Future<void> Function() onRecord;
  final VoidCallback onLocate;

  /// Télécharger la carte affichée.
  final void Function(BuildContext ctx) onDownload;
  final Future<void> Function() onMapSettings;
  final VoidCallback onSettings;

  @override
  State<MenuDrawer> createState() => _MenuDrawerState();
}

class _MenuDrawerState extends State<MenuDrawer> {
  MenuDrawer get w => widget;

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = w.settings;
    final persistent = w.persistent;
    final recorder = w.recorder;
    return Drawer(
      backgroundColor: Colors.black,
      width: persistent
          ? MenuDrawer.panelWidth
          : math.min(
              MenuDrawer.panelWidth,
              MediaQuery.sizeOf(context).width * 0.82,
            ),
      elevation: persistent ? 0 : null,
      shape: const RoundedRectangleBorder(),
      child: Theme(
        data: menuTheme(),
        // Texte clair par défaut : le volet est noir.
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Builder(
            builder: (ctx) => SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Row(
                      children: [
                        const SpotSmall(size: 28),
                        const Spacer(),
                        Text(
                          s.mode.title,
                          style: const TextStyle(color: spotYellow),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey(s.shownLayers.length),
                                  initialValue: s.layer.id,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Fond de carte',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: [
                                    for (final l in s.shownLayers)
                                      DropdownMenuItem(
                                        value: l.id,
                                        child: Text(
                                          l.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (id) {
                                    s.update(
                                      () => s.layer = allBaseLayers.firstWhere(
                                        (l) => l.id == id,
                                      ),
                                    );
                                    _refresh();
                                  },
                                ),
                              ),
                              // Version web : pas de cartes hors ligne, le
                              // logo ouvre les réglages des cartes. Ailleurs
                              // ils sont dans Paramètres > Cartes.
                              if (kIsWeb)
                                IconButton(
                                  tooltip: 'Réglages des cartes',
                                  onPressed: () async {
                                    await w.onMapSettings();
                                    _refresh();
                                  },
                                  icon: const SpotLogo(size: 30, mono: true),
                                )
                              else
                                _downloadButton(ctx),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Divider(color: Colors.white24, height: 8),
                        for (final id in w.flux)
                          SwitchListTile(
                            secondary: Icon(fluxInfo(id).$2),
                            title: Text(fluxInfo(id).$1),
                            value: w.isOn(id),
                            onChanged: (_) async {
                              await w.onToggle(id, ctx);
                              _refresh();
                            },
                          ),
                      ],
                    ),
                  ),
                  const Divider(color: Colors.white24, height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        // Version web : enregistrement et position grisés,
                        // un appui renvoie vers l'appli Android.
                        if (kIsWeb) ...[
                          if (s.mode == SpotMode.neige)
                            const AppOnlyButton(
                              icon: Icons.fiber_manual_record,
                              label: 'Enregistrer',
                            ),
                          const AppOnlyButton(
                            icon: Icons.location_searching,
                            label: 'Ma position',
                          ),
                        ] else if (w.showRecord && SortieSettings.enabled.value)
                          _sortieButton(() async {
                            if (!persistent) Navigator.pop(ctx);
                            await w.onSortie();
                          })
                        else if (w.showRecord)
                          _drawerButton(
                            Icon(
                              recorder.recording
                                  ? Icons.stop
                                  : Icons.fiber_manual_record,
                              color: recorder.recording
                                  ? Colors.red
                                  : spotYellow,
                              size: 28,
                            ),
                            recorder.recording ? 'Arrêter' : 'Trace',
                            () async {
                              if (!persistent) Navigator.pop(ctx);
                              await w.onRecord();
                            },
                          ),
                        if (!kIsWeb)
                          _drawerButton(
                            Icon(
                              w.following
                                  ? Icons.my_location
                                  : Icons.location_searching,
                              color: spotYellow,
                              size: 28,
                            ),
                            'Position',
                            () {
                              if (!persistent) Navigator.pop(ctx);
                              w.onLocate();
                            },
                          ),
                        // Paramètres : le logo soleil sobre, comme pour les
                        // réglages des cartes.
                        _drawerButton(
                          const SpotLogo(size: 28, mono: true),
                          'Menu',
                          () {
                            if (!persistent) Navigator.pop(ctx);
                            w.onSettings();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Télécharge la carte affichée ; un cercle montre la progression.
  Widget _downloadButton(BuildContext ctx) => ListenableBuilder(
    listenable: mapDownload,
    builder: (_, _) => IconButton(
      tooltip: 'Télécharger la carte affichée',
      onPressed: () => w.onDownload(ctx),
      icon: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.download,
            color: spotYellow,
            size: mapDownload.running ? 18 : 28,
          ),
          if (mapDownload.running)
            SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: spotYellow,
                value: mapDownload.total == 0
                    ? null
                    : mapDownload.done / mapDownload.total,
              ),
            ),
        ],
      ),
    ),
  );

  /// Bouton « Ma sortie » : au repos, REC (clignote) ou Pause, avec la durée.
  Widget _sortieButton(VoidCallback onTap) {
    final recorder = w.recorder;
    final rec = recorder.recording;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 28,
              child: Center(
                child: RecIcon(
                  size: 26,
                  recording: rec,
                  paused: rec && recorder.paused,
                ),
              ),
            ),
            const SizedBox(height: 4),
            if (!rec)
              const Text(
                'Ma sortie',
                style: TextStyle(fontSize: 12, color: Colors.white),
              )
            else ...[
              Text(
                recorder.paused ? 'Pause' : 'REC',
                style: TextStyle(
                  fontSize: 12,
                  color: recorder.paused ? Colors.white : recRed,
                  fontWeight: recorder.paused ? null : FontWeight.bold,
                  letterSpacing: recorder.paused ? null : 1,
                ),
              ),
              Text(
                fmtDuration(recorder.activeDuration),
                style: const TextStyle(
                  fontSize: 10.5,
                  color: Colors.white70,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _drawerButton(Widget icon, String label, VoidCallback onTap) =>
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(fontSize: 12, color: Colors.white),
              ),
            ],
          ),
        ),
      );
}
