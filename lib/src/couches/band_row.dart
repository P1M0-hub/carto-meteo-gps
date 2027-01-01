import 'package:material_ui/material_ui.dart';

import '../info_button.dart';
import '../snow_info.dart' show InfoSections;
import '../spot_brand.dart';
import 'map_layer.dart';

/// Ligne du bandeau du bas pour une couche : son nom, sa source ou son
/// modèle, ses boutons et sa légende.
class BandRow extends StatelessWidget {
  const BandRow({
    super.key,
    required this.host,
    required this.title,
    required this.source,
    required this.child,
    this.sources,
    this.sourceValue,
    this.onSource,
    this.onClose,
    this.onRefresh,
    this.busy = false,
    this.extra,
    this.opacityId,
    this.info,
  });

  final MapHost host;
  final String title;
  final String source;
  final Widget child;
  final List<(String, String)>? sources;
  final String? sourceValue;
  final ValueChanged<String>? onSource;
  final VoidCallback? onClose;
  final VoidCallback? onRefresh;
  final bool busy;
  final Widget? extra;

  /// Couche dont la transparence se règle ici.
  final String? opacityId;
  final (String, InfoSections)? info;

  /// Côté de la zone à toucher des boutons actualiser et masquer.
  static const _buttonSize = 44.0;

  @override
  Widget build(BuildContext context) {
    final sources = this.sources, onSource = this.onSource;
    final info = this.info, opacityId = this.opacityId;
    // De part et d'autre du titre, la même largeur : il reste centré, avec ou
    // sans bouton.
    Widget side(Widget? button) =>
        SizedBox(width: _buttonSize, height: _buttonSize, child: button);
    return DefaultTextStyle.merge(
      textAlign: TextAlign.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              side(
                busy
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : onRefresh == null
                    ? null
                    : _roundBandButton(
                        Icons.refresh,
                        'Actualiser',
                        onRefresh!,
                        filled: true,
                      ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: sources == null || onSource == null
                              ? Text(
                                  source,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.white60,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                )
                              : _sourceMenu(
                                  source,
                                  sources,
                                  sourceValue,
                                  onSource,
                                ),
                        ),
                        if (opacityId != null) ...[
                          const SizedBox(width: 8),
                          _opacitySlider(opacityId),
                        ],
                        if (info != null)
                          bandIcon(
                            Icons.info_outline,
                            'Fonctionnement et sources',
                            () => showInfo(
                              host.context,
                              title: info.$1,
                              sections: info.$2,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              side(
                onClose == null
                    ? null
                    : _roundBandButton(Icons.close, 'Masquer', onClose!),
              ),
            ],
          ),
          ?extra,
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
        ],
      ),
    );
  }

  /// Petit menu déroulant des sources d'une couche.
  Widget _sourceMenu(
    String label,
    List<(String, String)> sources,
    String? value,
    ValueChanged<String> onSource,
  ) => PopupMenuButton<String>(
    tooltip: 'Choisir la source',
    initialValue: value,
    onSelected: onSource,
    itemBuilder: (_) => [
      for (final (id, name) in sources)
        CheckedPopupMenuItem(
          value: id,
          checked: id == value,
          child: Text(name),
        ),
    ],
    child: Container(
      padding: const EdgeInsets.fromLTRB(6, 1, 2, 1),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.white38),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 18, color: Colors.white70),
        ],
      ),
    ),
  );

  /// Curseur compact de transparence d'une couche.
  Widget _opacitySlider(String id) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.opacity, size: 15, color: Colors.white70),
      SizedBox(
        width: 74,
        height: 28,
        child: SliderTheme(
          data: SliderTheme.of(host.context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: Colors.white,
            inactiveTrackColor: Colors.white24,
            thumbColor: spotYellow,
          ),
          child: Slider(
            value: host.opacity.of(id).clamp(0.1, 1.0),
            min: 0.1,
            max: 1,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onChanged: (v) => host.opacity.set(id, v),
            onChangeEnd: (_) => host.save(),
          ),
        ),
      ),
    ],
  );

  /// Bouton bien visible au bout d'une ligne du bandeau : rond blanc plein
  /// ([filled]) ou cercle à contour jaune, comme les flèches du temps.
  static Widget _roundBandButton(
    IconData icon,
    String tip,
    VoidCallback onTap, {
    bool filled = false,
  }) => IconButton(
    tooltip: tip,
    padding: EdgeInsets.zero,
    onPressed: onTap,
    icon: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? Colors.white : null,
        border: filled ? null : Border.all(color: spotYellow, width: 1.5),
      ),
      child: Icon(icon, size: 23, color: filled ? Colors.black : spotYellow),
    ),
  );
}

Widget bandIcon(IconData i, String tip, VoidCallback onTap) => IconButton(
  tooltip: tip,
  visualDensity: VisualDensity.compact,
  iconSize: 18,
  padding: EdgeInsets.zero,
  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
  icon: Icon(i),
  onPressed: onTap,
);

/// Flèche du temps dans un cercle, grisée au bout de la période.
Widget circledArrow(IconData icon, bool enabled) {
  final color = enabled ? spotYellow : Colors.white24;
  return Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: color, width: 1.5),
    ),
    child: Icon(icon, size: 26, color: color),
  );
}
