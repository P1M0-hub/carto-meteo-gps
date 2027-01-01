import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../couches/layer_info.dart';
import '../couches/map_layer.dart' show LayerOpacity;
import '../map_download.dart';
import '../spot_brand.dart';
import '../tile_tints.dart';
import 'choice_sheet.dart';
import 'map_settings.dart';

/// Choix du fond de carte du mode, téléchargement et réglages des cartes.
Future<void> showBasePanel(
  BuildContext context, {
  required MapSettings settings,
  required VoidCallback onDownload,
  required VoidCallback onMapSettings,
}) => showPanel<void>(
  context,
  title: 'Fond de carte',
  children: (ctx) => [
    for (final l in settings.shownLayers)
      PanelChoice(
        label: baseName(l, settings.mode),
        selected: l.id == settings.layer.id,
        onTap: () {
          Navigator.pop(ctx);
          settings.update(() => settings.layer = l);
        },
      ),
    const Divider(color: Colors.white24),
    // Version web : pas de cartes hors ligne.
    if (!kIsWeb)
      ListenableBuilder(
        listenable: mapDownload,
        builder: (_, _) => ListTile(
          dense: true,
          leading: mapDownload.running
              ? SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    value: mapDownload.total == 0
                        ? null
                        : mapDownload.done / mapDownload.total,
                  ),
                )
              : const Icon(Icons.download, color: spotYellow),
          title: const Text(
            'Télécharger la carte affichée',
            style: TextStyle(fontSize: 15),
          ),
          onTap: () {
            Navigator.pop(ctx);
            onDownload();
          },
        ),
      ),
    ListTile(
      dense: true,
      leading: const Icon(Icons.tune, color: spotYellow),
      title: const Text('Réglages des cartes', style: TextStyle(fontSize: 15)),
      onTap: () {
        Navigator.pop(ctx);
        onMapSettings();
      },
    ),
  ],
);

/// Choix du modèle ou de la vue d'une couche.
Future<void> showLayerChoices(BuildContext context, LayerInfo layer) =>
    showPanel<void>(
      context,
      title: layer.choicesTitle,
      children: (ctx) => [
        for (final (id, name) in layer.choices)
          PanelChoice(
            label: name,
            selected: id == layer.choice,
            onTap: () {
              Navigator.pop(ctx);
              layer.onChoice!(id);
            },
          ),
      ],
    );

/// Couches affichées : transparence, réglages propres, actualiser, masquer.
/// S'il y en a plusieurs, toucher un nom la montre dans le panneau du bas.
/// [layers] est relu à chaque changement de [live].
Future<void> showLayersPanel(
  BuildContext context, {
  required List<LayerInfo> Function() layers,
  required Listenable live,
  required LayerOpacity opacity,
  required ValueChanged<String> onFocus,
  required VoidCallback onSave,
}) => showPanel<void>(
  context,
  title: 'Couches affichées',
  children: (ctx) => [
    ListenableBuilder(
      listenable: Listenable.merge([live, opacity]),
      builder: (_, _) {
        final shown = layers();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, l) in shown.indexed) ...[
              if (i > 0) const Divider(color: Colors.white24),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: shown.length == 1
                          ? Padding(
                              padding: const EdgeInsets.only(left: 20),
                              child: Text(
                                l.title,
                                style: const TextStyle(fontSize: 15),
                              ),
                            )
                          : PanelChoice(
                              label: l.title,
                              selected: i == 0,
                              onTap: () {
                                Navigator.pop(ctx);
                                onFocus(l.id);
                              },
                            ),
                    ),
                    if (l.onRefresh != null)
                      IconButton(
                        tooltip: 'Actualiser',
                        onPressed: l.busy ? null : l.onRefresh,
                        icon: const Icon(Icons.refresh),
                      ),
                    TextButton(
                      onPressed: () {
                        if (shown.length == 1) Navigator.pop(ctx);
                        l.onClose();
                      },
                      child: const Text('Masquer'),
                    ),
                  ],
                ),
              ),
              if (l.opacity)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.opacity,
                        size: 18,
                        color: Colors.white70,
                      ),
                      Expanded(
                        child: Slider(
                          value: opacity.of(l.id).clamp(0.1, 1.0),
                          min: 0.1,
                          semanticFormatterCallback: (v) =>
                              'Opacité ${(v * 100).round()} %',
                          onChanged: (v) => opacity.set(l.id, v),
                          onChangeEnd: (_) => onSave(),
                        ),
                      ),
                    ],
                  ),
                ),
              // Celles de la première sont déjà dans le panneau du bas.
              if (i > 0) ?l.controls,
              for (final (name, on, change) in l.switches)
                SwitchListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(name, style: const TextStyle(fontSize: 14)),
                  value: on,
                  onChanged: change,
                ),
            ],
          ],
        );
      },
    ),
  ],
);

/// Sources et infos : la couche affichée, la carte, puis les mentions.
Future<void> showSources(
  BuildContext context, {
  required LayerInfo? layer,
  required String base,
  required List<String> credits,
}) {
  Widget part(String head, String body) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          head,
          style: const TextStyle(
            color: spotYellow,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(body, style: const TextStyle(height: 1.35)),
      ],
    ),
  );
  return showPanel<void>(
    context,
    title: 'Sources et infos',
    children: (ctx) => [
      if (layer != null) ...[
        part(
          layer.title,
          [layer.source, ?layer.alert, ?layer.message].join('\n'),
        ),
        for (final (head, body) in layer.info ?? const <(String, String)>[])
          part(head, body),
      ],
      part('Fond de carte', base),
      part('Mentions', credits.join('\n')),
    ],
  );
}
