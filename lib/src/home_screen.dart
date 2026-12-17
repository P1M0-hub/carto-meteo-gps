import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'map_screen.dart';
import 'settings.dart';
import 'spot_brand.dart';
import 'tutorial.dart';
import 'updates.dart';

/// Écran d'accueil de Spot : fond noir et « Spot. » seul. Toucher l'écran
/// ouvre la carte. Après 4 secondes sur l'accueil, le tuto se lance seul
/// (une fois par lancement de l'app, tant qu'il est activé).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static bool _tutorialDone = false;

  @override
  void initState() {
    super.initState();
    // Nouvelle version publiée ? On le propose une fois par lancement.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => checkForUpdateOnLaunch(context),
    );
    if (!_tutorialDone && tutorialAutoEnabled) {
      Future<void>.delayed(const Duration(seconds: 4), _autoTutorial);
    }
  }

  Future<void> _autoTutorial() async {
    if (!mounted || _tutorialDone || !tutorialAutoEnabled) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _tutorialDone = true;
    await countTutorialAutoPlay();
    if (mounted) await showTutorial(context);
  }

  void _open(BuildContext context) {
    _tutorialDone = true;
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
