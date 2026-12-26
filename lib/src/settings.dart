import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'spot_server.dart';

/// Les modes de Spot, choisis dans le Menu. [name] est enregistré sur le
/// téléphone : pour renommer un mode, ne changer que [title].
enum SpotMode {
  neige('Spot Neige', 'L\'appli pour les sports de neige'),
  vent('Spot Vent', 'L\'appli pour naviguer'),

  /// La météo simplement : ni neige, ni balises de vent.
  simple('Spotidien', 'La météo au quotidien');

  const SpotMode(this.title, this.slogan);
  final String title;
  final String slogan;

  /// Données de neige (hauteur, cumuls, avalanches) : mode Neige seulement.
  /// La neige qui tombe reste montrée partout.
  bool get showsSnow => this == neige;
}

/// Clé gratuite de l'API Windy Webcams (https://api.windy.com/keys).
/// Celle saisie dans l'app, sinon celle fournie à la compilation
/// (--dart-define=WINDY_KEY=..., secret du dépôt), sinon vide.
final windyKey = ValueNotifier<String>('');

/// Jamais dans la version web : la clé y serait lisible par tous. Chacun y
/// saisit alors sa propre clé dans Paramètres > Comptes.
const _builtInWindyKey = kIsWeb ? '' : String.fromEnvironment('WINDY_KEY');

/// Vrai s'il faut une clé pour voir les webcams : aucune saisie ni intégrée,
/// et pas de serveur Spot qui ait la sienne.
bool get windyKeyNeeded => windyKey.value.isEmpty && !serverHas('webcams');

/// Gaucher : le logo soleil, le volet et le retour à la carte passent à
/// gauche. Choisi en bas des Paramètres, gardé d'un lancement à l'autre.
final leftHanded = ValueNotifier<bool>(false);

Future<void> setLeftHanded(bool v) async {
  leftHanded.value = v;
  final p = await SharedPreferences.getInstance();
  await p.setBool('leftHanded', v);
}

Future<void> loadSettings() async {
  final p = await SharedPreferences.getInstance();
  leftHanded.value = p.getBool('leftHanded') ?? false;
  final saved = p.getString('windyKey') ?? '';
  windyKey.value = saved.isNotEmpty ? saved : _builtInWindyKey;
}

Future<void> setWindyKey(String key) async {
  windyKey.value = key.trim();
  final p = await SharedPreferences.getInstance();
  await p.setString('windyKey', windyKey.value);
}
