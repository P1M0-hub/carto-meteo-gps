import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'spot_server.dart';
import 'v3.dart';

/// Comptage anonyme des utilisateurs de Spot.
///
/// Au premier lancement, l'appli tire au hasard un numéro (32 caractères) qui
/// ne dit rien de la personne ni de l'appareil. Une fois par jour au plus,
/// elle envoie au serveur de Spot ce numéro, la plateforme et la version.
/// Le serveur n'en garde qu'une empreinte, avec le jour : pas d'adresse IP,
/// pas de position. Résultats : https://spot.maxofficine.fr/stats
///
/// Désactivable dans Paramètres > Comptes.

/// Adresse du serveur qui compte (--dart-define=SPOT_STATS=… pour une autre).
const _statsApi = String.fromEnvironment(
  'SPOT_STATS',
  defaultValue: 'https://spot.maxofficine.fr/api/index.php',
);

const _kId = 'usageId';
const _kLastDay = 'usageLastDay';
const _kEnabled = usageEnabledKey;

/// Réglage « Compter mon utilisation » (aussi lu pour les plantages).
const usageEnabledKey = 'usageEnabled';

/// Vrai si l'utilisateur accepte le comptage (oui par défaut).
final usageEnabled = ValueNotifier<bool>(true);

Future<void> setUsageEnabled(bool on) async {
  usageEnabled.value = on;
  final p = await SharedPreferences.getInstance();
  await p.setBool(_kEnabled, on);
}

/// Numéro tiré au hasard : 16 octets en hexadécimal.
String newUsageId([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(
    16,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// Plateforme envoyée au serveur : android, web, windows…
String get usagePlatform {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.windows => 'windows',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.linux => 'linux',
    _ => 'android',
  };
}

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Envoie le signal du jour s'il n'est pas déjà parti. Ne bloque jamais
/// l'appli et ne signale aucune erreur : sans réseau, on réessaiera au
/// prochain lancement.
Future<void> sendDailyUsagePing({
  http.Client? client,
  DateTime? now,
  String? version,
}) async {
  if (isV3) return; // l'appli d'essai ne fausse pas les statistiques
  try {
    final p = await SharedPreferences.getInstance();
    usageEnabled.value = p.getBool(_kEnabled) ?? true;
    if (!usageEnabled.value) return;
    final today = _day(now ?? DateTime.now());
    if (p.getString(_kLastDay) == today) return;
    var id = p.getString(_kId) ?? '';
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) {
      id = newUsageId();
      await p.setString(_kId, id);
    }
    final v = version ?? (await PackageInfo.fromPlatform()).version;
    // La version web hébergée avec le serveur l'appelle à côté d'elle.
    final base = serverFound ? serverUri('ping') : Uri.parse(_statsApi);
    final uri = base.replace(
      queryParameters: {'r': 'ping', 'id': id, 'p': usagePlatform, 'v': v},
    );
    final c = client ?? http.Client();
    final res = await c.get(uri).timeout(const Duration(seconds: 8));
    if (res.statusCode == 200) await p.setString(_kLastDay, today);
  } catch (_) {
    // Pas de réseau ou serveur absent : tant pis, ce sera pour la prochaine fois.
  }
}
