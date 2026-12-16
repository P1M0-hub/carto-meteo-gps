import 'dart:convert';

import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'track_store_base.dart';

/// Dans le navigateur, chaque trace est gardée dans le stockage local de la
/// page (clé « gpx:nom-du-fichier »). Elle reste sur cet appareil et dans ce navigateur.
const _prefix = 'gpx:';

class _PrefsTrack implements StoredTrack {
  _PrefsTrack(this.name);
  @override
  final String name;

  @override
  Future<String> read() async =>
      (await SharedPreferences.getInstance()).getString('$_prefix$name') ?? '';
  @override
  Future<void> write(String gpx) async =>
      (await SharedPreferences.getInstance()).setString('$_prefix$name', gpx);
  @override
  Future<void> delete() async =>
      (await SharedPreferences.getInstance()).remove('$_prefix$name');
  @override
  Future<XFile> toXFile() async => XFile.fromData(
    utf8.encode(await read()),
    mimeType: 'application/gpx+xml',
    name: name,
  );
}

Future<String> tracksLocation() async =>
    'Traces gardées dans ce navigateur, sur cet appareil. '
    'Partagez-les en GPX pour les conserver ailleurs.';

Future<StoredTrack> newTrack(String fileName) async => _PrefsTrack(fileName);

Future<List<StoredTrack>> listTracks() async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  final names =
      p
          .getKeys()
          .where((k) => k.startsWith(_prefix))
          .map((k) => k.substring(_prefix.length))
          .toList()
        ..sort((a, b) => b.compareTo(a));
  return [for (final n in names) _PrefsTrack(n)];
}
