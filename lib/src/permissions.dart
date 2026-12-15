import 'package:material_ui/material_ui.dart';

/// Les situations où Spot explique une autorisation de localisation avant
/// d'afficher la fenêtre d'Android.
enum LocationPrompt {
  /// La localisation du téléphone est coupée.
  serviceOff,

  /// Spot n'a pas encore l'autorisation : Android va la demander.
  ask,

  /// L'autorisation a été refusée définitivement : il faut passer par les
  /// réglages de l'appli.
  blocked,
}

/// Court écran en français avant la demande Android. Renvoie true si
/// l'utilisateur veut continuer.
Future<bool> explainLocation(BuildContext context, LocationPrompt kind) async {
  final (title, text, action) = switch (kind) {
    LocationPrompt.serviceOff => (
      'La localisation est coupée',
      'Pour vous placer sur la carte, activez la localisation du téléphone, '
          'puis revenez dans Spot.',
      'Ouvrir le réglage',
    ),
    LocationPrompt.ask => (
      'Vous placer sur la carte',
      'Spot utilise votre position seulement pour vous montrer sur la carte '
          'et enregistrer vos traces. Elle reste sur votre téléphone.\n\n'
          'Android va vous demander l\'autorisation : choisissez « Lorsque '
          'vous utilisez l\'appli ».',
      'Continuer',
    ),
    LocationPrompt.blocked => (
      'Localisation refusée',
      'L\'autorisation a été refusée. Pour l\'activer, ouvrez les réglages '
          'de Spot, touchez « Autorisations » > « Position », puis choisissez '
          '« Autoriser seulement si l\'appli est en cours d\'utilisation ».',
      'Ouvrir les réglages',
    ),
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.my_location),
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Pas maintenant'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}
