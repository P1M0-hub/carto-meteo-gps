import 'package:material_ui/material_ui.dart';

import '../couches/layer_info.dart';
import '../couches/time_cursor.dart';
import '../place_actions.dart' show RoundBadge;
import '../settings.dart';
import '../spot_brand.dart';
import 'flux.dart';

/// Panneau du bas : la couche et son modèle, le temps, la ligne
/// des logos ([actions]) puis, sous un trait blanc, la recherche, l'étoile et le
/// soleil, qui ouvre le menu latéral. Un bouton de couleurs, sur la ligne de la
/// couche, montre ensemble le modèle et la légende. Sans
/// couche, il ne reste que les logos et la recherche ; sans couche qui dépend de
/// l'heure, pas de barre de défilement.
///
/// Le panneau ne connaît pas la carte : il montre ce qu'on lui donne et
/// prévient par ses fonctions « on… ».
class BottomPanel extends StatelessWidget {
  const BottomPanel({
    super.key,
    required this.open,
    required this.legendOpen,
    required this.onLegend,
    required this.layers,
    required this.time,
    required this.search,
    required this.credits,
    required this.onLayer,
    required this.onChoices,
    required this.actions,
    required this.onSun,
    required this.onSunLong,
    required this.onInfo,
    this.status,
  });

  /// Menu latéral ouvert : le soleil le montre.
  final bool open;

  /// Modèle et légende montrés, indépendamment du menu latéral.
  final bool legendOpen;
  final VoidCallback onLegend;

  /// Ligne tout en haut, pendant un téléchargement.
  final Widget? status;

  /// Couches affichées ; le panneau montre la première.
  final List<LayerInfo> layers;
  final TimeLine? time;
  final Widget search;
  final String credits;

  /// Réglages des couches affichées ; choix du modèle ou de la vue.
  final VoidCallback onLayer;
  final ValueChanged<LayerInfo> onChoices;

  /// Logos au-dessus de la recherche, dans l'ordre ; aucun sans lieu choisi.
  final List<Widget> actions;
  final VoidCallback onSun;
  final VoidCallback onSunLong;

  /// Sources et infos, avec la légende.
  final VoidCallback onInfo;

