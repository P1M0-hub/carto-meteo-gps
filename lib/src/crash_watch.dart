import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_ping.dart';
import 'v3.dart';

/// Surveillance des plantages de Spot.
///
/// - Toute erreur grave non rattrapée est notée dans le téléphone.
/// - Un démarrage qui n'arrive pas jusqu'au premier écran est noté aussi,
///   au lancement suivant (l'appli s'est arrêtée en route).
///
/// Au lancement suivant, [lastRunHadProblem] est vrai : si une version plus
/// récente existe, la fenêtre de mise à jour le dit. Si l'utilisateur
/// accepte le comptage anonyme (Paramètres > Comptes), l'erreur est envoyée
/// au serveur de Spot : plateforme, version et message, sans identifiant,
/// ni position (page https://spot.maxofficine.fr/stats).

const _crashApi = String.fromEnvironment(
  'SPOT_STATS',
  defaultValue: 'https://spot.maxofficine.fr/api/index.php',
);

const _kProblem = 'crashProblem';
const _kStarting = 'crashStarting';
const _kSentDay = 'crashSentDay';
const _kSentCount = 'crashSentCount';

/// Au plus tant de rapports envoyés par jour et par téléphone.
const crashReportsPerDay = 5;

/// Longueur maximale d'un rapport (le serveur coupe aussi).
const crashMessageMax = 2000;

/// Vrai si le lancement précédent a rencontré un problème.
bool lastRunHadProblem = false;

bool _recordedThisRun = false;
SharedPreferences? _prefs;

/// Erreurs de réseau : fréquentes en montagne, ce ne sont pas des plantages.
bool isNetworkError(Object error) {
  final t = '${error.runtimeType} $error';
  return RegExp(
    r'SocketException|TimeoutException|HttpException|ClientException|'
    r'HandshakeException|Connection (closed|reset|refused)|Failed host lookup|'
    r'Network is unreachable',
  ).hasMatch(t);
}

/// Texte du rapport : l'erreur puis les premières lignes de la pile d'appels.
String crashReport(Object error, StackTrace? stack, {int maxLines = 25}) {
  final lines = (stack?.toString() ?? '')
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(maxLines);
  final text = ['$error', ...lines].join('\n');
  return text.length <= crashMessageMax
      ? text
      : text.substring(0, crashMessageMax);
}

/// À appeler au tout début de main(), après ensureInitialized().
Future<void> initCrashWatch() async {
  try {
    final p = _prefs = await SharedPreferences.getInstance();
    var problem = p.getString(_kProblem);
    if (problem == null && (p.getBool(_kStarting) ?? false)) {
      problem =
          'Démarrage interrompu (l\'appli s\'est arrêtée avant le '
          'premier écran)';
      _send(problem);
    }
    lastRunHadProblem = problem != null;
    await p.remove(_kProblem);
    await p.setBool(_kStarting, true);
  } catch (_) {
    // Préférences illisibles : on surveille quand même cette session.
  }

  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    previous?.call(details);
    _record(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _record(error, stack);
    return true;
  };

  // Premier écran affiché : le démarrage s'est bien passé.
  SchedulerBinding.instance.addPostFrameCallback((_) {
    _prefs?.setBool(_kStarting, false);
  });
}

void _record(Object error, StackTrace? stack) {
  if (_recordedThisRun || isNetworkError(error)) return;
  _recordedThisRun = true;
  final report = crashReport(error, stack);
  _prefs?.setString(_kProblem, report);
  _send(report);
}

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Envoie le rapport au serveur, si le comptage anonyme est accepté.
/// Jamais d'erreur visible : sans réseau, il est simplement perdu.
Future<void> _send(String report) async {
  if (isV3) return; // les rapports de Spot restent ceux de Spot
  try {
    final p = _prefs ?? await SharedPreferences.getInstance();
    if (!(p.getBool(usageEnabledKey) ?? true)) return;
    final today = _day(DateTime.now());
    final count = p.getString(_kSentDay) == today
        ? p.getInt(_kSentCount) ?? 0
        : 0;
    if (count >= crashReportsPerDay) return;
    await p.setString(_kSentDay, today);
    await p.setInt(_kSentCount, count + 1);
    final version = (await PackageInfo.fromPlatform()).version;
    await http
        .post(
          Uri.parse(_crashApi).replace(queryParameters: {'r': 'plantage'}),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'p': usagePlatform, 'v': version, 'm': report}),
        )
        .timeout(const Duration(seconds: 10));
  } catch (_) {}
}
