import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Animations de l'accueil : de courtes vidéos rangées sur le site de Spot
/// (branche `serveur` de spot-versions, dossier api/animations). L'appli les
/// télécharge à l'avance et en joue une au hasard à chaque lancement ; sans
/// animation sur le téléphone, l'accueil montre simplement le logo.
///
/// Ajouter, remplacer ou retirer une animation se fait sur le site, sans
/// nouvelle version de l'appli. Une vidéo modifiée doit changer de nom.
const _animationsUrl = String.fromEnvironment(
  'SPOT_ANIMATIONS',
  defaultValue: 'https://spot.maxofficine.fr/api/animations/',
);

/// Au-delà, une vidéo est ignorée : elle serait trop lourde en montagne.
const maxAnimationBytes = 15 * 1000 * 1000;
const maxAnimations = 10;

/// Pas dans la version web, ni sur les ordinateurs sans lecteur vidéo.
final homeAnimationsSupported =
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Réglage « Animations à l'accueil ».
final homeAnimationsEnabled = ValueNotifier<bool>(true);
const _kEnabled = 'homeAnimations';
const _kLast = 'homeAnimationLast';

Future<void> loadHomeAnimationSettings() async {
  final p = await SharedPreferences.getInstance();
  homeAnimationsEnabled.value = p.getBool(_kEnabled) ?? true;
}

Future<void> setHomeAnimationsEnabled(bool on) async {
  homeAnimationsEnabled.value = on;
  final p = await SharedPreferences.getInstance();
  await p.setBool(_kEnabled, on);
}

/// Une animation proposée par le site.
typedef HomeAnimation = ({String file, int bytes});

final _safeName = RegExp(r'^[a-z0-9][a-z0-9-]*\.mp4$');

/// Lit la liste du site : `{"animations":[{"fichier":"x-1.mp4","octets":123}]}`.
/// Une entrée au nom douteux ou trop lourde est ignorée. Lève une exception
/// si ce n'est pas la liste (le site répond autre chose tant qu'elle manque).
List<HomeAnimation> parseHomeAnimations(String body) {
  final json = jsonDecode(body);
  final list = json is Map ? json['animations'] : null;
  if (list is! List) throw const FormatException('liste des animations');
  return [
    for (final a in list)
      if (a case {'fichier': final String file, 'octets': final int bytes}
          when _safeName.hasMatch(file) &&
              bytes > 0 &&
              bytes <= maxAnimationBytes)
        (file: file, bytes: bytes),
  ].take(maxAnimations).toList();
}

Future<Directory> _defaultDir() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/animations');

/// Choisit au hasard une animation déjà téléchargée, différente de la
/// précédente s'il y en a plusieurs. Null : aucune, ou réglage désactivé.
Future<File?> pickHomeAnimation({Directory? dir, Random? random}) async {
  if (!homeAnimationsSupported || !homeAnimationsEnabled.value) return null;
  try {
    final d = dir ?? await _defaultDir();
    if (!await d.exists()) return null;
    final files = [
      await for (final f in d.list())
        if (f is File && _safeName.hasMatch(f.uri.pathSegments.last)) f,
    ];
    if (files.isEmpty) return null;
    final p = await SharedPreferences.getInstance();
    final last = p.getString(_kLast);
    if (files.length > 1) {
      files.removeWhere((f) => f.uri.pathSegments.last == last);
    }
    final f = files[(random ?? Random()).nextInt(files.length)];
    await p.setString(_kLast, f.uri.pathSegments.last);
    return f;
  } catch (_) {
    return null;
  }
}

/// Aligne le téléphone sur le site : télécharge les nouvelles animations,
/// efface celles qui n'y sont plus. Sans réseau, tout reste en place.
Future<void> syncHomeAnimations({Directory? dir, http.Client? client}) async {
  if (!homeAnimationsSupported || !homeAnimationsEnabled.value) return;
  final c = client ?? http.Client();
  try {
    final base = Uri.parse(_animationsUrl);
    final r = await c
        .get(base.resolve('liste.json'))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return;
    final wanted = parseHomeAnimations(utf8.decode(r.bodyBytes));
    final d = dir ?? await _defaultDir();
    await d.create(recursive: true);
    final names = {for (final a in wanted) a.file};
    await for (final f in d.list()) {
      if (f is File && !names.contains(f.uri.pathSegments.last)) {
        await f.delete();
      }
    }
    for (final a in wanted) {
      final f = File('${d.path}/${a.file}');
      if (await f.exists()) continue;
      try {
        await _download(c, base.resolve(a.file), f, a.bytes);
      } catch (_) {
        // Celle-ci reviendra au prochain lancement.
      }
    }
  } catch (_) {
    // Sans réseau ou site indisponible : on garde ce qu'on a.
  } finally {
    if (client == null) c.close();
  }
}

/// La vidéo ne prend son nom qu'une fois complète : une coupure ne laisse
/// jamais un fichier illisible.
Future<void> _download(http.Client c, Uri url, File to, int bytes) async {
  final part = File('${to.path}.part');
  final sink = part.openWrite();
  var got = 0;
  try {
    final r = await c
        .send(http.Request('GET', url))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw HttpException('${r.statusCode}', uri: url);
    await for (final chunk in r.stream.timeout(const Duration(seconds: 30))) {
      got += chunk.length;
      if (got > bytes) break;
      sink.add(chunk);
    }
  } finally {
    await sink.close();
    if (got != bytes) await part.delete();
  }
  if (got != bytes) throw const HttpException('vidéo incomplète');
  await part.rename(to.path);
}
