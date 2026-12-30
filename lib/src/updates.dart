import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'crash_watch.dart';
import 'v3.dart';

/// Dépôt public qui ne contient que les versions publiées de Spot.
/// Chaque Release porte une étiquette « vX.Y.Z » et un fichier .apk.
const releasesRepo = 'P1M0-hub/spot-versions';
const releasesPage = 'https://github.com/$releasesRepo/releases/latest';

/// Serveur de Spot : il relaie la dernière version publiée (GitHub limite
/// les demandes directes à 60 par heure et par adresse internet, souvent
/// partagée sur le réseau mobile) et indique la version minimale.
const _updateApi = String.fromEnvironment(
  'SPOT_STATS',
  defaultValue: 'https://spot.maxofficine.fr/api/index.php',
);

/// Une version publiée plus récente que celle installée.
class SpotUpdate {
  const SpotUpdate({
    required this.version,
    required this.apkUrl,
    required this.notes,
    this.required = false,
  });

  final String version;
  final String apkUrl;
  final String notes;

  /// Vrai si la version installée est sous la version minimale indiquée par
  /// le serveur : elle n'est plus prise en charge.
  final bool required;
}

/// Compare deux numéros « 2.11.0 » (un « v » devant et un « +15 » derrière
/// sont ignorés). Renvoie un nombre > 0 si [a] est plus récent que [b].
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .trim()
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split('+')
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x - y;
  }
  return 0;
}

/// Lit la réponse de l'API GitHub « releases/latest ». Renvoie null si la
/// version n'est pas plus récente que [installed] ou si l'APK manque.
SpotUpdate? parseLatestRelease(String body, String installed) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final tag = json['tag_name'] as String? ?? '';
  if (tag.isEmpty || compareVersions(tag, installed) <= 0) return null;
  final assets = (json['assets'] as List<dynamic>? ?? const [])
      .cast<Map<String, dynamic>>();
  final apk = assets.where(
    (a) => (a['name'] as String? ?? '').toLowerCase().endsWith('.apk'),
  );
  if (apk.isEmpty) return null;
  return SpotUpdate(
    version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
    apkUrl: apk.first['browser_download_url'] as String,
    notes: (json['body'] as String? ?? '').trim(),
  );
}

/// Lit la réponse du serveur de Spot (`?r=maj`) :
/// `{"version":"2.21.0","apk":"https://…","notes":"…","minimale":"2.12.0"}`.
/// Renvoie null si la version n'est pas plus récente que [installed].
/// Lève une exception si la réponse est illisible (on passe alors par GitHub).
SpotUpdate? parseServerUpdate(String body, String installed) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final version = (json['version'] as String? ?? '').replaceFirst(
    RegExp(r'^[vV]'),
    '',
  );
  final apk = json['apk'] as String? ?? '';
  if (version.isEmpty || !apk.startsWith('https://')) {
    throw const FormatException('Réponse du serveur incomplète');
  }
  if (compareVersions(version, installed) <= 0) return null;
  final min = json['minimale'] as String? ?? '';
  return SpotUpdate(
    version: version,
    apkUrl: apk,
    notes: (json['notes'] as String? ?? '').trim(),
    required: min.isNotEmpty && compareVersions(installed, min) < 0,
  );
}

/// Spot V3 test ne cherche pas les versions de Spot.
bool get updatesSupported =>
    !isV3 && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Version installée, par exemple « 2.11.0 ».
Future<String> installedVersion() async =>
    (await PackageInfo.fromPlatform()).version;

/// Cherche une version plus récente : d'abord auprès du serveur de Spot,
/// puis de GitHub s'il ne répond pas. Renvoie null s'il n'y en a pas, ou en
/// cas de problème réseau (on ne gêne jamais l'utilisateur pour ça).
Future<SpotUpdate?> findUpdate() async {
  if (!updatesSupported) return null;
  final String installed;
  try {
    installed = await installedVersion();
  } catch (_) {
    return null;
  }
  try {
    final res = await http
        .get(Uri.parse(_updateApi).replace(queryParameters: {'r': 'maj'}))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode == 200) {
      return parseServerUpdate(utf8.decode(res.bodyBytes), installed);
    }
  } catch (_) {
    // Serveur injoignable ou réponse illisible : on demande à GitHub.
  }
  try {
    final res = await http
        .get(
          Uri.parse(
            'https://api.github.com/repos/$releasesRepo/releases/latest',
          ),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    return parseLatestRelease(res.body, installed);
  } catch (_) {
    return null;
  }
}

