import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

import '../layers.dart';
import '../offline.dart';
import '../spot_brand.dart';
import '../tile_buffer.dart';
import '../tile_tints.dart';
import 'map_settings.dart';
import 'menu_theme.dart';

/// Ouvre les réglages des cartes : fonds proposés, fond des couches et mode
/// gris, téléchargements. [camera] : la carte affichée, zone à télécharger.
Future<void> openMapSettings(
  BuildContext context, {
  required MapSettings settings,
  required MapCamera Function() camera,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => Theme(
      data: menuTheme(),
      child: MapSettingsPage(settings: settings, camera: camera),
    ),
  ),
);

class MapSettingsPage extends StatefulWidget {
  const MapSettingsPage({
    super.key,
    required this.settings,
    required this.camera,
  });
  final MapSettings settings;
  final MapCamera Function() camera;

  @override
  State<MapSettingsPage> createState() => _MapSettingsPageState();
}

class _MapSettingsPageState extends State<MapSettingsPage> {
  @override
  Widget build(BuildContext ctx) {
    final s = widget.settings;
    void upd(VoidCallback f) => setState(() => s.update(f));

    final title = Theme.of(ctx).textTheme.titleSmall
        ?.copyWith(color: spotYellow, letterSpacing: 1.5);
    Widget section(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
      child: Text(t.toUpperCase(), style: title),
    );
    void download(String baseId) {
      final cam = widget.camera();
      Navigator.of(ctx).push(
        MaterialPageRoute<void>(
          builder: (_) => Theme(
            data: menuTheme(),
            child: DownloadScreen(
              bounds: cam.visibleBounds,
              zoom: cam.zoom,
              baseLayerId: baseId,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Row(
          children: [
            SpotLogo(size: 26, mono: true),
            SizedBox(width: 10),
            Text('Réglages des cartes'),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          section('Cartes proposées'),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Fonds affichés dans le menu « Fond de carte ».',
              style: TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ),
          for (final (i, l) in allBaseLayers.indexed) ...[
            CheckboxListTile(
              dense: true,
              title: Text(baseName(l, s.mode)),
              value: s.shownLayerIds.contains(l.id),
              onChanged: (v) => upd(() {
                if (v ?? false) {
                  s.shownLayerIds.add(l.id);
                } else if (s.shownLayerIds.length > 1) {
                  s.shownLayerIds.remove(l.id);
                }
              }),
            ),
            // Après le dernier fond d'une famille : ses surcouches.
            if (overlaysFor(l.id).isNotEmpty &&
                (i + 1 == allBaseLayers.length ||
                    overlaysFor(allBaseLayers[i + 1].id) != overlaysFor(l.id)))
              Padding(
                padding: const EdgeInsets.only(left: 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 16, top: 2),
                      child: Text(
                        'Afficher :',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                    for (final o in overlaysFor(l.id))
                      CheckboxListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        title: Text(o.name),
                        value: s.overlayIds.contains(o.id),
                        onChanged: (v) => upd(
                          () => (v ?? false)
                              ? s.overlayIds.add(o.id)
                              : s.overlayIds.remove(o.id),
                        ),
                      ),
                  ],
                ),
              ),
          ],
          section('Carte pour les couches'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Pour ${s.mode.title} : chaque mode garde son réglage.',
              style: const TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: DropdownButtonFormField<String>(
              initialValue: s.layerBaseId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Fond quand une couche est affichée',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(
                  value: 'same',
                  child: Text('Le fond choisi dans le menu'),
                ),
                for (final l in allBaseLayers)
                  DropdownMenuItem(
                    value: l.id,
                    child: Text(
                      baseName(l, s.mode),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (id) => upd(() => s.layerBaseId = id ?? 'same'),
            ),
          ),
          CheckboxListTile(
            title: const Text('Mode gris'),
            subtitle: const Text('Fond en gris pour mieux lire les couches'),
            value: s.greyMode,
            onChanged: (v) => upd(() => s.greyMode = v ?? true),
          ),
          // Version web : pas de stockage de fichiers, donc pas de cartes
          // hors ligne (le navigateur garde déjà un cache des tuiles vues).
          if (!kIsWeb) ...[
            section('Mémoire OpenTopoMap'),
            const _TileBufferSetting(),
            section('Téléchargements'),
            ListTile(
              leading: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Télécharger la zone affichée'),
              subtitle: Text(
                'Fond « ${baseName(s.layer, s.mode)} », utilisable sans réseau. '
                'Les zones déjà téléchargées sont listées et supprimables.',
              ),
              onTap: () => download(s.layer.id),
            ),
            if (s.layerBaseId != 'same' && s.layerBaseId != s.layer.id)
              ListTile(
                leading: const Icon(Icons.layers_outlined),
                title: const Text('Télécharger la carte des couches'),
                subtitle: Text(
                  allBaseLayers
                      .firstWhere(
                        (l) => l.id == s.layerBaseId,
                        orElse: () => s.layer,
                      )
                      .name,
                ),
                onTap: () => download(s.layerBaseId),
              ),
          ],
        ],
      ),
    );
  }
}

/// Place laissée aux tuiles OpenTopoMap déjà vues.
class _TileBufferSetting extends StatefulWidget {
  const _TileBufferSetting();

  @override
  State<_TileBufferSetting> createState() => _TileBufferSettingState();
}

class _TileBufferSettingState extends State<_TileBufferSetting> {
  final _buffer = TileBuffer.instance;
  int _used = 0;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure([Future<void>? change]) async {
    await change;
    final used = await _buffer.size();
    if (mounted) setState(() => _used = used);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Les cartes déjà vues restent sur le téléphone et se réaffichent '
          'sans attendre. Quand la place est prise, les moins consultées sont '
          'remplacées.',
          style: TextStyle(color: Colors.white60, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final mb in tileBufferChoices)
              ChoiceChip(
                label: Text(mb < 1000 ? '$mb Mo' : '${mb ~/ 1000} Go'),
                selected: _buffer.limitMb == mb,
                onSelected: (_) => _measure(_buffer.setLimit(mb)),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(child: Text('${formatBytes(_used)} utilisés')),
            TextButton(
              onPressed: _used == 0 ? null : () => _measure(_buffer.clear()),
              child: const Text('Vider'),
            ),
          ],
        ),
      ],
    ),
  );
}
