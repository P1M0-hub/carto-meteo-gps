import 'package:material_ui/material_ui.dart';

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
      _round('Météogramme', const GramIcon(), onGram),
      if (on3d case final f?) ...[
        const SizedBox(width: 8),
        _round('Météo en 3D', const Text3d(), f),
      ],
      if (onFace case final f?) ...[
        const SizedBox(width: 8),
        _round(
          'Face en 3D',
          const Icon(Icons.landscape, size: 20, color: Colors.white),
          f,
        ),
      ],
    ],
  );
}

/// Boutons du lieu choisi, dans le bandeau : météogramme et météo en 3D.
class PlaceButtons extends StatelessWidget {
  const PlaceButtons({super.key, required this.onGram, this.on3d, this.onFace});
  final VoidCallback onGram;

  /// Absent quand la 3D n'est pas disponible (ordinateur sans navigateur).
  final VoidCallback? on3d;

  /// Face en 3D (Spot V3 test) ; absent ailleurs.
  final VoidCallback? onFace;

  static Widget _button(String label, Widget icon, VoidCallback onTap) =>
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF0A2540),
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white70),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size(0, 40),
        ),
        icon: icon,
        label: Text(label),
        onPressed: onTap,
      );

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      _button('Météogramme', const GramIcon(size: 18), onGram),
      if (on3d case final f?) _button('Météo 3D', const Text3d(), f),
      if (onFace case final f?)
        _button('Face en 3D', const Icon(Icons.landscape, size: 18), f),
    ],
  );
}

/// Rond bleu nuit cerclé de blanc des icônes météogramme et 3D.
class RoundBadge extends StatelessWidget {
  const RoundBadge({super.key, required this.child, this.size = 34});
  final Widget child;
  final double size;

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

/// Texte « 3D » de l'icône de la météo en 3D.
class Text3d extends StatelessWidget {
  const Text3d({super.key, this.fontSize = 12});
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text(
    '3D',
    style: TextStyle(
      color: Colors.white,
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      height: 1,
    ),
  );
}

/// Dessin du météogramme, à la taille voulue.
class GramIcon extends StatelessWidget {
  const GramIcon({super.key, this.size = 20});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const GramIconPainter());
}

/// Icône du météogramme : barres de pluie bleues et courbe de température.
class GramIconPainter extends CustomPainter {
  const GramIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final bar = Paint()..color = const Color(0xFF4FA3FF);
    for (final (x, y) in [(4.0, 15.0), (10.5, 12.0), (17.0, 16.5)]) {
      canvas.drawRRect(
        RRect.fromLTRBR(x * k, y * k, (x + 3) * k, 20 * k, Radius.circular(k)),
        bar,
      );
    }
    final curve = Path()
      ..moveTo(3 * k, 10.5 * k)
      ..cubicTo(6 * k, 5 * k, 9 * k, 9.5 * k, 12 * k, 7 * k)
      ..cubicTo(15 * k, 4.5 * k, 17.5 * k, 4 * k, 21 * k, 6.5 * k);
    canvas.drawPath(
      curve,
      Paint()
        ..color = const Color(0xFFFF5C5C)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * k
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(GramIconPainter old) => false;
}
