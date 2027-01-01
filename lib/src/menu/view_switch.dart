import 'package:material_ui/material_ui.dart';

import '../spot_brand.dart';

/// Interrupteur 2D / 3D, en haut de l'écran.
class ViewSwitch extends StatelessWidget {
  const ViewSwitch({super.key, required this.on3d});
  final VoidCallback on3d;

  @override
  Widget build(BuildContext context) {
    Widget side(String label, {bool on = false, VoidCallback? onTap}) =>
        Semantics(
          button: true,
          selected: on,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Container(
              width: 46,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? spotYellow : null,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                label,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: on ? Colors.black : Colors.white,
                ),
              ),
            ),
          ),
        );
    return Material(
      color: Colors.black.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            side('2D', on: true),
            side('3D', onTap: on3d),
          ],
        ),
      ),
    );
  }
}
