import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<Directory> _dir([String sub = '']) async {
  final base = await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}/CartoMeteoGPS/sorties$sub');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

Future<String?> readSortiesFile() async {
  final f = File('${(await _dir()).path}/mes_sorties.json');
  return await f.exists() ? f.readAsString() : null;
}

/// Copie de côté de « Mes sorties », avant de réécrire un fichier illisible ou
/// d'un ancien format.
Future<void> backupSortiesFile(String why) async {
  final f = File('${(await _dir()).path}/mes_sorties.json');
  if (!await f.exists()) return;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  await f.copy('${f.path}.$why-$stamp');
}

Future<void> writeSortiesFile(String json) async {
  final f = File('${(await _dir()).path}/mes_sorties.json');
  final tmp = File('${f.path}.tmp');
  await tmp.writeAsString(json, flush: true);
  await tmp.rename(f.path);
}

/// Range une photo (déjà réduite, sans métadonnées) et renvoie son chemin.
Future<String> saveSortiePhoto(String name, Uint8List jpeg) async {
  final f = File('${(await _dir('/photos')).path}/$name');
  await f.writeAsBytes(jpeg, flush: true);
  return f.path;
}

Future<Uint8List?> readSortiePhoto(String path) async {
  final f = File(path);
  return await f.exists() ? f.readAsBytes() : null;
}

Future<void> deleteSortiePhoto(String path) async {
  final f = File(path);
  if (await f.exists()) await f.delete();
}
