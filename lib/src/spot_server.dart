import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;

/// Serveur PHP de Spot (dossier server/ du dépôt), facultatif.
///
/// La version web ne peut pas appeler elle-même Camptocamp, Skitour, l'API
/// des stations SLF (pas d'en-têtes CORS) ni utiliser les clés Skitour et
/// Windy (elles seraient lisibles par tous). Quand le site est hébergé avec
/// le dossier api/ du serveur, celui-ci relaie ces sources, garde les clés
/// et met les réponses en cache.
///
/// Adresse : SPOT_API (--dart-define=SPOT_API=https://…/api/index.php),
/// sinon « api/index.php » à côté du site. Sur GitHub Pages il n'y a pas de
/// PHP : la détection échoue et la version web reste comme avant.

/// Serveur de Spot en ligne, appelé aussi par l'appli Android
/// (--dart-define=SPOT_STATS=… pour un autre).
const spotCloudApi = String.fromEnvironment(
  'SPOT_STATS',
  defaultValue: 'https://spot.maxofficine.fr/api/index.php',
);

const _configured = String.fromEnvironment('SPOT_API');

Uri? _base;
Set<String> _features = const {};

/// Vrai si le serveur est joignable et propose [feature] :
/// outings (Camptocamp), skitour, webcams (Windy), slf (stations).
bool serverHas(String feature) => _base != null && _features.contains(feature);

/// Vrai si un serveur Spot a été trouvé (version web hébergée avec lui).
bool get serverFound => _base != null;

/// Adresse du service [route] du serveur, avec les paramètres [query].
Uri serverUri(String route, [Map<String, String>? query]) =>
    _base!.replace(queryParameters: {'r': route, ...?query});

/// Cherche le serveur (version web seulement, ou SPOT_API fourni).
Future<void> detectServer({http.Client? client}) async {
  if (!kIsWeb && _configured.isEmpty) return;
  final base = _configured.isNotEmpty
      ? Uri.parse(_configured)
      : Uri.base.removeFragment().resolve('api/index.php');
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(base.replace(queryParameters: {'r': 'status'}))
        .timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) return;
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is! Map || j['ok'] != true || j['features'] is! List) return;
    _features = {for (final f in j['features'] as List) '$f'};
    _base = base;
  } catch (_) {
    // Pas de serveur (GitHub Pages, hébergement sans PHP) : rien à faire.
  }
}