/// Navigateur de l'appli : la vérification au retour dans Spot affiche sa
/// fenêtre par-dessus l'écran ouvert, quel qu'il soit.
final appNavigatorKey = GlobalKey<NavigatorState>();

const _kLastCheck = 'updateLastCheck';

/// Délai entre deux vérifications au retour dans l'appli : un jour, ou une
/// heure si la version installée n'est plus prise en charge.
const updateCheckInterval = Duration(days: 1);
const updateRequiredInterval = Duration(hours: 1);

bool _checkedThisLaunch = false;
bool _checking = false;
bool _dialogOpen = false;
bool _lastWasRequired = false;

/// Vrai s'il faut vérifier au retour dans l'appli, [last] étant la dernière
/// vérification et [required] vrai si elle a trouvé une version obligatoire.
bool shouldCheckOnResume(
  DateTime? last,
  DateTime now, {
  bool required = false,
}) {
  if (last == null) return true;
  return now.difference(last) >=
      (required ? updateRequiredInterval : updateCheckInterval);
}

Future<void> _check(BuildContext? context) async {
  if (_checking || _dialogOpen) return;
  _checking = true;
  SpotUpdate? update;
  try {
    update = await findUpdate();
    final p = await SharedPreferences.getInstance();
    await p.setInt(_kLastCheck, DateTime.now().millisecondsSinceEpoch);
  } catch (_) {
    // Préférences illisibles : tant pis, on vérifiera au prochain retour.
  } finally {
    _checking = false;
  }
  _lastWasRequired = update?.required ?? false;
  final ctx = (context != null && context.mounted)
      ? context
      : appNavigatorKey.currentContext;
  if (update != null && ctx != null && ctx.mounted) {
    await showUpdateDialog(ctx, update);
  }
}

/// Vérification discrète, une fois par lancement : propose la mise à jour
/// seulement s'il y en a une.
Future<void> checkForUpdateOnLaunch(BuildContext context) async {
  if (_checkedThisLaunch) return;
  _checkedThisLaunch = true;
  await _check(context);
}

/// Au retour dans l'appli (Android la garde souvent en mémoire des jours
/// sans la relancer) : vérifie si la dernière vérification date d'un jour,
/// ou d'une heure quand la version n'est plus prise en charge.
Future<void> checkForUpdateOnResume() async {
  if (!updatesSupported || !_checkedThisLaunch) return;
  DateTime? last;
  try {
    final p = await SharedPreferences.getInstance();
    final ms = p.getInt(_kLastCheck);
    if (ms != null) last = DateTime.fromMillisecondsSinceEpoch(ms);
  } catch (_) {}
  if (!shouldCheckOnResume(last, DateTime.now(), required: _lastWasRequired)) {
    return;
  }
  await _check(null);
}

/// Vérification demandée depuis les Paramètres : dit aussi quand l'appli
/// est déjà à jour.
Future<void> checkForUpdateManually(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(
    const SnackBar(content: Text('Recherche d\'une mise à jour…')),
  );
  final update = await findUpdate();
  if (!context.mounted) return;
  messenger?.hideCurrentSnackBar();
  if (update != null) {
    await showUpdateDialog(context, update);
  } else {
    final v = updatesSupported ? await installedVersion() : '';
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          v.isEmpty
              ? 'Aucune mise à jour trouvée.'
              : 'Spot $v est à jour (ou pas de réseau).',
        ),
      ),
    );
  }
}

/// Texte de la fenêtre de mise à jour : avertissement éventuel (version plus
/// prise en charge, problème au dernier lancement), puis les nouveautés.
String updateDialogText(
  SpotUpdate update, {
  String installed = '',
  bool hadProblem = false,
}) {
  final parts = <String>[
    if (update.required)
      'Votre version de Spot${installed.isEmpty ? '' : ' ($installed)'} '
          'n\'est plus prise en charge : certaines fonctions peuvent ne plus '
          'marcher. Mettez-la à jour dès que possible.',
    if (hadProblem)
      'Spot a rencontré un problème lors de sa dernière utilisation. '
          'Cette nouvelle version le corrige peut-être.',
    update.notes.isEmpty ? 'Une nouvelle version est prête.' : update.notes,
  ];
  return parts.join('\n\n');
}

