import 'package:material_ui/material_ui.dart';

import '../spot_brand.dart';
import 'flux.dart';

/// Bouton à l'icône particulière : Enregistrer.
typedef ColumnButton = ({
  Widget icon,
  String label,
  String tip,
  VoidCallback onTap,
});

/// Colonne d'icônes : le fond de carte, les couches du mode, puis, toujours
/// visibles en bas, Enregistrer et le menu. [wide] :
/// grand écran, avec les noms complets.
///
/// La colonne ne connaît pas la carte : elle montre ce qu'on lui donne et
/// prévient par ses fonctions « on… ».
class IconColumn extends StatelessWidget {
  const IconColumn({
    super.key,
    required this.wide,
    required this.flux,
    required this.isOn,
    required this.onToggle,
    required this.onBase,
    required this.onMenu,
    this.record,
  });

  final bool wide;

  /// Couches proposées, dans l'ordre, et celles qui sont affichées.
  final List<String> flux;
  final bool Function(String id) isOn;
  final ValueChanged<String> onToggle;
  final VoidCallback onBase;
  final VoidCallback onMenu;

  /// Juste au-dessus du menu ; null : pas dans ce mode.
  final ColumnButton? record;

  static double widthFor({required bool wide}) => wide ? 212 : 82;

  /// Hauteur d'une icône.
  static double _row(bool wide) => wide ? 40 : 56;

  @override
  Widget build(BuildContext context) {
    const line = Divider(height: 1, thickness: 1, color: Colors.white24);
    return Container(
      width: widthFor(wide: wide),
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _item(
              Icons.map_outlined,
              wide ? 'Fond de carte' : 'Fond',
              'Fond de carte',
              onBase,
            ),
            line,
            Flexible(
              child: _FadedList(
                children: [
                  for (final id in flux)
                    _item(
                      fluxInfo(id).icon,
                      wide ? fluxInfo(id).name : fluxInfo(id).short,
                      fluxInfo(id).name,
                      () => onToggle(id),
                      on: isOn(id),
                    ),
                ],
              ),
            ),
            line,
            if (record case final r?)
              _item(null, r.label, r.tip, r.onTap, own: r.icon),
            _item(Icons.menu, 'Menu', 'Menu et réglages', onMenu),
          ],
        ),
      ),
    );
  }

  Widget _item(
    IconData? icon,
    String label,
    String tip,
    VoidCallback onTap, {
    bool? on,
    Widget? own,
  }) {
    final badge = Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ?? false ? spotYellow : null,
      ),
      child:
          own ??
          Icon(
            icon,
            size: 22,
            color: on ?? false ? Colors.black : Colors.white,
          ),
    );
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      // La place est comptée : le texte ne suit pas l'agrandissement du
      // téléphone, le nom complet reste lu à voix haute.
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: Colors.white,
        fontSize: wide ? 16.7 : 17.16,
        height: 1.2,
        fontWeight: wide ? FontWeight.w500 : FontWeight.w600,
      ),
    );
    return Semantics(
      button: true,
      toggled: on,
      label: tip,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: _row(wide),
          width: double.infinity,
          child: wide
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      badge,
                      const SizedBox(width: 10),
                      Expanded(child: text),
                    ],
                  ),
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [badge, const SizedBox(height: 1), text],
                ),
        ),
      ),
    );
  }
}

/// Liste qui défile si la place manque ; un fondu annonce la suite.
class _FadedList extends StatefulWidget {
  const _FadedList({required this.children});
  final List<Widget> children;

  @override
  State<_FadedList> createState() => _FadedListState();
}

class _FadedListState extends State<_FadedList> {
  bool _above = false, _below = false;

  bool _look(ScrollMetrics m) {
    final above = m.extentBefore > 4, below = m.extentAfter > 4;
    if (above != _above || below != _below) {
      setState(() {
        _above = above;
        _below = below;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0, 0.18, 0.82, 1],
      colors: [
        _above ? Colors.white24 : Colors.white,
        Colors.white,
        Colors.white,
        _below ? Colors.white24 : Colors.white,
      ],
    ).createShader(r),
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _look(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _look(n.metrics),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: widget.children,
          ),
        ),
      ),
    ),
  );
}
