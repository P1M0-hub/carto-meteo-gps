import 'package:material_ui/material_ui.dart';

import 'snow_day.dart';
import 'snow_type.dart';

/// Logos par type de la saisie des sorties (`sortieNeiges`). Dessinés par
/// `tool/logos_neige.js`.
const snowLogos = {
  'Petite poudre': 'petite-poudre',
  'Poudreuse': 'poudreuse',
  'Super powder': 'super-powder',
  'Super canadian powder': 'super-canadian-powder',
  'Soupe': 'soupe',
  'Croûte': 'croute',
  'Béton': 'beton',
  'Vieille neige froide': 'vieille-neige-froide',
  'Tassée': 'tassee',
  'Travaillée par le vent': 'travaillee-par-le-vent',
  'Damé': 'dame',
  'Trafolée': 'trafolee',
  'Moquette': 'moquette',
};

/// Types dont on montre le logo : deux pour de la petite poudre sur une
/// couche regelée.
List<SnowType> snowLogoTypes(SnowType type) => switch (type) {
  SnowType.petitePoudreBeton => const [SnowType.petitePoudre, SnowType.beton],
  SnowType.petitePoudreCroute => const [SnowType.petitePoudre, SnowType.croute],
  _ => [type],
};

/// Logo d'un type de neige, à poser sur un fond sombre. Rien si le type est
/// inconnu (sortie publiée par une autre version de Spot).
class SnowLogo extends StatelessWidget {
  const SnowLogo(this.type, {super.key, this.size = 28});

  /// Nom du type, comme dans `sortieNeiges`.
  final String type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final file = snowLogos[type];
    if (file == null) return const SizedBox.shrink();
    return Image.asset(
      'assets/neige/$file.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      // Le nom est toujours écrit à côté.
      excludeFromSemantics: true,
    );
  }
}

/// Logos de [types], dans l'ordre, sans répéter deux fois de suite le même.
class SnowLogoRow extends StatelessWidget {
  const SnowLogoRow(this.types, {super.key, this.size = 28});

  /// Logos de l'évolution d'une journée.
  SnowLogoRow.day(Iterable<SnowSpan> spans, {super.key, this.size = 28})
    : types = [for (final s in spans) s.type];

  final List<SnowType> types;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shown = <SnowType>[];
    for (final t in types.expand(snowLogoTypes)) {
      if (shown.isEmpty || shown.last != t) shown.add(t);
    }
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [for (final t in shown) SnowLogo(t.label, size: size)],
    );
  }
}
