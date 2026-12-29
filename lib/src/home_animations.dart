import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Animations de l'accueil : de courtes vidéos rangées sur le site de Spot
/// (branche `serveur` de spot-versions, dossier api/animations). L'appli les
/// télécharge à l'avance et en joue une à chaque lancement, dans l'ordre fixé
/// par le site (au hasard s'il n'en donne pas) ; sans animation sur le
/// téléphone, l'accueil montre simplement le logo.
///
/// Ajouter, remplacer ou retirer une animation se fait sur le site, sans
/// nouvelle version de l'appli. Une vidéo modifiée doit changer de nom.
const _animationsUrl = String.fromEnvironment(
  'SPOT_ANIMATIONS',
  defaultValue: 'https://spot.maxofficine.fr/api/animations/',
);

/// Au-delà, une vidéo est ignorée : elle serait trop lourde en montagne.
const maxAnimationBytes = 15 * 1000 * 1000;
const maxAnimations = 15;

/// Pas dans la version web, ni sur les ordinateurs sans lecteur vidéo.
final homeAnimationsSupported =
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Tutos disponibles : dans l'appli Android, qui les garde sur le téléphone, et
/// dans la version web, qui les lit depuis le site sans rien garder.
final tutosSupported = kIsWeb || homeAnimationsSupported;

/// Tutos de fonctions qui n'existent que dans l'appli Android (sans le numéro
/// final). La version web le signale dans le menu et ne les joue pas à
/// l'ouverture.
const _appOnlyTutos = {'enregistrement', 'suivi'};

bool isAppOnlyTuto(HomeAnimation a) => _appOnlyTutos.contains(_stem(a.file));

/// Réglage « Tuto à l'ouverture ».
final homeAnimationsEnabled = ValueNotifier<bool>(true);
const _kEnabled = 'homeAnimations';
const _kLast = 'homeAnimationLast';
const _kStep = 'homeAnimationStep';

Future<void> loadHomeAnimationSettings() async {
  final p = await SharedPreferences.getInstance();
  homeAnimationsEnabled.value = p.getBool(_kEnabled) ?? true;
}

Future<void> setHomeAnimationsEnabled(bool on) async {
  homeAnimationsEnabled.value = on;
  final p = await SharedPreferences.getInstance();
  await p.setBool(_kEnabled, on);
}

/// Une animation proposée par le site, avec le titre montré dans le menu Tuto.
typedef HomeAnimation = ({String file, int bytes, String title});

const _listName = 'liste.json';

/// Titre de secours : « couches-meteo-1.mp4 » donne « Couches meteo ».
String _titleFrom(String file) {
  final t = _stem(file).replaceAll('-', ' ');
  return t.isEmpty ? file : t[0].toUpperCase() + t.substring(1);
}

final _safeName = RegExp(r'^[a-z0-9][a-z0-9-]*\.mp4$');

/// Lit la liste du site :
/// `{"animations":[{"fichier":"x-1.mp4","octets":123,"titre":"…"}]}`.
/// Son ordre est celui du menu Tuto.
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
        (
          file: file,
          bytes: bytes,
          title: switch (a['titre']) {
            final String t when t.trim().isNotEmpty => t.trim(),
            _ => _titleFrom(file),
          },
        ),
  ].take(maxAnimations).toList();
}

/// Ordre de passage à l'ouverture, clé `ouverture` de la liste du site :
/// `{"animations":[…],"ouverture":["a-1.mp4","b-1.mp4","a-1.mp4"]}`.
/// Une vidéo peut y revenir plusieurs fois. Vide : pas d'ordre donné.
/// Le numéro final ne compte pas : « a-2.mp4 » garde la place de « a-1.mp4 ».
List<String> parseOpeningOrder(String body) {
  final json = jsonDecode(body);
  final list = json is Map ? json['ouverture'] : null;
  if (list is! List) return const [];
  return [
    for (final f in list)
      if (f is String && _safeName.hasMatch(f)) f,
  ];
}

/// « couches-meteo-1.mp4 » donne « couches-meteo ».
String _stem(String file) => file.replaceFirst(RegExp(r'(-\d+)?\.mp4$'), '');

Future<List<String>> _openingOrder(Directory d) async {
  try {
    return parseOpeningOrder(
      await File('${d.path}/$_listName').readAsString(),
    );
  } catch (_) {
    return const [];
  }
}

Future<Directory> _defaultDir() async =>
    Directory('${(await getApplicationSupportDirectory()).path}/animations');

