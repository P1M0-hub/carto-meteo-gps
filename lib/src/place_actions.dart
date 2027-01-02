import 'package:material_ui/material_ui.dart';

import 'logos.dart';

/// Petites icônes ronds affichés sous le nom du lieu choisi : météogramme et
/// météo en 3D.
class PlaceActions extends StatelessWidget {
  const PlaceActions({super.key, required this.onGram, this.on3d, this.onFace});
  final VoidCallback onGram;

  /// Absent quand la 3D n'est pas disponible (ordinateur sans navigateur).
  final VoidCallback? on3d;

  /// Face en 3D (Spot V3 test) ; absent ailleurs.
  final VoidCallback? onFace;

  static Widget _round(String tip, Widget child, VoidCallback onTap) => Tooltip(
    message: tip,
    child: GestureDetector(
      onTap: onTap,
      child: RoundBadge(child: child),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _round('Météogramme', const LogoIcon(ViewLogo.gram), onGram),
      if (on3d case final f?) ...[
        const SizedBox(width: 8),
        _round('Météo en 3D', const LogoIcon(ViewLogo.meteo3d), f),
      ],
      if (onFace case final f?) ...[
        const SizedBox(width: 8),
        _round('Face en 3D', const LogoIcon(ViewLogo.face), f),
      ],
    ],
  );
}

/// Rond bleu nuit cerclé de blanc des icônes météogramme et 3D.
class RoundBadge extends StatelessWidget {
  const RoundBadge({super.key, required this.child, this.size = 34});
  final Widget child;
  final double size;

  /// Taille des ronds du panneau du bas.
  static const button = 46.0;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: const Color(0xFF0A2540),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: size >= 30 ? 2 : 1.5),
      boxShadow: const [BoxShadow(blurRadius: 5, color: Colors.black38)],
    ),
    child: child,
  );
}
