import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gpx.dart';
import 'spot_cloud.dart';
import 'track_store.dart';

/// Partage de position en direct : la trace part sur le serveur toutes les
/// 5 minutes ; un lien permet à un proche de la suivre.
///
/// Une sortie garde toujours le même lien. Il est gardé dans les réglages :
/// après une fermeture de Spot, une coupure du réseau ou un arrêt du partage,
/// la trace reprend sur le lien déjà envoyé, avec les points manqués.
class LiveShare {
  LiveShare._(this.id, this.token, this.file, this._hidden, this._last);

  final String id;
  final String token;

  /// Fichier GPX de la sortie partagée.
  final String file;

  /// Moments où l'utilisateur avait arrêté le partage (secondes, fin null si
  /// l'arrêt dure encore) : ces points ne sont jamais envoyés.
  final List<(int, int?)> _hidden;

  /// Heure (secondes) du dernier point reçu par le serveur. null : inconnue
  /// (Spot relancé, envoi sans réponse) ; on la demande au serveur avant
  /// d'envoyer la suite, pour ne rien perdre ni envoyer deux fois.
  int? _last;

  DateTime _lastSend = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastFail = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _sending;
  Timer? _retry;
  bool _closed = false;

  static const interval = Duration(minutes: 5);

  /// Attente avant un nouvel essai quand l'envoi a échoué.
  static const retryAfter = Duration(minutes: 1);

  /// Points par envoi (le serveur en refuse plus de 5000 à la fois).
  static const _batch = 2000;

  static const _kCurrent = 'partageEnCours';
  static const _kToEnd = 'partageAFinir';

  /// Lien à envoyer (page web de suivi).
  String get link => '$spotSite/suivi?id=$id';

  /// Faux quand l'utilisateur a arrêté le partage (le lien reste le sien).
  bool get active => _hidden.isEmpty || _hidden.last.$2 != null;

  /// Le serveur a effacé ce partage : il faudra un nouveau lien.
  bool get expired => _expired;
  bool _expired = false;

  static Future<LiveShare> create(String file) async {
    final (id, token) = await liveCreate();
    final s = LiveShare._(id, token, file, [], 0);
    await s._save(_kCurrent);
    return s;
  }

  /// Partage de la sortie [file] interrompue, ou null si elle n'en avait pas.
  static Future<LiveShare?> restore(String file) async {
    final s = await _read(_kCurrent);
    return s?.file == file ? s : null;
  }

  static Future<LiveShare?> _read(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      final m = jsonDecode(p.getString(key)!) as Map<String, dynamic>;
      return LiveShare._(
        m['id'] as String,
        m['jeton'] as String,
        m['fichier'] as String,
        [
          for (final h in m['caches'] as List)
            ((h as List)[0] as int, h[1] as int?),
        ],
        null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(String key) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      key,
      jsonEncode({
        'id': id,
        'jeton': token,
        'fichier': file,
        'caches': [
          for (final (a, b) in _hidden) [a, b],
        ],
      }),
    );
  }

  Future<void> _forget(String key) async {
    final saved = await _read(key);
    if (saved?.id != id) return;
    await (await SharedPreferences.getInstance()).remove(key);
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  /// Arrête d'envoyer la position ; le lien montre la trace jusqu'ici.
  Future<void> pause(List<TrackPoint> pts) async {
    if (!active) return;
    final now = _now();
    _hidden.add((now, null));
    await _save(_kCurrent);
    await push(pts, force: true);
  }

  /// Reprend l'envoi sur le même lien.
  Future<void> resume(List<TrackPoint> pts) async {
    if (!active) {
      _hidden.last = (_hidden.last.$1, _now());
      await _save(_kCurrent);
    }
    await push(pts, force: true);
  }

  bool _visible(int second) =>
      !_hidden.any((h) => second >= h.$1 && (h.$2 == null || second < h.$2!));

  /// Envoie les points pas encore reçus, si 5 minutes sont passées (ou tout de
  /// suite avec [force]). Sans réseau, réessaie chaque minute.
  Future<void> push(List<TrackPoint> pts, {bool force = false}) async {
    if (_closed || _expired) return;
    if (!force) {
      final now = DateTime.now();
      if (_sending != null ||
          !active ||
          now.difference(_lastSend) < interval ||
          now.difference(_lastFail) < retryAfter) {
        return;
      }
    }
    await _inTurn(() => _send(pts));
  }

  /// Un seul envoi à la fois.
  Future<void> _inTurn(Future<void> Function() send) async {
    while (_sending != null) {
      await _sending;
    }
    final f = _sending = send();
    await f;
    _sending = null;
  }

  Future<bool> _send(List<TrackPoint> pts, {bool end = false}) async {
    _retry?.cancel();
    try {
      final from = _last ??= await liveLastSecond(id);
      int second(TrackPoint p) => p.time.millisecondsSinceEpoch ~/ 1000;
      // Copie : la trace grandit pendant l'envoi.
      final todo = [
        for (final p in pts)
          if (second(p) > from && _visible(second(p))) p,
      ];
      var i = 0;
      do {
        final part = todo.skip(i).take(_batch).toList();
        i += part.length;
        final at = _last!;
        _last = null; // inconnu tant que le serveur n'a pas répondu
        await liveSend(id, token, part, end: end && i >= todo.length);
        _last = part.isEmpty ? at : second(part.last);
      } while (i < todo.length);
      _lastSend = DateTime.now();
      return true;
    } catch (e) {
      debugPrint('Partage de position : $e');
      _lastFail = DateTime.now();
      if (e is CloudError && (e.status == 404 || e.status == 400)) {
        _expired = true;
      } else if (!_closed) {
        _retry = Timer(retryAfter, () => push(pts, force: true));
      }
      return false;
    }
  }

  /// Fin de la sortie : derniers points, puis « Sortie terminée » sur la page.
  /// Sans réseau, la fin est envoyée au prochain lancement ([finishPending]).
  Future<void> finish(List<TrackPoint> pts) async {
    _closed = true;
    _retry?.cancel();
    await _save(_kToEnd);
    await _forget(_kCurrent);
    await _inTurn(() async {
      if (await _send(pts, end: true) || _expired) await _forget(_kToEnd);
    });
  }

  /// Envoie la fin d'une sortie terminée sans réseau.
  static Future<void> finishPending() async {
    final s = await _read(_kToEnd);
    if (s == null) return;
    var pts = const <TrackPoint>[];
    try {
      pts = parseGpx(await (await newTrack(s.file)).read());
    } catch (_) {
      // Trace effacée entre-temps : seule la fin est envoyée.
    }
    s._closed = true;
    if (await s._send(pts, end: true) || s._expired) await s._forget(_kToEnd);
  }

  void dispose() {
    _closed = true;
    _retry?.cancel();
  }
}
