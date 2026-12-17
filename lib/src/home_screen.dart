import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'map_screen.dart';
import 'settings.dart';
import 'spot_brand.dart';

/// Écran d'accueil de Spot : fond noir et « Spot. » seul. Toucher l'écran
/// ouvre la carte.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  void _open(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const MapScreen(),
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = spotLayout(MediaQuery.sizeOf(context));
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _open(context),
          child: Stack(
            fit: StackFit.expand,
            children: [
              SpotWord(layout: layout),
              SpotDot(
                layout: layout,
                pulses: null,
                onTap: () => _open(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Saisie de la clé gratuite Windy Webcams.
Future<void> showWindyKeyDialog(BuildContext context) async {
  final ctrl = TextEditingController(text: windyKey.value);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Clé webcams Windy'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Les positions et images des webcams viennent de Windy. '
            'La clé est gratuite : créez un compte sur api.windy.com, '
            'menu « API keys », produit « Webcams API », puis collez la '
            'clé ici.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: 'Clé',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Enregistrer'),
        ),
      ],
    ),
  );
  if (ok == true) await setWindyKey(ctrl.text);
}
