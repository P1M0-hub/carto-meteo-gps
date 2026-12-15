import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Dépôt public qui ne contient que les versions publiées de Spot.
/// Chaque Release porte une étiquette « vX.Y.Z » et un fichier .apk.
const releasesRepo = 'P1M0-hub/spot-versions';
const releasesPage = 'https://github.com/$releasesRepo/releases/latest';

/// Une version publiée plus récente que celle installée.
class SpotUpdate {
  const SpotUpdate({
    required this.version,
    required this.apkUrl,
    required this.notes,
  });

  final String version;
  final String apkUrl;
  final String notes;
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

bool get updatesSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Version installée, par exemple « 2.11.0 ».
Future<String> installedVersion() async =>
    (await PackageInfo.fromPlatform()).version;

/// Cherche une version plus récente. Renvoie null s'il n'y en a pas, ou en
/// cas de problème réseau (on ne gêne jamais l'utilisateur pour ça).
Future<SpotUpdate?> findUpdate() async {
  if (!updatesSupported) return null;
  try {
    final installed = await installedVersion();
    final res = await http
        .get(
          Uri.parse('https://api.github.com/repos/$releasesRepo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    return parseLatestRelease(res.body, installed);
  } catch (_) {
    return null;
  }
}

bool _checkedThisLaunch = false;

/// Vérification discrète, une fois par lancement : propose la mise à jour
/// seulement s'il y en a une.
Future<void> checkForUpdateOnLaunch(BuildContext context) async {
  if (_checkedThisLaunch) return;
  _checkedThisLaunch = true;
  final update = await findUpdate();
  if (update != null && context.mounted) {
    await showUpdateDialog(context, update);
  }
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

Future<void> showUpdateDialog(BuildContext context, SpotUpdate update) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Spot ${update.version} est disponible'),
      content: SingleChildScrollView(
        child: Text(
          update.notes.isEmpty ? 'Une nouvelle version est prête.' : update.notes,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Plus tard'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Mettre à jour'),
        ),
      ],
    ),
  );
  if (go == true && context.mounted) {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DownloadDialog(update: update),
    );
  }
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
            _progress == null ? 'Préparation…' : '${(_progress! * 100).round()} %',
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
