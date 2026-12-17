import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Les deux modes de Spot, choisis sur l'écran d'accueil.
enum SpotMode {
  neige('Neige'),
  vent('Vent');

  const SpotMode(this.label);
  final String label;
}

/// Clé gratuite de l'API Windy Webcams (https://api.windy.com/keys).
/// Vide tant que l'utilisateur ne l'a pas saisie.
final windyKey = ValueNotifier<String>('');

Future<void> loadSettings() async {
  final p = await SharedPreferences.getInstance();
  windyKey.value = p.getString('windyKey') ?? '';
}

Future<void> setWindyKey(String key) async {
  windyKey.value = key.trim();
  final p = await SharedPreferences.getInstance();
  await p.setString('windyKey', windyKey.value);
}
