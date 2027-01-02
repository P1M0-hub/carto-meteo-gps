import 'package:material_ui/material_ui.dart';

import '../place_actions.dart' show RoundBadge;
import '../spot_brand.dart';
import 'trip_prep.dart';

/// Sac à dos avec une flèche de téléchargement, choisi par François le
/// 2 janvier 2027.
class BackpackIcon extends StatelessWidget {
  const BackpackIcon({super.key, this.size = 25});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _BackpackPainter());
}

class _BackpackPainter extends CustomPainter {
  const _BackpackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final fill = Paint()..color = Colors.white;
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Le sac, ses deux poches et sa poignée.
    canvas
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          5.5,
          4,
          18.5,
          22,
          topLeft: const Radius.circular(6.5),
          topRight: const Radius.circular(6.5),
          bottomLeft: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        ),
        fill,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          1.8,
          13,
          4.3,
          20,
          topLeft: const Radius.circular(1.5),
          bottomLeft: const Radius.circular(1.2),
        ),
        fill,
      )
      ..drawRRect(
        RRect.fromLTRBAndCorners(
          19.7,
          13,
          22.2,
          20,
          topRight: const Radius.circular(1.5),
          bottomRight: const Radius.circular(1.2),
        ),
        fill,
      )
      ..drawPath(
        Path()
          ..moveTo(9.3, 4.5)
          ..lineTo(9.3, 3.2)
          ..quadraticBezierTo(9.3, 1.8, 10.7, 1.8)
          ..lineTo(13.3, 1.8)
          ..quadraticBezierTo(14.7, 1.8, 14.7, 3.2)
          ..lineTo(14.7, 4.5),
        line(Colors.white, 1.8),
      )
      ..drawPath(
        Path()
          ..moveTo(12, 9)
          ..lineTo(12, 17.5)
          ..moveTo(8.6, 14.3)
          ..lineTo(12, 17.7)
          ..lineTo(15.4, 14.3),
        line(const Color(0xFF0A2540), 2.3),
      );
  }

  @override
  bool shouldRepaint(_BackpackPainter old) => false;
}

/// Bouton « Préparer sa sortie » de la ligne du bas : le sac à dos,
/// l'avancement pendant le téléchargement, une coche quand une zone est prête.
class TripButton extends StatelessWidget {
  const TripButton({super.key, required this.prep, required this.onTap});
  final TripPrep prep;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prep,
    builder: (context, _) {
      final ready = prep.zones.any((z) => z.complete);
      return Tooltip(
        message: 'Préparer sa sortie',
        child: Semantics(
          button: true,
          value: prep.running
              ? '${prep.percent} %'
              : ready
              ? 'zone prête'
              : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              width: RoundBadge.button,
              height: RoundBadge.button,
              child: Stack(
                alignment: Alignment.center,
                children: prep.running
                    ? [
                        SizedBox.square(
                          dimension: 44,
                          child: CircularProgressIndicator(
                            value: prep.percent / 100,
                            strokeWidth: 4,
                            color: spotYellow,
                            backgroundColor: Colors.white30,
                          ),
                        ),
                        Text(
                          '${prep.percent}%',
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                            color: spotYellow,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ]
                    : [
                        const RoundBadge(
                          size: RoundBadge.button,
                          child: BackpackIcon(size: 28),
                        ),
                        if (ready)
                          const Positioned(
                            right: 0,
                            bottom: 0,
                            child: CircleAvatar(
                              radius: 8.5,
                              backgroundColor: spotYellow,
                              child: Icon(
                                Icons.check,
                                size: 14,
                                color: Colors.black,
                              ),
                            ),
                          ),
                      ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
