import 'dart:math' as math;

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

/// Menu latéral : le fond de carte, les couches du mode, puis Enregistrer et
/// le menu ; l'icône et le nom sur la même ligne. Tout est visible sans
/// défilement : les lignes se partagent la hauteur donnée. [wide] : grand
/// écran, avec les noms complets.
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

  static const _pad = 4.0;

  /// Sous cette hauteur de ligne, trop petite pour le doigt, le menu passe
  /// sur deux colonnes.
  static const _minRow = 22.0;

  static ({int columns, double row}) _fit(bool wide, double height, int count) {
    // Les deux traits et les marges ne sont pas aux lignes.
    final room = math.max(0.0, height - 2 * _pad - 2);
    final most = wide ? 40.0 : 44.0;
    final one = room / count;
    return one >= _minRow
        ? (columns: 1, row: math.min(most, one))
        : (columns: 2, row: math.min(most, room / (count / 2).ceil()));
  }

  /// Largeur du menu, s'il a [height] de haut pour [count] lignes.
  static double widthFor({
    required bool wide,
    required double height,
    required int count,
  }) => (wide ? 212.0 : 134.0) * _fit(wide, height, count).columns;

  /// Lignes du menu : les couches, le fond, le menu et Enregistrer.
  static int countFor({required int flux, required bool record}) =>
      flux + (record ? 3 : 2);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final count = countFor(flux: flux.length, record: record != null);
      final (:columns, :row) = _fit(wide, box.maxHeight, count);
      const line = Divider(height: 1, thickness: 1, color: Colors.white24);
      final base = _item(
        row,
        Icons.map_outlined,
        wide ? 'Fond de carte' : 'Fond',
        'Fond de carte',
        onBase,
      );
      final layers = [
        for (final id in flux)
          _item(
            row,
            fluxInfo(id).icon,
            wide ? fluxInfo(id).name : fluxInfo(id).short,
            fluxInfo(id).name,
            () => onToggle(id),
            on: isOn(id),
          ),
      ];
      final last = [
        if (record case final r?)
          _item(row, null, r.label, r.tip, r.onTap, own: r.icon),
        _item(row, Icons.menu, 'Menu', 'Menu et réglages', onMenu),
      ];
      final List<Widget> rows;
      if (columns == 1) {
        rows = [base, line, ...layers, line, ...last];
      } else {
        final all = [base, ...layers, ...last], half = (count / 2).ceil();
        rows = [
          for (var i = 0; i < half; i++)
            Row(
              children: [
                Expanded(child: all[i]),
                Expanded(
                  child: i + half < count
                      ? all[i + half]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
        ];
      }
      return Container(
        width: widthFor(wide: wide, height: box.maxHeight, count: count),
        padding: const EdgeInsets.symmetric(vertical: _pad),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      );
    },
  );

  Widget _item(
    double row,
    IconData? icon,
    String label,
    String tip,
    VoidCallback onTap, {
    bool? on,
    Widget? own,
  }) {
    final lit = on ?? false;
    final color = lit ? Colors.black : Colors.white;
    final badge = math.min(30.0, row);
    return Semantics(
      button: true,
      toggled: on,
      label: tip,
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Material(
          color: lit ? spotYellow : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              height: row,
              child: Row(
                children: [
                  SizedBox(width: wide ? 8 : 5),
                  SizedBox(
                    width: 30,
                    child: Center(
                      child: SizedBox.square(
                        dimension: badge,
                        child: own == null
                            ? Icon(
                                icon,
                                size: math.min(22, row * .85),
                                color: color,
                              )
                            : Center(
                                child: SizedBox.square(
                                  dimension: math.min(26, row * .75),
                                  child: FittedBox(child: own),
                                ),
                              ),
                      ),
                    ),
                  ),
                  SizedBox(width: wide ? 10 : 7),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        label,
                        maxLines: 1,
                        // La place est comptée : le texte ne suit pas
                        // l'agrandissement du téléphone, le nom complet reste
                        // lu à voix haute.
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          color: color,
                          fontSize: math.min(wide ? 16.7 : 17.16, row * .5),
                          height: 1.2,
                          fontWeight: wide ? FontWeight.w500 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
