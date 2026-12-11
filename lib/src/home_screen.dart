import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'layers.dart';
import 'map_screen.dart';
import 'settings.dart';
import 'weather.dart';
import 'weather_sheet.dart';

/// Écran d'accueil de Spot : la photo en plein écran, le nom, le choix du
/// mode (Neige ou Vent) et quelques options.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  void _open(BuildContext context, SpotMode mode) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => MapScreen(mode: mode),
        transitionDuration: const Duration(milliseconds: 500),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset('assets/accueil.jpg', fit: BoxFit.cover),
            // Dégradés pour que le texte reste lisible sur la photo.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x99000000),
                    Color(0x00000000),
                    Color(0x00000000),
                    Color(0xCC000000),
                  ],
                  stops: [0, 0.3, 0.55, 1],
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
                child: Column(
                  children: [
                    const Text(
                      'SPOT',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 56,
                        fontWeight: FontWeight.w200,
                        letterSpacing: 14,
                      ),
                    ),
                    const Text(
                      'Utilisons les données libres',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 16,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: _ModeButton(
                            icon: Icons.ac_unit,
                            label: 'Mode Neige',
                            onTap: () => _open(context, SpotMode.neige),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _ModeButton(
                            icon: Icons.air,
                            label: 'Mode Vent',
                            onTap: () => _open(context, SpotMode.vent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => showOptionsSheet(context),
                      icon: const Icon(Icons.settings),
                      label: const Text('Options'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.15),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Colors.white54),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 40),
              const SizedBox(height: 8),
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 17),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Options générales : fond de carte au démarrage, modèle météo, clé des
/// webcams.
Future<void> showOptionsSheet(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  var layerId = p.getString('layer') ?? allBaseLayers.first.id;
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Fond de carte',
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
            ),
            RadioGroup<String>(
              groupValue: layerId,
              onChanged: (id) {
                if (id == null) return;
                p.setString('layer', id);
                setSheet(() => layerId = id);
              },
              child: Column(
                children: [
                  for (final l in allBaseLayers)
                    RadioListTile<String>(
                      dense: true,
                      value: l.id,
                      title: Text(l.name),
                    ),
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Modèle météo'),
              subtitle: ValueListenableBuilder<WeatherModel>(
                valueListenable: selectedModel,
                builder: (_, m, _) => Text('${m.name} · ${m.detail}'),
              ),
              onTap: () => showModelPicker(ctx),
            ),
            ListTile(
              leading: const Icon(Icons.videocam),
              title: const Text('Clé webcams (Windy)'),
              subtitle: ValueListenableBuilder<String>(
                valueListenable: windyKey,
                builder: (_, k, _) => Text(
                  k.isEmpty ? 'Non renseignée' : 'Renseignée',
                ),
              ),
              onTap: () => showWindyKeyDialog(ctx),
            ),
          ],
        ),
      ),
    ),
  );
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
