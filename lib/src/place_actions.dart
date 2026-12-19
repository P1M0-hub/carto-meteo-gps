import 'package:material_ui/material_ui.dart';

/// Petites icônes ronds affichés sous le nom du lieu choisi : météogramme et
/// météo en 3D.
class PlaceActions extends StatelessWidget {
  const PlaceActions({super.key, required this.onGram, this.on3d});
  final VoidCallback onGram;

  /// Absent quand la 3D n'est pas disponible (ordinateur sans navigateur).
  final VoidCallback? on3d;

  static Widget _round(String tip, Widget child, VoidCallback onTap) => Tooltip(
    message: tip,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF0A2540),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(blurRadius: 5, color: Colors.black38)],
        ),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _round(
        'Météogramme',
        const CustomPaint(size: Size.square(20), painter: GramIconPainter()),
        onGram,
      ),
      if (on3d case final f?) ...[
        const SizedBox(width: 8),
        _round(
          'Météo en 3D',
          const Text(
            '3D',
            style: TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
          f,
        ),
      ],
    ],
  );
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