/// Choisit l'animation de ce lancement parmi celles déjà téléchargées : la
/// suivante dans l'ordre du site, qui reprend au début une fois fini. Sans cet
/// ordre, une au hasard, différente de la précédente s'il y en a plusieurs.
/// Null : aucune, ou réglage désactivé.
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
    final order = await _openingOrder(d);
    final step = p.getInt(_kStep) ?? 0;
    for (var i = 0; i < order.length; i++) {
      final at = (step + i) % order.length;
      for (final f in files) {
        final name = f.uri.pathSegments.last;
        if (_stem(name) != _stem(order[at])) continue;
        await p.setInt(_kStep, (at + 1) % order.length);
        await p.setString(_kLast, name);
        return f;
      }
    }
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

/// Version web : adresse de la vidéo de cette ouverture, la suivante dans
/// l'ordre du site, sans celles réservées à l'appli Android. Null : aucune,
/// site indisponible ou réglage désactivé.
Future<Uri?> pickWebAnimation({http.Client? client}) async {
  if (!homeAnimationsEnabled.value) return null;
  final c = client ?? http.Client();
  try {
    final base = Uri.parse(_animationsUrl);
    final r = await c
        .get(base.resolve(_listName))
        .timeout(const Duration(seconds: 4));
    if (r.statusCode != 200) return null;
    final body = utf8.decode(r.bodyBytes);
    final byStem = {
      for (final a in parseHomeAnimations(body))
        if (!isAppOnlyTuto(a)) _stem(a.file): a.file,
    };
    final order = [
      for (final f in parseOpeningOrder(body)) ?byStem[_stem(f)],
    ];
    if (order.isEmpty) order.addAll(byStem.values);
    if (order.isEmpty) return null;
    final p = await SharedPreferences.getInstance();
    final at = (p.getInt(_kStep) ?? 0) % order.length;
    await p.setInt(_kStep, (at + 1) % order.length);
    return base.resolve(order[at]);
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

/// Aligne le téléphone sur le site : télécharge les nouvelles animations,
/// efface celles qui n'y sont plus. Sans réseau, tout reste en place.
/// [force] : même si le tuto à l'ouverture est désactivé (menu Tuto ouvert).
Future<void> syncHomeAnimations({
  Directory? dir,
  http.Client? client,
  bool force = false,
}) {
  if (!homeAnimationsSupported || !(force || homeAnimationsEnabled.value)) {
    return Future.value();
  }
  // Un seul téléchargement à la fois : l'accueil et le menu Tuto le partagent.
  return _syncing ??= _sync(dir, client).whenComplete(() => _syncing = null);
}

Future<void>? _syncing;

Future<void> _sync(Directory? dir, http.Client? client) async {
  final c = client ?? http.Client();
  try {
    final base = Uri.parse(_animationsUrl);
    final r = await c
        .get(base.resolve(_listName))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) return;
    final body = utf8.decode(r.bodyBytes);
    final wanted = parseHomeAnimations(body);
    final d = dir ?? await _defaultDir();
    await d.create(recursive: true);
    // Gardée pour retrouver les titres et l'ordre sans réseau.
    await File('${d.path}/$_listName').writeAsString(body);
    final names = {_listName, for (final a in wanted) a.file};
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

/// Animations du menu Tuto, dans l'ordre du site : liste du site, sinon la
/// dernière gardée sur le téléphone. Vide : jamais reçue et pas de réseau.
Future<List<HomeAnimation>> loadTutoVideos({
  Directory? dir,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(Uri.parse(_animationsUrl).resolve(_listName))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode == 200) {
      return parseHomeAnimations(utf8.decode(r.bodyBytes));
    }
  } catch (_) {
    // Sans réseau : la liste gardée.
  } finally {
    if (client == null) c.close();
  }
  try {
    final d = dir ?? await _defaultDir();
    return parseHomeAnimations(
      await File('${d.path}/$_listName').readAsString(),
    );
  } catch (_) {
    return const [];
  }
}

/// La vidéo sur le téléphone si elle y est déjà, sinon son adresse sur le site.
Future<({File? file, Uri url})> locateTutoVideo(
  HomeAnimation a, {
  Directory? dir,
}) async {
  final url = Uri.parse(_animationsUrl).resolve(a.file);
  if (kIsWeb) return (file: null, url: url);
  try {
    final f = File('${(dir ?? await _defaultDir()).path}/${a.file}');
    if (await f.exists()) return (file: f, url: url);
  } catch (_) {
    // Dossier inaccessible : lecture depuis le site.
  }
  return (file: null, url: url);
}

/// Garde l'écran allumé pendant une vidéo (Android seulement).
Future<void> keepScreenOn(bool on) async {
  if (!homeAnimationsSupported) return;
  try {
    await const MethodChannel('spot/background')
        .invokeMethod('keepScreenOn', on);
  } catch (_) {
    // Sans effet sur la lecture.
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
