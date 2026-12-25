import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// « Envoyer un message à Spot » (Paramètres) : le message arrive dans la page
/// d'administration du site (onglet Messages reçus).
///
/// Sont envoyés : le texte, le contact s'il est donné, la version de Spot et
/// la plateforme (android ou web). Ni position, ni identifiant.
/// Sans réseau, le message est gardé sur le téléphone et repart au lancement
/// suivant ; l'utilisateur en est prévenu.
const _contactApi = String.fromEnvironment(
  'SPOT_STATS',
  defaultValue: 'https://spot.maxofficine.fr/api/index.php',
);

const _kPending = 'contactEnAttente';
const contactTextMax = 2000;
const contactAddressMax = 200;

/// Résultat d'un envoi.
enum ContactResult { sent, queued, refused, tooMany }

String get _platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

Future<String> _version() async {
  try {
    return (await PackageInfo.fromPlatform()).version;
  } catch (_) {
    return '';
  }
}

/// Envoie un message déjà préparé. [ContactResult.queued] : pas de réseau.
Future<ContactResult> _post(Map<String, String> m, http.Client c) async {
  try {
    final r = await c
        .post(
          Uri.parse(_contactApi).replace(queryParameters: {'r': 'contact'}),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(m),
        )
        .timeout(const Duration(seconds: 15));
    if (r.statusCode == 200) return ContactResult.sent;
    if (r.statusCode == 429) return ContactResult.tooMany;
    if (r.statusCode >= 500) return ContactResult.queued;
    return ContactResult.refused;
  } catch (_) {
    return ContactResult.queued;
  }
}

Future<List<Map<String, String>>> _pending(SharedPreferences p) async {
  try {
    return [
      for (final s in p.getStringList(_kPending) ?? const <String>[])
        Map<String, String>.from(jsonDecode(s) as Map),
    ];
  } catch (_) {
    return [];
  }
}

/// Envoie le message, ou le garde pour plus tard s'il n'y a pas de réseau.
Future<ContactResult> sendContact(
  String text,
  String address, {
  http.Client? client,
}) async {
  final m = {
    'texte': text.trim(),
    if (address.trim().isNotEmpty) 'contact': address.trim(),
    'v': await _version(),
    'p': _platform,
  };
  final c = client ?? http.Client();
  try {
    final r = await _post(m, c);
    if (r == ContactResult.queued) {
      final p = await SharedPreferences.getInstance();
      final list = await _pending(p)
        ..add(m);
      await p.setStringList(_kPending, [
        for (final x in list.reversed.take(5).toList().reversed) jsonEncode(x),
      ]);
    }
    return r;
  } finally {
    if (client == null) c.close();
  }
}

/// Au lancement : renvoie les messages gardés faute de réseau.
Future<void> flushPendingContacts({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final p = await SharedPreferences.getInstance();
    final list = await _pending(p);
    if (list.isEmpty) return;
    final rest = <Map<String, String>>[];
    for (final m in list) {
      final r = await _post(m, c);
      if (r == ContactResult.queued) rest.add(m);
    }
    await p.setStringList(_kPending, [for (final m in rest) jsonEncode(m)]);
  } catch (_) {
    // On réessaiera au prochain lancement.
  } finally {
    if (client == null) c.close();
  }
}

/// Fenêtre « Envoyer un message à Spot ».
Future<void> showContactDialog(BuildContext context) async {
  final text = TextEditingController();
  final address = TextEditingController();
  final send = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: const Text('Envoyer un message à Spot'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: text,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                maxLength: contactTextMax,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Votre message',
                  hintText: 'Une idée, un problème, une remarque…',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: address,
                maxLength: contactAddressMax,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Pour vous répondre (facultatif)',
                  hintText: 'E-mail ou téléphone',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Sont transmis : votre message, le contact si vous en '
                'donnez un, la version de Spot et le type d\'appareil. '
                'Ni position, ni identifiant.',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: text.text.trim().length < 3
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('Envoyer'),
          ),
        ],
      ),
    ),
  );
  if (send != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final r = await sendContact(text.text, address.text);
  messenger?.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 5),
      content: Text(switch (r) {
        ContactResult.sent => 'Message envoyé. Merci !',
        ContactResult.queued =>
          'Pas de réseau : le message est gardé et partira au prochain '
              'lancement de Spot avec du réseau.',
        ContactResult.tooMany =>
          'Trop de messages envoyés récemment : réessayez plus tard.',
        ContactResult.refused => 'Message refusé par le serveur.',
      }),
    ),
  );
}
