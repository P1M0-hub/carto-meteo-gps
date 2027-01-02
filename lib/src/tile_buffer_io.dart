import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tile_buffer.dart';

/// Au-delà, la tuile est redemandée au serveur, pendant que l'ancienne reste
/// affichée.
const _maxAge = Duration(days: 30);
const _index = 'index.txt';
const _pref = 'tileBufferMb';
final _outdated = RegExp(r'^hiver1_(\d|10)_');

/// Les tuiles gardées : un fichier par tuile et, à côté, leurs consultations.
class TileBuffer {
  TileBuffer._();
  static TileBuffer instance = TileBuffer._();

  /// Pour les essais : repart du disque, comme au lancement de l'app.
  static void restart() => instance = TileBuffer._();

  final _tiles = <String, KeptTile>{};
  int _total = 0;
  int _limitMb = tileBufferDefaultMb;
  Timer? _save;
  var _writes = 0;

  int get limitMb => _limitMb;

  // Dossier de cache : hors des sauvegardes d'Android, qui peut aussi le
  // vider s'il manque de place.
  late final Future<Directory?> _ready = () async {
    try {
      final base = await getApplicationCacheDirectory();
      final d = Directory('${base.path}/opentopomap');
      await d.create(recursive: true);
      _limitMb =
          (await SharedPreferences.getInstance()).getInt(_pref) ??
          tileBufferDefaultMb;
      await _load(d);
      return d;
    } catch (_) {
      return null; // pas de disque : la carte marche sans mémoire tampon
    }
  }();

  Future<void> _load(Directory d) async {
    final known = <String, KeptTile>{};
    try {
      for (final line in await File('${d.path}/$_index').readAsLines()) {
        final p = line.split(' ');
        if (p.length != 4) continue;
        final n = [for (final v in p.skip(1)) int.parse(v)];
        known[p[0]] = KeptTile(0, n[0], _date(n[1]), _date(n[2]));
      }
    } catch (_) {} // pas encore d'index, ou abîmé : les fichiers suffisent
    await for (final f in d.list()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      if (name == _index) continue;
      // Écriture interrompue ; anciennes couleurs d'hiver de loin.
      if (name.endsWith('.tmp') || _outdated.hasMatch(name)) {
        await f.delete();
        continue;
      }
      final s = await f.stat();
      final t = known[name] ?? KeptTile(0, 1, s.modified, s.modified);
      t.size = s.size;
      _tiles[name] = t;
      _total += s.size;
    }
  }

  static DateTime _date(int seconds) =>
      DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

  Future<void> setLimit(int mb) async {
    await _ready;
    _limitMb = mb;
    await (await SharedPreferences.getInstance()).setInt(_pref, mb);
    await _shrink();
  }

  /// Place prise, en octets.
  Future<int> size() async {
    await _ready;
    return _total;
  }

  Future<void> clear() async {
    final d = await _ready;
    if (d == null) return;
    await _drop(d, _tiles.keys.toList());
    await flush();
  }

  Future<Uint8List?> read(String name) async {
    final d = await _ready;
    final t = _tiles[name];
    if (d == null || t == null) return null;
    try {
      final data = await File('${d.path}/$name').readAsBytes();
      t.use(DateTime.now());
      _saveLater();
      return data;
    } catch (_) {
      _forget(name); // effacée par Android
      return null;
    }
  }

  Future<bool> isOld(String name) async {
    await _ready;
    final t = _tiles[name];
    return t != null && DateTime.now().difference(t.written) > _maxAge;
  }

  /// Écrit à côté puis renomme : jamais de tuile à moitié écrite. Un échec
  /// (disque plein) n'empêche pas l'affichage.
  Future<void> write(String name, Uint8List data) async {
    final d = await _ready;
    if (d == null) return;
    try {
      final tmp = File('${d.path}/${_writes++}.tmp');
      await tmp.writeAsBytes(data);
      await tmp.rename('${d.path}/$name');
    } catch (_) {
      return;
    }
    final now = DateTime.now();
    final old = _tiles[name];
    _total += data.length - (old?.size ?? 0);
    _tiles[name] = KeptTile(data.length, old?.uses ?? 1, now, now);
    _saveLater();
    await _shrink();
  }

  void _forget(String name) => _total -= _tiles.remove(name)?.size ?? 0;

  Future<void> _shrink() async {
    final limit = _limitMb * 1000 * 1000;
    final d = await _ready;
    if (d == null || _total <= limit) return;
    await _drop(d, tilesToDrop(_tiles, limit, DateTime.now()));
  }

  Future<void> _drop(Directory d, List<String> names) async {
    names.forEach(_forget);
    for (final name in names) {
      try {
        await File('${d.path}/$name').delete();
      } catch (_) {}
    }
    _saveLater();
  }

  void _saveLater() => _save ??= Timer(const Duration(seconds: 10), flush);

  /// Écrit les consultations (sinon, toutes les 10 secondes au plus).
  Future<void> flush() async {
    _save?.cancel();
    _save = null;
    final d = await _ready;
    if (d == null) return;
    int s(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;
    try {
      final tmp = File('${d.path}/${_writes++}.tmp');
      await tmp.writeAsString(
        [
          for (final MapEntry(:key, value: t) in _tiles.entries)
            '$key ${t.uses} ${s(t.last)} ${s(t.written)}\n',
        ].join(),
      );
      await tmp.rename('${d.path}/$_index');
    } catch (_) {}
  }
}
