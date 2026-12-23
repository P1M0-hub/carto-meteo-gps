import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ma_sortie.dart';
import 'track_store.dart';
import 'tracking.dart' show recordingTrackNames;

/// Sauvegarde automatique des traces dans Téléchargements/Spot (Android).
///
/// Chaque trace terminée y est copiée en GPX (même nom que dans Spot, avec
/// la date : « 20261216_101500.gpx »), avec la liste des sorties
/// (« spot-sorties.json »). Ces copies survivent à une désinstallation ; une
/// sortie supprimée dans Spot garde sa copie. « Restaurer mes traces » les
/// remet dans « Mes sorties » après une réinstallation.
class TrackBackup {
  TrackBackup._();

  static const _ch = MethodChannel('spot/backup');

  /// Taille de chaque fichier déjà copié (une trace modifiée est recopiée).
  static const _kDone = 'tracesSauvegardees';

  /// Fichier de la liste des sorties dans le dossier de sauvegarde.
  static const sortiesFile = 'spot-sorties.json';

  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> _queue = Future.value();

  /// Copie les traces nouvelles ou modifiées, et la liste des sorties.
  /// Les appels sont faits l'un après l'autre, jamais en même temps.
  static Future<void> sync({String? sortiesJson}) {
    if (!available || !SortieSettings.backup.value) return Future.value();
    return _queue = _queue.then((_) => _sync(sortiesJson)).catchError((_) {});
  }

  static Future<void> _sync(String? sortiesJson) async {
    final p = await SharedPreferences.getInstance();
    final done = <String, int>{};
    try {
      final raw = p.getString(_kDone);
      if (raw != null) {
        done.addAll((jsonDecode(raw) as Map).cast<String, int>());
      }
    } catch (_) {}
    final busy = await recordingTrackNames();
    var changed = false;
    for (final t in await listTracks()) {
      // La trace en cours d'enregistrement est copiée une fois terminée.
      if (busy.contains(t.name)) continue;
      final gpx = await t.read();
      if (done[t.name] == gpx.length) continue;
      if (await _save(t.name, gpx)) {
        done[t.name] = gpx.length;
        changed = true;
      }
    }
    if (changed) await p.setString(_kDone, jsonEncode(done));
    if (sortiesJson != null) await _save(sortiesFile, sortiesJson);
  }

  static Future<bool> _save(String name, String text) async {
    try {
      return await _ch.invokeMethod<bool>('save', {
            'name': name,
            'text': text,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Fait choisir le dossier Téléchargements/Spot, puis remet ses traces et
  /// ses sorties dans Spot. Renvoie le nombre de traces ajoutées, ou null si
  /// l'utilisateur a annulé.
  static Future<int?> restore() async {
    final List<dynamic>? files;
    try {
      files = await _ch.invokeMethod<List<dynamic>>('restore');
    } catch (_) {
      return null;
    }
    if (files == null) return null;
    final existing = {for (final t in await listTracks()) t.name};
    final p = await SharedPreferences.getInstance();
    final done = <String, int>{};
    try {
      final raw = p.getString(_kDone);
      if (raw != null) {
        done.addAll((jsonDecode(raw) as Map).cast<String, int>());
      }
    } catch (_) {}
    var added = 0;
    String? sortiesJson;
    for (final f in files.cast<Map<dynamic, dynamic>>()) {
      final name = f['name'] as String;
      final text = f['text'] as String;
      if (name == sortiesFile) {
        sortiesJson = text;
        continue;
      }
      // « 20261216_101500 (1).gpx » : copie faite par Android, même trace.
      final clean = name.replaceFirst(RegExp(r' \(\d+\)(?=\.gpx$)'), '');
      if (!clean.toLowerCase().endsWith('.gpx') || existing.contains(clean)) {
        continue;
      }
      await (await newTrack(clean)).write(text);
      existing.add(clean);
      // Déjà dans le dossier de sauvegarde : inutile de la recopier.
      done[clean] = text.length;
      added++;
    }
    await p.setString(_kDone, jsonEncode(done));
    await SortieStore.instance.restoreFrom(sortiesJson);
    return added;
  }
}
