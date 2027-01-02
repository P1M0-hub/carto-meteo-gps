import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Réponses gardées sur l'appareil pour s'en passer de réseau : bulletins
/// d'avalanche et fiches des refuges. Chaque réponse reçue remplace la
/// précédente ; sans réseau, la dernière est relue.

/// Ce qui est gardé, et pendant combien de temps.
enum Kept {
  avalanche(15),
  huts(180);

  const Kept(this.days);
  final int days;
}

Directory? _dir;

/// Nombre de fois où une réponse gardée a remplacé le réseau : préparer une
/// sortie s'en sert pour savoir si ses données sont vraiment à jour.
int keptReads = 0;

Future<void> initKept(Directory support) async {
  final d = _dir = Directory('${support.path}/garde');
  try {
    if (!await d.exists()) return;
    final now = DateTime.now();
    await for (final f in d.list()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      for (final k in Kept.values) {
        if (name.startsWith('${k.name}_') &&
            now.difference(await f.lastModified()).inDays > k.days) {
          await f.delete();
        }
      }
    }
  } catch (_) {}
}

/// Nom de fichier court et stable d'une adresse.
String _key(String s) {
  var a = 7, b = 11;
  for (final c in s.codeUnits) {
    a = (a * 31 + c) % 0xFFFFFFFB;
    b = (b * 131 + c) % 0xFFFFFFEF;
  }
  return '${a.toRadixString(36)}-${b.toRadixString(36)}-${s.length}';
}

File? _file(Kept kind, String key) =>
    _dir == null ? null : File('${_dir!.path}/${kind.name}_${_key(key)}');

Future<void> writeKept(Kept kind, String key, List<int> bytes) async {
  final f = _file(kind, key);
  if (f == null) return;
  try {
    await f.parent.create(recursive: true);
    await f.writeAsBytes(bytes, flush: true);
  } catch (_) {}
}

Future<Uint8List?> readKept(Kept kind, String key) async {
  final f = _file(kind, key);
  try {
    return f != null && await f.exists() ? await f.readAsBytes() : null;
  } catch (_) {
    return null;
  }
}

Future<void> deleteKept(Kept kind, String key) async {
  try {
    await _file(kind, key)?.delete();
  } catch (_) {}
}

/// Lance [get] pour [uri] et garde la réponse. Réseau coupé ou serveur en
/// panne : la dernière réponse gardée, s'il y en a une.
Future<http.Response> keptGet(
  Kept kind,
  Uri uri,
  Future<http.Response> Function() get,
) async {
  Future<http.Response?> kept() async {
    final b = await readKept(kind, '$uri');
    if (b == null) return null;
    keptReads++;
    return http.Response.bytes(b, 200);
  }

  final http.Response res;
  try {
    res = await get();
  } catch (_) {
    if (await kept() case final k?) return k;
    rethrow;
  }
  if (res.statusCode == 200) {
    await writeKept(kind, '$uri', res.bodyBytes);
  } else if (res.statusCode >= 500) {
    if (await kept() case final k?) return k;
  }
  return res;
}
