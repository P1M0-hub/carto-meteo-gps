import 'package:material_ui/material_ui.dart';

import '../settings.dart';
import '../spot_brand.dart';

/// Bas des paramètres : bandeau noir, un soleil de chaque côté. Toucher
/// un côté le choisit et ramène à la carte.
class HandBand extends StatelessWidget {
  const HandBand({super.key});

  void _chooseHand(BuildContext ctx, bool left) {
    setLeftHanded(left);
    Navigator.pop(ctx);
  }

  @override
  Widget build(BuildContext ctx) {
    final size = MediaQuery.sizeOf(ctx);
    final right = spotLayout(size);
    Widget label(String text, bool left) {
      final on = leftHanded.value == left;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _chooseHand(ctx, left),
            child: Align(
              alignment: left ? Alignment.centerLeft : Alignment.centerRight,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 16,
                  color: on ? spotYellow : Colors.white60,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final dot = right.dot;
    // Place prise par le soleil de chaque côté, marge comprise.
    final side = size.width - dot.left + 12;
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: dot.top - 12,
            bottom: 0,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black,
                border: Border(top: BorderSide(color: Colors.white24)),
              ),
            ),
          ),
          Positioned(
            left: side,
            right: side,
            top: dot.top,
            height: dot.height,
            child: Row(
              children: [label('Gaucher', true), label('Droitier', false)],
            ),
          ),
          SpotDot(
            layout: right.mirrored(size.width),
            tooltip: 'Gaucher',
            onTap: () => _chooseHand(ctx, true),
          ),
          SpotDot(
            layout: right,
            tooltip: 'Droitier',
            onTap: () => _chooseHand(ctx, false),
          ),
        ],
      ),
    );
  }
}