Future<void> showUpdateDialog(BuildContext context, SpotUpdate update) async {
  if (_dialogOpen) return;
  _dialogOpen = true;
  final String installed;
  try {
    installed = await installedVersion();
  } catch (_) {
    _dialogOpen = false;
    return;
  }
  if (!context.mounted) {
    _dialogOpen = false;
    return;
  }
  final bool? go;
  try {
    go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: update.required ? const Icon(Icons.warning_amber_rounded) : null,
        title: Text(
          update.required
              ? 'Mettez Spot à jour'
              : 'Spot ${update.version} est disponible',
        ),
        content: SingleChildScrollView(
          child: Text(
            updateDialogText(
              update,
              installed: installed,
              hadProblem: lastRunHadProblem,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Plus tard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              update.required
                  ? 'Mettre à jour (${update.version})'
                  : 'Mettre à jour',
            ),
          ),
        ],
      ),
    );
  } finally {
    _dialogOpen = false;
  }
  if (go != true || !context.mounted) return;
  if (!await ensureInstallPermission(context) || !context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DownloadDialog(update: update),
  );
}

const _installChannel = MethodChannel('spot/install');

Future<bool> _canInstall() async {
  try {
    return await _installChannel.invokeMethod<bool>('canInstall') ?? true;
  } catch (_) {
    return true; // en cas de doute, Android posera lui-même la question
  }
}

/// Attend que l'utilisateur revienne dans Spot (après un réglage Android).
Future<void> _waitForResume() {
  final done = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(
    onResume: () {
      listener.dispose();
      if (!done.isCompleted) done.complete();
    },
  );
  return done.future;
}

/// Avant la première mise à jour, Android doit autoriser Spot à installer
/// des applis. On explique pourquoi, puis on ouvre directement le bon réglage.
Future<bool> ensureInstallPermission(BuildContext context) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    if (await _canInstall()) return true;
    if (!context.mounted) return false;
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.verified_user_outlined),
        title: Text(
          attempt == 0
              ? 'Une autorisation, une seule fois'
              : 'L\'autorisation n\'est pas encore activée',
        ),
        content: const Text(
          'Pour installer ses mises à jour, Spot a besoin de l\'autorisation '
          'Android « Installer des applis inconnues ».\n\n'
          'Touchez « Ouvrir le réglage », activez « Autoriser depuis cette '
          'source », puis revenez dans Spot avec la flèche retour. '
          'La mise à jour continuera toute seule.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Plus tard'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ouvrir le réglage'),
          ),
        ],
      ),
    );
    if (open != true) return false;
    final resumed = _waitForResume();
    await _installChannel.invokeMethod<void>('openInstallSettings');
    await resumed;
  }
  return _canInstall();
}

/// Télécharge l'APK puis lance l'installation Android. En cas d'échec,
/// propose d'ouvrir la page de téléchargement dans le navigateur.
class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({required this.update});

  final SpotUpdate update;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  StreamSubscription<OtaEvent>? _sub;
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    try {
      _sub = OtaUpdate()
          .execute(
            widget.update.apkUrl,
            destinationFilename: 'spot-${widget.update.version}.apk',
          )
          .listen(_onEvent, onError: (Object e) => _fail('$e'));
    } catch (e) {
      _error = '$e';
    }
  }

  void _onEvent(OtaEvent e) {
    if (!mounted) return;
    switch (e.status) {
      case OtaStatus.DOWNLOADING:
        setState(() => _progress = (double.tryParse(e.value ?? '') ?? 0) / 100);
      case OtaStatus.INSTALLING:
      case OtaStatus.INSTALLATION_DONE:
        // Android affiche maintenant son écran d'installation.
        Navigator.of(context).pop();
      case OtaStatus.CANCELED:
        Navigator.of(context).pop();
      default:
        _fail(e.value ?? e.status.name);
    }
  }

  void _fail(String message) {
    if (mounted) setState(() => _error = message);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return AlertDialog(
        title: const Text('La mise à jour n\'a pas abouti'),
        content: const Text(
          'Vous pouvez télécharger la nouvelle version depuis le navigateur, '
          'puis ouvrir le fichier pour l\'installer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              launchUrl(
                Uri.parse(releasesPage),
                mode: LaunchMode.externalApplication,
              );
            },
            child: const Text('Ouvrir le navigateur'),
          ),
        ],
      );
    }
    return AlertDialog(
      title: Text('Téléchargement de Spot ${widget.update.version}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: _progress),
          const SizedBox(height: 12),
          Text(
            _progress == null
                ? 'Préparation…'
                : '${(_progress! * 100).round()} %',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            OtaUpdate().cancel();
            Navigator.pop(context);
          },
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}
