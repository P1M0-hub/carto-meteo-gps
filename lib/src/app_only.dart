import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'share_spot.dart';
import 'spot_brand.dart';

/// Gris des boutons réservés à l'appli Android, dans la version web.
const _appOnlyGrey = Color(0xFF8A8A8A);

/// Bouton grisé du volet, dans la version web : la fonction n'existe que dans
/// l'appli Android. Un appui l'explique ([showAppOnly]).
class AppOnlyButton extends StatelessWidget {
  const AppOnlyButton({super.key, required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: () => showAppOnly(context, label),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _appOnlyGrey, size: 28),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: _appOnlyGrey),
          ),
        ],
      ),
    ),
  );
}

/// Prévient que [feature] ne marche que dans l'appli, et propose de la
/// télécharger.
Future<void> showAppOnly(BuildContext context, String feature) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141414),
        title: Text(feature),
        content: const Text(
          'Cette fonction ne marche que dans l\'appli Spot, sur Android.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fermer'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: spotYellow,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              launchUrl(
                Uri.parse(spotDownloadUrl),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('Télécharger l\'appli'),
          ),
        ],
      ),
    );