  /// Largeur à partir de laquelle tout tient sur trois lignes, et largeur
  /// maximale.
  static const _threeLines = 560.0;
  static const maxWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    final dark = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: spotYellow,
        brightness: Brightness.dark,
      ).copyWith(primary: spotYellow, onPrimary: Colors.black),
    );
    return Theme(
      data: dark,
      child: Material(
        color: Colors.black.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(16),
        // Un appui à côté d'un bouton ne choisit pas un lieu sur la carte.
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: LayoutBuilder(
                builder: (context, box) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _lines(
                    context,
                    box.maxWidth >= _threeLines,
                    // Clavier ouvert : la place va à la recherche.
                    MediaQuery.viewInsetsOf(context).bottom > 0,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _lines(BuildContext context, bool wide, bool typing) {
    final layer = typing ? null : layers.firstOrNull;
    final time = typing ? null : this.time;
    final legend = legendOpen ? layer?.legend : null;
    final legendBox = legend == null
        ? null
        : FittedBox(fit: BoxFit.scaleDown, child: legend);
    final left = leftHanded.value;
    // Téléphone couché : la hauteur manque, les boutons suivent la recherche.
    final oneLine = wide && MediaQuery.sizeOf(context).height < 480;
    final sun = _Sun(onTap: onSun, onLongPress: onSunLong, open: open);
    List<Widget> sided(List<Widget> l) => left ? l.reversed.toList() : l;
    return [
      if (status != null && !typing && !oneLine) status!,
      if (wide && (layer != null || time != null))
        Row(
          children: [
            if (layer != null) Expanded(child: _layerLine(layer)),
            if (layer != null && time != null) const SizedBox(width: 16),
            if (time != null) Expanded(child: TimeArrows(time)),
          ],
        )
      else ...[
        if (layer != null) _layerLine(layer),
      ],
      if (layer?.alert case final alert?) _alert(alert, layer!.zoomIn),
      if (legendOpen && layer != null) ...[
        if (!wide && legendBox != null) legendBox,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          child: Row(
            children: [
              if (wide && legendBox != null) ...[
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: legendBox,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              if (!wide || layer.message != null)
                Expanded(
                  child: Text(
                    layer.message ?? '',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ),
              const SizedBox(width: 8),
              _InfoButton(onInfo),
            ],
          ),
        ),
      ],
      ?layer?.controls,
      if (time != null) ...[if (!wide) TimeArrows(time), TimeSlider(time)],
      if (!oneLine && !typing && actions.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: sided(actions),
          ),
        ),
        Container(
          key: const ValueKey('trait'),
          height: 2,
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          color: Colors.white,
        ),
      ],
      SizedBox(
        height: 50,
        child: Row(
          children: sided([
            Expanded(child: search),
            const SizedBox(width: 8),
            if (oneLine && !typing)
              for (final b in actions) ...[b, const SizedBox(width: 8)],
            sun,
          ]),
        ),
      ),
      SizedBox(
        height: 13,
        child: Align(
          alignment: left ? Alignment.centerRight : Alignment.centerLeft,
          child: Text(
            credits,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 9, color: Colors.white60),
          ),
        ),
      ),
    ];
  }

  /// Pastille de la couche (ses réglages), puis ses vues en boutons.
  Widget _viewsLine(LayerInfo layer) {
    final more = layers.length - 1;
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Tooltip(
            message: 'Réglages des couches affichées',
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: onLayer,
              child: SizedBox(
                height: 44,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(width: 2),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: spotYellow,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        fluxInfo(layer.id).icon,
                        size: 22,
                        color: Colors.black,
                        semanticLabel: layer.title,
                      ),
                    ),
                    if (more > 0)
                      Text(
                        ' +$more',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: spotYellow,
                        ),
                      ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: _Views(layer)),
          if (layer.busy) _busy,
          ..._legendButton(layer),
        ],
      ),
    );
  }

  /// Menu du bas fermé : seulement le nom de la couche ; un appui l'ouvre.
  Widget _closedLine(LayerInfo layer) {
    final more = layers.length - 1;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onLegend,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            const SizedBox(width: 4),
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: layer.title,
                  children: [
                    if (more > 0)
                      TextSpan(
                        text: ' +$more',
                        style: const TextStyle(fontSize: 13, color: spotYellow),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (layer.busy) _busy,
            ..._legendButton(layer),
          ],
        ),
      ),
    );
  }

  /// Ouvre et ferme la légende, ou le texte court d'une couche sans légende.
  List<Widget> _legendButton(LayerInfo layer) => [
    _LegendButton(
      name: layer.legend == null
          ? 'les détails'
          : layer.views.isEmpty && layer.onChoice != null
          ? 'le modèle et la légende'
          : 'la légende',
      colours: layer.legend != null,
      open: legendOpen,
      onTap: onLegend,
    ),
  ];

  static const _busy = Padding(
    padding: EdgeInsets.only(left: 8),
    child: SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );

  Widget _layerLine(LayerInfo layer) {
    if (layer.views.isNotEmpty) return _viewsLine(layer);
    if (!legendOpen) return _closedLine(layer);
    final more = layers.length - 1;
    return SizedBox(
      height: 44,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.45),
              child: Tooltip(
                message: 'Réglages des couches affichées',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onLayer,
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            layer.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (more > 0)
                          Text(
                            ' +$more',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: spotYellow,
                            ),
                          ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: layer.onChoice == null
                  ? Text(
                      layer.source,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.white70,
                      ),
                    )
                  : _choices(layer),
            ),
            if (layer.busy) _busy,
            ..._legendButton(layer),
          ],
        ),
      ),
    );
  }

  /// Modèle ou vue affichés ; un appui ouvre les choix.
  Widget _choices(LayerInfo layer) => Tooltip(
    message: layer.choicesTitle,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => onChoices(layer),
      child: SizedBox(
        height: 44,
        child: Center(
          child: Container(
            height: 32,
            padding: const EdgeInsets.fromLTRB(12, 0, 4, 0),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white54),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    layer.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const Icon(Icons.arrow_drop_down, size: 22),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _alert(String text, bool zoomIn) {
    final color = zoomIn ? const Color(0xFFFFD54F) : Colors.red.shade300;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            zoomIn ? Icons.zoom_in : Icons.error_outline,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bouton de la légende : quatre couleurs ([colours]) ou des lignes de texte ;
/// jaune quand elle est ouverte.
class _LegendButton extends StatelessWidget {
  const _LegendButton({
    required this.name,
    required this.colours,
    required this.open,
    required this.onTap,
  });
  final String name;
  final bool colours;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = open ? Colors.black : Colors.white;
    return Tooltip(
      message: '${open ? 'Fermer' : 'Ouvrir'} $name',
      child: Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: SizedBox(
              width: 50,
              height: 44,
              child: Center(
                child: Container(
                  height: 32,
                  decoration: BoxDecoration(
                    color: open ? spotYellow : null,
                    border: open ? null : Border.all(color: Colors.white54),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (colours)
                        ClipOval(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final c in const [
                                Color(0xFF3219FF),
                                Color(0xFF2E9440),
                                Color(0xFFFFEB3B),
                                Color(0xFFFF1E00),
                              ])
                                Container(width: 4.5, height: 18, color: c),
                            ],
                          ),
                        )
                      else
                        Icon(Icons.notes, size: 18, color: ink),
                      const SizedBox(width: 2),
                      Icon(
                        open ? Icons.expand_more : Icons.expand_less,
                        size: 18,
                        color: ink,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// « Sources et infos » : ce que montre la couche, et les sources.
class _InfoButton extends StatelessWidget {
  const _InfoButton(this.onTap);
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: Colors.white54),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      minimumSize: const Size(0, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: const Icon(Icons.info_outline, size: 19, color: spotYellow),
    label: const Text(
      'Sources et infos',
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );
}

/// Vues d'une couche, côte à côte ; celle qui est affichée en jaune.
class _Views extends StatelessWidget {
  const _Views(this.layer);
  final LayerInfo layer;

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      height: 36,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18)),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: Colors.white54),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          for (final (i, (id, name)) in layer.views.indexed) ...[
            if (i > 0) Container(width: 1, color: Colors.white54),
            Expanded(
              child: Semantics(
                button: true,
                selected: id == layer.choice,
                child: Material(
                  color: id == layer.choice ? spotYellow : Colors.transparent,
                  child: InkWell(
                    onTap: () => layer.onChoice?.call(id),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: id == layer.choice
                                  ? Colors.black
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Bouton rond de la ligne des logos.
class PanelButton extends StatelessWidget {
  const PanelButton({
    super.key,
    required this.tip,
    required this.onTap,
    required this.child,
  });
  final String tip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: RoundBadge.button,
          child: RoundBadge(size: RoundBadge.button, child: child),
        ),
      ),
    ),
  );
}

/// Le soleil : ouvre et ferme le menu latéral ; un appui long ouvre
/// le menu. Il brille trois fois à l'ouverture de la carte.
class _Sun extends StatelessWidget {
  const _Sun({
    required this.onTap,
    required this.onLongPress,
    required this.open,
  });
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool open;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: open,
    label: open ? 'Fermer les couches' : 'Ouvrir les couches',
    child: SizedBox(
      width: 46,
      height: 50,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SpotDot(
            layout: SpotLayout(
              origin: Offset.zero,
              scale: 1,
              dot: const Rect.fromLTWH(0, 2, 46, 46),
            ),
            pulses: 3,
            onTap: onTap,
            onLongPress: onLongPress,
          ),
        ],
      ),
    ),
  );
}
