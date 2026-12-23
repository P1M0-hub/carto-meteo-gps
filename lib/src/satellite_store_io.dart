import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Au-delà, les cartes les plus anciennes sont effacées (quelques Ko chacune).
const _maxFiles = 5000;

/// Une carte jamais mise à jour depuis 30 jours n'a plus que des images
/// périmées.
const _maxAge = Duration(days: 30);

Future<Directory>? _dirFuture;
var _writes = 0;

// Dossier de cache : hors des sauvegardes d'Android, ces cartes se recalculent.
Future<Directory> _dir() => _dirFuture ??= () async {
  try {
    final base = await getApplicationCacheDirectory();
    final d = Directory('${base.path}/enneigement');
    await d.create(recursive: true);
    await _purge(d);
    return d;
  } catch (_) {
    _dirFuture = null;
    rethrow;
  }
}();

Future<void> _purge(Directory d) async {
  final limit = DateTime.now().subtract(_maxAge);
  final files = <(DateTime, File)>[];
  await for (final f in d.list()) {
    if (f is! File) continue;
    final t = (await f.stat()).modified;
    if (t.isBefore(limit)) {
      await f.delete();
    } else {
      files.add((t, f));
    }
  }
  if (files.length <= _maxFiles) return;
  files.sort((a, b) => a.$1.compareTo(b.$1));
  for (final (_, f) in files.take(files.length - _maxFiles)) {
    await f.delete();
  }
}

Future<Uint8List?> readSatelliteTile(String name) async {
  try {
    final f = File('${(await _dir()).path}/$name');
    return await f.exists() ? await f.readAsBytes() : null;
  } catch (_) {
    return null;
  }
}

/// Écrit à côté puis renomme : jamais de fichier à moitié écrit. Un échec
/// (disque plein) n'empêche pas l'affichage.
Future<void> writeSatelliteTile(String name, Uint8List data) async {
  try {
    final path = '${(await _dir()).path}/$name';
    final tmp = File('$path.${_writes++}.tmp');
    await tmp.writeAsBytes(data);
    await tmp.rename(path);
  } catch (_) {}
}
