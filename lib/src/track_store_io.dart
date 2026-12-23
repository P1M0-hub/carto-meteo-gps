import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'track_store_base.dart';

class _FileTrack implements StoredTrack {
  _FileTrack(this.file);
  final File file;

  @override
  String get name => file.uri.pathSegments.last;
  @override
  Future<String> read() => file.readAsString();
  @override
  Future<void> write(String gpx) async {
    // Écrit à côté puis remplace : une coupure ne laisse jamais un GPX tronqué.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(gpx, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> delete() => file.delete();
  @override
  Future<XFile> toXFile() async =>
      XFile(file.path, mimeType: 'application/gpx+xml');
}

Future<Directory> _dir() async {
  final base = await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}/CartoMeteoGPS/traces');
  if (!await d.exists()) await d.create(recursive: true);
  return d;
}

/// Où sont gardées les traces (affiché dans « Mes traces »).
Future<String> tracksLocation() async => 'Dossier : ${(await _dir()).path}';

Future<StoredTrack> newTrack(String fileName) async =>
    _FileTrack(File('${(await _dir()).path}/$fileName'));

/// Traces enregistrées, la plus récente en premier.
Future<List<StoredTrack>> listTracks() async {
  final files =
      (await _dir())
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.gpx'))
          .toList()
        ..sort((a, b) => b.path.compareTo(a.path));
  return [for (final f in files) _FileTrack(f)];
}
